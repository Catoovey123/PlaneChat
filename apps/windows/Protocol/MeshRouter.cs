// MeshRouter.cs — PlaneChat routing per docs/PROTOCOL.md.
// Hello/welcome handshake (private info + relay directory), chat
// dedupe (from,id), hops+1 relay (drop >4, preserve id+auth), store-
// and-forward 100/peer 1h TTL, ACK 0/1/2/3, stop-and-wait 4s/3
// retries, NACK missing seqs. Private: incoming chat/auth verified
// via PrivateKeyGate; known-private destination without auth gets
// early ACK 3; relay forwards auth it cannot verify.
// Never logs message bodies.
using System;
using System.Collections.Generic;
using System.Text.Json.Nodes;
using System.Threading;
using System.Threading.Tasks;

namespace PlaneChat.Protocol
{
    public sealed class IncomingText
    {
        public string FromId, FromLabel, Body, Mid;
        public long? Ts;
    }

    public sealed class MeshRouter
    {
        public const int StoredCapPerPeer = 100;
        public static readonly TimeSpan StoredTtl = TimeSpan.FromHours(1);
        public static readonly TimeSpan AckTimeout = TimeSpan.FromSeconds(4);
        public const int MaxRetries = 3;

        private sealed class Link
        {
            public string LinkId, PeerId, Label, App;
            public bool IsHardwareRelay =>
                PlaneChatProtocol.IsHardwareRelay(App, PeerId);
            public int PeerMaxFrame = PlaneChatProtocol.MinFrameBytes;
            public int OurMaxFrame = PlaneChatProtocol.MinFrameBytes;
            public PlaneChatProtocol.PrivateInfo Private;
            public int? SignalDbm; // BLE RSSI, guest links only
            public PacketAssembler Assembler = new PacketAssembler();
            public SemaphoreSlim SendGate = new SemaphoreSlim(1, 1);
            public Dictionary<uint, TaskCompletionSource<AckStatus>> Waiting =
                new Dictionary<uint, TaskCompletionSource<AckStatus>>();
            public Dictionary<uint, List<byte[]>> InFlight =
                new Dictionary<uint, List<byte[]>>();
        }
        private sealed class Stored { public JsonObject Envelope; public DateTime At; }

        private readonly object _lock = new object();
        private readonly Dictionary<string, Link> _links = new Dictionary<string, Link>();
        private readonly Dictionary<string, List<Stored>> _stored =
            new Dictionary<string, List<Stored>>();
        private readonly HashSet<string> _seen = new HashSet<string>();
        private readonly Queue<string> _seenOrder = new Queue<string>();
        private readonly PrivateKeyGate _gate;
        private int _nextMessageId = 1;

        public string MyId { get; }
        public string MyLabel { get; set; }
        public Func<string, byte[], Task> SendPacketAsync;
        // id, label, privateInfo (may be null)
        public event Action<string, string, PlaneChatProtocol.PrivateInfo> PassengerNearby;
        public event Action<List<PlaneChatProtocol.DirectoryEntry>> DirectorySeen;
        public event Action<string> PassengerLeft;
        // peerId, dBm — when scan RSSI maps to an identified peer.
        public event Action<string, int> PassengerSignal;

        // BLE layer reports advertisement RSSI per link; before hello
        // the peer is unknown, held on the link and surfaced then.
        public void NoteLinkSignal(string linkId, int dbm)
        {
            string peerId = null;
            lock (_lock)
                if (_links.TryGetValue(linkId, out Link l))
                { l.SignalDbm = dbm; peerId = l.PeerId; }
            if (peerId != null) PassengerSignal?.Invoke(peerId, dbm);
        }
        // Hardware relay status for Settings: (relay peerId or
        // null, people in its directory). Relay is never a passenger.
        public event Action<string, int> RelayStatus;
        public event Action<IncomingText> TextReceived;
        public event Action<string, bool> TypingReceived;
        public event Action<string> Log;

        public MeshRouter(string myId, string myLabel, PrivateKeyGate gate)
        { MyId = myId; MyLabel = myLabel; _gate = gate; }

        public bool IsNearby(string peerId)
        {
            lock (_lock) foreach (var l in _links.Values)
                if (l.PeerId == peerId) return true;
            return false;
        }
        public int StoredCount
        { get { lock (_lock) { int n=0; foreach (var v in _stored.Values) n+=v.Count; return n; } } }

        // Re-hello on all links (e.g. after private key rotation).
        public void ReHelloAll()
        {
            List<string> ids;
            lock (_lock) ids = new List<string>(_links.Keys);
            foreach (string id in ids)
            {
                Link link;
                lock (_lock) { if (!_links.TryGetValue(id, out link)) continue; }
                _ = SendEnvelopeAsync(id, FrameType.Hello, HelloEnvelope(false, link),
                                      waitAck: false);
            }
        }

        private JsonObject HelloEnvelope(bool welcome, Link forLink)
        {
            // Directory: other identified peers currently connected to us.
            var directory = new List<PlaneChatProtocol.DirectoryEntry>();
            lock (_lock) foreach (var l in _links.Values)
                if (l.PeerId != null && !l.IsHardwareRelay &&
                    (forLink == null || l.LinkId != forLink.LinkId))
                    directory.Add(new PlaneChatProtocol.DirectoryEntry {
                        PeerId = l.PeerId, Name = l.Label, Private = l.Private });
            return PlaneChatProtocol.MakeHello(welcome, MyId, MyLabel,
                forLink?.OurMaxFrame ?? PlaneChatProtocol.MinFrameBytes,
                _gate.MyPrivateInfo, directory);
        }

        public void LinkUp(string linkId, int ourMaxFrame)
        {
            Link link;
            lock (_lock)
            {
                link = new Link { LinkId = linkId,
                    OurMaxFrame = PlaneChatProtocol.ClampFrameBytes(ourMaxFrame) };
                _links[linkId] = link;
            }
            _ = SendEnvelopeAsync(linkId, FrameType.Hello,
                                  HelloEnvelope(false, link), waitAck: false);
        }
        public void LinkMtuChanged(string linkId, int ourMaxFrame)
        {
            Link link;
            lock (_lock)
            {
                if (!_links.TryGetValue(linkId, out link)) return;
                link.OurMaxFrame = PlaneChatProtocol.ClampFrameBytes(ourMaxFrame);
            }
            _ = SendEnvelopeAsync(linkId, FrameType.Hello,
                                  HelloEnvelope(false, link), waitAck: false);
        }
        public void LinkDown(string linkId)
        {
            string peerId = null;
            bool wasRelay = false;
            lock (_lock) if (_links.TryGetValue(linkId, out Link l))
            {
                peerId = l.PeerId;
                wasRelay = l.IsHardwareRelay;
                foreach (var t in l.Waiting.Values) t.TrySetCanceled();
                _links.Remove(linkId);
            }
            if (wasRelay) RelayStatus?.Invoke(null, 0);
            if (peerId != null && !wasRelay && !IsNearby(peerId))
                PassengerLeft?.Invoke(peerId);
        }

        public void OnPacket(string linkId, byte[] raw)
        {
            Frame frame;
            try { frame = PlaneChatProtocol.DecodeFrame(raw); }
            catch (FormatException) { return; } // drop whole, no NACK
            Link link;
            lock (_lock) { if (!_links.TryGetValue(linkId, out link)) return; }
            switch (frame.Type)
            {
                case FrameType.Ack:
                    lock (_lock) if (link.Waiting.TryGetValue(frame.MessageId,
                            out TaskCompletionSource<AckStatus> tcs))
                        tcs.TrySetResult(PlaneChatProtocol.ReadAck(frame.Payload));
                    return;
                case FrameType.Nack:
                    _ = ResendChunksAsync(link, frame); return;
                case FrameType.Ping:
                    _ = SendRawAsync(linkId, PlaneChatProtocol.EncodeFrame(
                        FrameType.Pong, NextMessageId(), Array.Empty<byte>()));
                    return;
                case FrameType.Pong: return;
                case FrameType.Bye: LinkDown(linkId); return;
            }
            AssemblyResult result;
            lock (_lock) result = link.Assembler.Push(frame);
            if (result.Status == AssemblyStatus.Duplicate)
            { if (frame.Type == FrameType.Chat)
                _ = SendAckAsync(linkId, frame.MessageId, AckStatus.Accepted);
              return; }
            if (result.Status == AssemblyStatus.Waiting)
            { if (result.SawLastChunk && result.Missing.Count > 0)
                _ = SendNackAsync(link, frame.MessageId, result.Missing);
              return; }
            if (result.Status != AssemblyStatus.Complete) return;
            JsonObject env;
            try { env = PlaneChatProtocol.DecodeEnvelope(result.Payload); }
            catch { if (frame.Type == FrameType.Chat)
                _ = SendAckAsync(linkId, frame.MessageId, AckStatus.Malformed);
              return; }
            switch (frame.Type)
            {
                case FrameType.Hello: HandleHello(link, env, replyWelcome: true); break;
                case FrameType.Welcome: HandleHello(link, env, replyWelcome: false); break;
                case FrameType.Chat:
                    _ = HandleChatAsync(link, frame.MessageId, env); break;
                case FrameType.Auth:
                    _ = HandleAuthAsync(link, env); break;
                case FrameType.AuthResult:
                    Log?.Invoke("auth-result received"); break;
                case FrameType.Typing: HandleTyping(env); break;
            }
        }

        private void HandleHello(Link link, JsonObject env, bool replyWelcome)
        {
            var info = PlaneChatProtocol.ReadHello(env);
            if (info == null) return;
            lock (_lock) { link.PeerId = info.PeerId; link.Label = info.Name;
                           link.App = info.App;
                           link.PeerMaxFrame = info.MaxFrame;
                           link.Private = info.Private; }
            var people = info.Directory.FindAll(e =>
                e.PeerId != MyId &&
                !PlaneChatProtocol.IsHardwareRelay(null, e.PeerId));
            if (link.IsHardwareRelay)
            {
                // Infrastructure, not a person: status + directory.
                Log?.Invoke("relay: " + info.Name + " (" + info.PeerId +
                            "), " + people.Count + " people via relay");
                RelayStatus?.Invoke(info.PeerId, people.Count);
            }
            else
            {
                Log?.Invoke("nearby: " + info.Name + " (" + info.PeerId + ")");
                PassengerNearby?.Invoke(info.PeerId, info.Name, info.Private);
                if (link.SignalDbm != null)
                    PassengerSignal?.Invoke(info.PeerId, link.SignalDbm.Value);
            }
            if (people.Count > 0) DirectorySeen?.Invoke(people);
            if (replyWelcome)
                _ = SendEnvelopeAsync(link.LinkId, FrameType.Welcome,
                                      HelloEnvelope(true, link), waitAck: false);
            _ = FlushStoredAsync(info.PeerId);
        }

        private async Task HandleAuthAsync(Link fromLink, JsonObject env)
        {
            string forId = null, fromId = null, proof = null;
            try
            {
                forId = env["for"]?.GetValue<string>();
                fromId = env["from"]?.GetValue<string>();
                proof = env["proof"]?.GetValue<string>();
            }
            catch { }
            // Broadcast spill from a hardware relay (BlueZ notify):
            // auth for someone else is theirs to verify.
            if (fromLink.IsHardwareRelay && forId != MyId) return;
            if (forId != MyId || fromId == null)
            {
                // Auth for someone behind us: forward if we can, else drop.
                string target = forId == null ? null : LinkIdFor(forId);
                if (target != null)
                    await SendEnvelopeAsync(target, FrameType.Auth, env, waitAck: false);
                return;
            }
            var outcome = _gate.VerifyIncoming(fromId, null, proof,
                                               out long retryAfterMs);
            bool ok = outcome == PrivateKeyGate.VerifyOutcome.Ok;
            string reason = ok ? null
                : outcome == PrivateKeyGate.VerifyOutcome.Cooldown
                    ? "cooldown" : "bad-proof";
            await SendEnvelopeAsync(fromLink.LinkId, FrameType.AuthResult,
                PlaneChatProtocol.MakeAuthResult(ok, reason,
                    retryAfterMs > 0 ? retryAfterMs : (long?)null),
                waitAck: false);
        }

        private async Task HandleChatAsync(Link fromLink, uint frameId, JsonObject env)
        {
            var chat = PlaneChatProtocol.ReadChat(env);
            if (chat == null)
            { await SendAckAsync(fromLink.LinkId, frameId, AckStatus.Malformed); return; }
            string srcId = chat.FromId ?? fromLink.PeerId ?? "unknown";
            // Chat from the relay itself, or broadcast spill for
            // someone else on a hardware-relay link: drop without
            // ACKing or re-relaying (relay already routed it).
            if (PlaneChatProtocol.IsHardwareRelay(null, srcId)) return;
            if (fromLink.IsHardwareRelay && chat.To != null &&
                chat.To != MyId && chat.To != "*") return;
            string key = srcId + "\n" + chat.Id;
            lock (_lock)
            {
                if (_seen.Contains(key))
                { _ = SendAckAsync(fromLink.LinkId, frameId, AckStatus.Accepted); return; }
                _seen.Add(key); _seenOrder.Enqueue(key);
                while (_seenOrder.Count > 1024) _seen.Remove(_seenOrder.Dequeue());
            }
            if (chat.To == null || chat.To == MyId)
            {
                if (_gate.Enabled)
                {
                    var outcome = _gate.VerifyIncoming(srcId, chat.Id, chat.Auth,
                                                       out _);
                    if (outcome != PrivateKeyGate.VerifyOutcome.Ok)
                    {
                        await SendAckAsync(fromLink.LinkId, frameId,
                                           AckStatus.PrivateRejected);
                        return;
                    }
                }
                TextReceived?.Invoke(new IncomingText {
                    FromId = srcId,
                    FromLabel = chat.FromName ?? fromLink.Label ?? "Passenger",
                    Body = chat.Text, Mid = chat.Id, Ts = chat.Ts });
                await SendAckAsync(fromLink.LinkId, frameId, AckStatus.Accepted);
                return;
            }
            if (chat.Hops + 1 > PlaneChatProtocol.MaxHops)
            { await SendAckAsync(fromLink.LinkId, frameId, AckStatus.Malformed); return; }
            var relayed = PlaneChatProtocol.MakeChat(chat.Id, chat.Text,
                chat.Ts ?? DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                srcId, chat.FromName, chat.To, chat.Hops + 1, chat.Auth);
            if (chat.To == "*")
            {
                foreach (string id in OtherLinkIds(fromLink.LinkId))
                    _ = SendEnvelopeAsync(id, FrameType.Chat, relayed,
                                          waitAck: true, relayed: true);
                await SendAckAsync(fromLink.LinkId, frameId, AckStatus.Accepted);
                return;
            }
            // Known-private destination, no proof: reject early (ACK 3).
            if (string.IsNullOrEmpty(chat.Auth) && IsKnownPrivate(chat.To))
            {
                await SendAckAsync(fromLink.LinkId, frameId,
                                   AckStatus.PrivateRejected);
                return;
            }
            string target = LinkIdFor(chat.To);
            if (target != null)
            {
                AckStatus s = await SendEnvelopeAsync(target, FrameType.Chat,
                    relayed, waitAck: true, relayed: true);
                await SendAckAsync(fromLink.LinkId, frameId, s);
                return;
            }
            Store(chat.To, relayed);
            await SendAckAsync(fromLink.LinkId, frameId, AckStatus.StoredAtRelay);
        }

        private bool IsKnownPrivate(string peerId)
        {
            lock (_lock) foreach (var l in _links.Values)
                if (l.PeerId == peerId && l.Private != null && l.Private.Required)
                    return true;
            return false;
        }

        private void HandleTyping(JsonObject env)
        {
            var info = PlaneChatProtocol.ReadTyping(env);
            if (info == null || info.FromId == null ||
                info.To != MyId || info.FromId == MyId) return;
            long age = DateTimeOffset.UtcNow
                .ToUnixTimeMilliseconds() - info.Ts;
            if (age < -30000 || age >= 60000) return;
            if (_gate.Enabled)
            {
                bool ok = false;
                foreach (long ts in new[] { info.Ts, info.Ts - 30000 })
                    ok |= _gate.VerifyProofNoPenalty(info.FromId,
                        PlaneChatProtocol.TypingProofChatId(ts),
                        info.Auth);
                if (!ok) return;
            }
            TypingReceived?.Invoke(info.FromId, info.Typing);
        }

        // Fire-and-forget typing signal; never queued or relayed.
        public void SendTyping(string toId, bool typing, string authProof)
        {
            string target = LinkIdFor(toId);
            if (target == null) return;
            var env = PlaneChatProtocol.MakeTyping(
                DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                MyId, MyLabel, toId, typing, authProof);
            _ = SendEnvelopeAsync(target, FrameType.Typing, env, false);
        }

        // Null = nobody in range to carry it (caller keeps outbox).
        public async Task<AckStatus?> SendTextAsync(string toId, string body,
                                                    string mid, string authProof)
        {
            var env = PlaneChatProtocol.MakeChat(mid, body,
                DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(),
                MyId, MyLabel, toId, 0, authProof);
            string direct = LinkIdFor(toId);
            if (direct != null)
                return await SendEnvelopeAsync(direct, FrameType.Chat, env, true);
            string carrier = AnyLinkId();
            if (carrier != null)
                return await SendEnvelopeAsync(carrier, FrameType.Chat, env, true);
            return null;
        }

        private async Task FlushStoredAsync(string peerId)
        {
            List<Stored> pending;
            lock (_lock)
            {
                PruneStoredLocked();
                if (!_stored.TryGetValue(peerId, out pending) || pending.Count == 0)
                    return;
                _stored.Remove(peerId);
            }
            string linkId = LinkIdFor(peerId);
            if (linkId == null)
            { foreach (var s in pending) Store(peerId, s.Envelope); return; }
            foreach (var s in pending)
            {
                AckStatus st = await SendEnvelopeAsync(linkId, FrameType.Chat,
                    s.Envelope, waitAck: true, relayed: true);
                if (st == AckStatus.Malformed) Store(peerId, s.Envelope);
            }
        }
        private void Store(string peerId, JsonObject envelope)
        {
            lock (_lock)
            {
                PruneStoredLocked();
                if (!_stored.TryGetValue(peerId, out List<Stored> list))
                    _stored[peerId] = list = new List<Stored>();
                list.Add(new Stored { Envelope = envelope, At = DateTime.UtcNow });
                while (list.Count > StoredCapPerPeer) list.RemoveAt(0);
            }
        }
        private void PruneStoredLocked()
        {
            var cutoff = DateTime.UtcNow - StoredTtl;
            foreach (var list in _stored.Values)
                list.RemoveAll(s => s.At < cutoff);
        }

        private async Task<AckStatus> SendEnvelopeAsync(string linkId, FrameType type,
            JsonObject env, bool waitAck, bool relayed = false)
        {
            Link link;
            lock (_lock) { if (!_links.TryGetValue(linkId, out link)) return AckStatus.Malformed; }
            int frameBytes = Math.Min(link.PeerMaxFrame, link.OurMaxFrame);
            uint messageId = NextMessageId();
            var frames = PlaneChatProtocol.SplitEnvelope(type, messageId,
                PlaneChatProtocol.EncodeEnvelope(env), frameBytes, relayed);
            await link.SendGate.WaitAsync();
            try
            {
                if (!waitAck)
                { foreach (byte[] f in frames) await SendRawAsync(linkId, f);
                  return AckStatus.Accepted; }
                var tcs = new TaskCompletionSource<AckStatus>(
                    TaskCreationOptions.RunContinuationsAsynchronously);
                lock (_lock) { link.Waiting[messageId] = tcs;
                               link.InFlight[messageId] = frames; }
                try
                {
                    for (int attempt = 0; attempt <= MaxRetries; attempt++)
                    {
                        foreach (byte[] f in frames) await SendRawAsync(linkId, f);
                        Task done = await Task.WhenAny(tcs.Task, Task.Delay(AckTimeout));
                        if (done == tcs.Task) return await tcs.Task;
                    }
                    return AckStatus.StoredAtRelay; // unconfirmed
                }
                finally { lock (_lock) { link.Waiting.Remove(messageId);
                                         link.InFlight.Remove(messageId); } }
            }
            finally { link.SendGate.Release(); }
        }

        private async Task ResendChunksAsync(Link link, Frame nack)
        {
            List<byte[]> frames;
            lock (_lock) { if (!link.InFlight.TryGetValue(nack.MessageId, out frames)) return; }
            foreach (int seq in PlaneChatProtocol.ReadNack(nack.Payload))
                if (seq >= 0 && seq < frames.Count)
                    await SendRawAsync(link.LinkId, frames[seq]);
        }
        private async Task SendNackAsync(Link link, uint messageId, List<int> missing)
        {
            int per = PlaneChatProtocol.MaxNackSeqsPerFrame(
                Math.Min(link.PeerMaxFrame, link.OurMaxFrame));
            for (int i = 0; i < missing.Count; i += per)
            {
                var batch = missing.GetRange(i, Math.Min(per, missing.Count - i));
                await SendRawAsync(link.LinkId, PlaneChatProtocol.EncodeFrame(
                    FrameType.Nack, messageId,
                    PlaneChatProtocol.NackPayload(batch, per)));
            }
        }
        private Task SendAckAsync(string linkId, uint id, AckStatus s) =>
            SendRawAsync(linkId, PlaneChatProtocol.EncodeFrame(
                FrameType.Ack, id, PlaneChatProtocol.AckPayload(s)));
        private async Task SendRawAsync(string linkId, byte[] frame)
        {
            var send = SendPacketAsync; if (send == null) return;
            try { await send(linkId, frame); }
            catch (Exception ex) { Log?.Invoke("send failed: " + ex.GetType().Name); }
        }
        private string LinkIdFor(string peerId)
        { lock (_lock) foreach (var l in _links.Values)
            if (l.PeerId == peerId) return l.LinkId; return null; }
        private string AnyLinkId()
        { lock (_lock) {
            // Via hardware relay first (it routes/stores), else any
            // identified link (native relay phone).
            foreach (var l in _links.Values)
                if (l.IsHardwareRelay) return l.LinkId;
            foreach (var l in _links.Values)
                if (l.PeerId != null) return l.LinkId;
            return null; } }
        private List<string> OtherLinkIds(string exclude)
        { lock (_lock) { var ids = new List<string>();
            foreach (var l in _links.Values)
                if (l.LinkId != exclude && l.PeerId != null) ids.Add(l.LinkId);
            return ids; } }
        private uint NextMessageId()
        {
            int id = Interlocked.Increment(ref _nextMessageId);
            if (id == 0) id = Interlocked.Increment(ref _nextMessageId);
            return (uint)id;
        }
    }
}
