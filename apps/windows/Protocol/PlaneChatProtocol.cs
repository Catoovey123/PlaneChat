// PlaneChatProtocol.cs — Windows implementation of docs/PROTOCOL.md
// (PlaneChat Protocol v1, the contract; vectors in shared/test_vectors.json).
// This file is the single alignment point: constants + codec + envelopes.
// Android mirror: apps/android/.../protocol/PlaneChatProtocol.kt.
//
// GATT service 706c616e-6563-4841-5400-000000000001 (advertise),
// Inbox …0002 write/write-no-response (central->peripheral),
// Outbox …0003 notify (peripheral->central).
// Frame: 12-byte header [magic 0x50][ver<<4|type][flags][reserved]
// [messageId u32][seq u16][total u16], payload chunk, CRC-32 IEEE
// trailer (big-endian; "123456789" -> 0xCBF43926). Bad magic/version/
// CRC: drop whole, no NACK. CRC = error detection only.
// Types: 1 hello, 2 welcome, 3 chat, 4 ack, 5 nack, 6 ping, 7 pong,
// 8 bye, 9 auth, 10 auth-result. ACK: 0 accepted/forwarded, 1
// malformed, 2 stored at relay (not delivered), 3 private rejected.
// Start 20-byte frames; hello maxFrame negotiates up to
// min(peer maxFrame, own ATT payload, 512). Envelopes <=64 KiB,
// text <=4000 chars, hops <=4. Private proof helpers in PrivateKeyGate.cs.
using System;
using System.Collections.Generic;
using System.Text;
using System.Text.Json.Nodes;

namespace PlaneChat.Protocol
{
    public static class PlaneChatProtocol
    {
        public static readonly Guid ServiceUuid =
            Guid.Parse("706c616e-6563-4841-5400-000000000001");
        public static readonly Guid InboxUuid =
            Guid.Parse("706c616e-6563-4841-5400-000000000002");
        public static readonly Guid OutboxUuid =
            Guid.Parse("706c616e-6563-4841-5400-000000000003");

        public const byte Magic = 0x50;
        public const int Version = 1;
        public const int HeaderBytes = 12;
        public const int TrailerBytes = 4;
        public const int MinFrameBytes = 20;
        public const int MaxFrameBytes = 1024;
        public const int MaxNegotiatedFrame = 512;
        public const int MaxEnvelopeBytes = 64 * 1024;
        public const int MaxChunks = 8192;
        public const int MaxTextChars = 4000;
        public const int MaxHops = 4;
        public const string AppTag = "planechat-windows";
        // Hardware relays (ESP32 / Raspberry Pi, docs/PROTOCOL.md):
        // advertised local name + hello app ids. Infrastructure,
        // not a person: never listed in Nearby/conversations.
        public const string RelayDeviceName = "PlaneChat Relay";
        public static readonly string[] HardwareRelayApps =
            { "planechat-esp32-relay", "planechat-pi-relay" };
        public static bool IsHardwareRelay(string app, string peerId) =>
            (app != null && Array.IndexOf(HardwareRelayApps, app) >= 0) ||
            (peerId != null &&
                (peerId.StartsWith("esp32-relay-") ||
                 peerId.StartsWith("pi-relay-")));
        public static readonly string[] Caps =
            { "chat", "ack", "nack", "crc32", "relay", "private", "directory", "typing" };

        public static int ClampFrameBytes(int n) =>
            Math.Max(MinFrameBytes, Math.Min(MaxNegotiatedFrame, n));
        public static int PayloadPerFrame(int frameBytes) =>
            ClampFrameBytes(frameBytes) - HeaderBytes - TrailerBytes;

        private static readonly uint[] CrcTable = BuildCrcTable();
        private static uint[] BuildCrcTable()
        {
            var table = new uint[256];
            for (uint i = 0; i < 256; i++)
            {
                uint c = i;
                for (int k = 0; k < 8; k++)
                    c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
                table[i] = c;
            }
            return table;
        }
        public static uint Crc32(ReadOnlySpan<byte> data)
        {
            uint crc = 0xFFFFFFFFu;
            foreach (byte b in data)
                crc = CrcTable[(crc ^ b) & 0xFF] ^ (crc >> 8);
            return crc ^ 0xFFFFFFFFu;
        }

        public static byte[] EncodeFrame(FrameType type, uint messageId,
                                         byte[] payload, int seq = 0,
                                         int total = 1, bool relayed = false)
        {
            if (messageId == 0) throw new ArgumentException("messageId must be non-zero");
            if (total < 1 || total > MaxChunks) throw new ArgumentException("total out of range");
            if (seq < 0 || seq >= total) throw new ArgumentException("seq out of range");
            payload ??= Array.Empty<byte>();
            int len = HeaderBytes + payload.Length + TrailerBytes;
            if (len > MaxFrameBytes) throw new ArgumentException("frame too large");
            var f = new byte[len];
            f[0] = Magic;
            f[1] = (byte)((Version << 4) | (int)type);
            f[2] = relayed ? (byte)1 : (byte)0;
            f[3] = 0;
            WriteU32(f, 4, messageId);
            WriteU16(f, 8, (ushort)seq);
            WriteU16(f, 10, (ushort)total);
            Buffer.BlockCopy(payload, 0, f, HeaderBytes, payload.Length);
            WriteU32(f, len - 4, Crc32(new ReadOnlySpan<byte>(f, 0, len - 4)));
            return f;
        }

        public static Frame DecodeFrame(byte[] bytes)
        {
            if (bytes == null || bytes.Length < HeaderBytes + TrailerBytes)
                throw new FormatException("frame too short");
            if (bytes.Length > MaxFrameBytes) throw new FormatException("frame too large");
            if (bytes[0] != Magic) throw new FormatException("bad magic");
            int version = bytes[1] >> 4, type = bytes[1] & 0x0F;
            if (version != Version) throw new FormatException("bad version " + version);
            if (Crc32(new ReadOnlySpan<byte>(bytes, 0, bytes.Length - 4)) !=
                ReadU32(bytes, bytes.Length - 4))
                throw new FormatException("bad CRC");
            if (!Enum.IsDefined(typeof(FrameType), (byte)type))
                throw new FormatException("unknown type " + type);
            uint id = ReadU32(bytes, 4);
            int seq = ReadU16(bytes, 8), total = ReadU16(bytes, 10);
            if (id == 0) throw new FormatException("messageId must be non-zero");
            if (total < 1 || total > MaxChunks) throw new FormatException("total out of range");
            if (seq >= total) throw new FormatException("seq out of range");
            int payloadLen = bytes.Length - HeaderBytes - TrailerBytes;
            var payload = new byte[payloadLen];
            Buffer.BlockCopy(bytes, HeaderBytes, payload, 0, payloadLen);
            return new Frame { Type = (FrameType)type, MessageId = id, Seq = seq,
                               Total = total, Relayed = (bytes[2] & 1) != 0,
                               Payload = payload };
        }

        public static List<byte[]> SplitEnvelope(FrameType type, uint messageId,
                                                 byte[] payload, int frameBytes,
                                                 bool relayed = false)
        {
            payload ??= Array.Empty<byte>();
            if (payload.Length > MaxEnvelopeBytes)
                throw new ArgumentException("envelope too large");
            int per = PayloadPerFrame(frameBytes);
            int total = Math.Max(1, (payload.Length + per - 1) / per);
            if (total > MaxChunks) throw new ArgumentException("too many chunks");
            var frames = new List<byte[]>(total);
            for (int seq = 0; seq < total; seq++)
            {
                int start = seq * per, n = Math.Min(per, payload.Length - start);
                var slice = new byte[Math.Max(0, n)];
                if (n > 0) Buffer.BlockCopy(payload, start, slice, 0, n);
                frames.Add(EncodeFrame(type, messageId, slice, seq, total, relayed));
            }
            return frames;
        }

        public static byte[] AckPayload(AckStatus s) => new[] { (byte)s };
        public static AckStatus ReadAck(byte[] p) =>
            p != null && p.Length > 0 ? (AckStatus)p[0] : AckStatus.Accepted;
        public static byte[] NackPayload(IList<int> missing, int maxSeqs)
        {
            int n = Math.Min(missing.Count, Math.Max(1, maxSeqs));
            var o = new byte[n * 2];
            for (int i = 0; i < n; i++) WriteU16(o, i * 2, (ushort)missing[i]);
            return o;
        }
        public static List<int> ReadNack(byte[] p)
        {
            var seqs = new List<int>();
            if (p == null || p.Length % 2 != 0) return seqs;
            for (int i = 0; i < p.Length / 2; i++) seqs.Add(ReadU16(p, i * 2));
            return seqs;
        }
        // 20-byte default = 2 seqs per NACK frame (12 header + 4 CRC).
        public static int MaxNackSeqsPerFrame(int frameBytes) =>
            Math.Max(1, PayloadPerFrame(frameBytes) / 2);

        // ---- envelopes ----
        public static byte[] EncodeEnvelope(JsonObject o) =>
            Encoding.UTF8.GetBytes(o.ToJsonString());
        public static JsonObject DecodeEnvelope(byte[] bytes)
        {
            string text = new UTF8Encoding(false, true).GetString(bytes);
            if (JsonNode.Parse(text) is not JsonObject obj)
                throw new FormatException("envelope must be a JSON object");
            return obj;
        }
        public static string CleanPeerId(string v)
        {
            if (string.IsNullOrEmpty(v)) return null;
            var sb = new StringBuilder();
            foreach (char c in v)
            {
                if ((c>='A'&&c<='Z')||(c>='a'&&c<='z')||(c>='0'&&c<='9')||
                    c=='.'||c=='_'||c=='-') sb.Append(c);
                if (sb.Length >= 64) break;
            }
            return sb.Length >= 4 ? sb.ToString() : null;
        }
        private static string Str(JsonNode n, int max)
        {
            try { string s = n?.GetValue<string>();
                  return !string.IsNullOrEmpty(s) && s.Length <= max ? s : null; }
            catch { return null; }
        }
        private static string Trunc(string s, int max) =>
            (s ?? "").Substring(0, Math.Min(max, (s ?? "").Length));

        public sealed class PrivateInfo
        {
            public bool Required;
            public string Salt, Challenge; // hex, public by design
        }
        public sealed class DirectoryEntry
        {
            public string PeerId, Name;
            public PrivateInfo Private;
        }
        public sealed class HelloInfo
        {
            public string PeerId, Name, App;
            public int MaxFrame;
            public List<string> Caps = new List<string>();
            public PrivateInfo Private;
            public List<DirectoryEntry> Directory = new List<DirectoryEntry>();
        }

        private static PrivateInfo ReadPrivate(JsonNode node)
        {
            if (node is not JsonObject o) return null;
            bool required = false;
            try { required = o["required"].GetValue<bool>(); } catch { }
            return new PrivateInfo { Required = required,
                Salt = Str(o["salt"], 64), Challenge = Str(o["challenge"], 64) };
        }
        private static JsonObject PrivateJson(PrivateInfo p) =>
            p == null ? null : new JsonObject {
                ["required"] = p.Required, ["salt"] = p.Salt,
                ["challenge"] = p.Challenge };

        public static HelloInfo ReadHello(JsonObject env)
        {
            string kind = Str(env?["kind"], 16);
            if (kind != "hello" && kind != "welcome") return null;
            string id = CleanPeerId(Str(env["peerId"], 128));
            if (id == null) return null;
            var info = new HelloInfo { PeerId = id,
                Name = Str(env["name"], 64) ?? "Passenger",
                App = Str(env["app"], 64) ?? "",
                MaxFrame = MinFrameBytes,
                Private = ReadPrivate(env["private"]) };
            try { info.MaxFrame = ClampFrameBytes(env["maxFrame"].GetValue<int>()); }
            catch { }
            if (env["caps"] is JsonArray caps)
                foreach (var c in caps)
                { string s = Str(c, 32);
                  if (s != null && info.Caps.Count < 16) info.Caps.Add(s); }
            if (env["directory"] is JsonArray dir)
                foreach (var entry in dir)
                {
                    if (entry is not JsonObject e) continue;
                    string pid = CleanPeerId(Str(e["peerId"], 128));
                    if (pid == null) continue;
                    info.Directory.Add(new DirectoryEntry { PeerId = pid,
                        Name = Str(e["name"], 64) ?? "Passenger",
                        Private = ReadPrivate(e["private"]) });
                }
            return info;
        }

        public static JsonObject MakeHello(bool welcome, string peerId, string name,
                                           int maxFrame, PrivateInfo priv,
                                           List<DirectoryEntry> directory = null)
        {
            var env = new JsonObject {
                ["kind"] = welcome ? "welcome" : "hello", ["v"] = Version,
                ["peerId"] = peerId, ["name"] = Trunc(name ?? "Passenger", 64),
                ["app"] = AppTag, ["maxFrame"] = ClampFrameBytes(maxFrame),
                ["caps"] = new JsonArray(System.Linq.Enumerable.ToArray(System.Linq.Enumerable.Select(Caps, c => (JsonNode)JsonValue.Create(c)))) };
            if (priv != null && priv.Required) env["private"] = PrivateJson(priv);
            if (directory != null && directory.Count > 0)
            {
                var arr = new JsonArray();
                foreach (var d in directory)
                {
                    var e = new JsonObject { ["peerId"] = d.PeerId,
                        ["name"] = Trunc(d.Name ?? "Passenger", 64) };
                    if (d.Private != null && d.Private.Required)
                        e["private"] = PrivateJson(d.Private);
                    arr.Add(e);
                }
                env["directory"] = arr;
            }
            return env;
        }

        public sealed class ChatInfo
        {
            public string Id, Text, FromId, FromName, To, Auth;
            public long? Ts;
            public int Hops;
        }
        public static ChatInfo ReadChat(JsonObject env)
        {
            if (env == null || Str(env["kind"], 16) != "chat") return null;
            string id = Str(env["id"], 128);
            string text = null;
            try { text = env["text"]?.GetValue<string>(); } catch { }
            if (id == null || string.IsNullOrEmpty(text) || text.Length > MaxTextChars)
                return null;
            var info = new ChatInfo { Id = id, Text = text,
                Auth = Str(env["auth"], 128) };
            try { info.Ts = env["ts"].GetValue<long>(); } catch { }
            if (env["from"] is JsonObject from)
            {
                info.FromId = CleanPeerId(Str(from["peerId"], 128));
                if (info.FromId != null)
                    info.FromName = Str(from["name"], 64) ?? "Passenger";
            }
            string to = Str(env["to"], 128);
            info.To = to == "*" ? "*" : (to == null ? null : CleanPeerId(to));
            try { int hops = env["hops"].GetValue<int>();
                  if (hops > 0) info.Hops = Math.Min(hops, 255); } catch { }
            return info;
        }
        public static JsonObject MakeChat(string id, string text, long ts,
                                          string fromId, string fromName,
                                          string to, int hops, string auth = null)
        {
            var env = new JsonObject { ["kind"]="chat", ["v"]=Version,
                ["id"]=id, ["text"]=text, ["ts"]=ts };
            string from = CleanPeerId(fromId);
            if (from != null)
                env["from"] = new JsonObject { ["peerId"]=from,
                    ["name"]=Trunc(fromName ?? "Passenger", 64) };
            if (to == "*") env["to"] = "*";
            else if (CleanPeerId(to) != null) env["to"] = CleanPeerId(to);
            if (hops > 0) env["hops"] = Math.Min(hops, 255);
            if (!string.IsNullOrEmpty(auth)) env["auth"] = auth;
            return env;
        }

        // Typing indicator (frame 11, no ACK, never stored). Proof
        // uses chatId "typing:<30s window>" so it goes stale fast.
        public static string TypingProofChatId(long ts) =>
            "typing:" + (ts / 30000);
        public sealed class TypingInfo
        {
            public long Ts; public string FromId, To, Auth;
            public bool Typing;
        }
        public static TypingInfo ReadTyping(JsonObject env)
        {
            if (Str(env["kind"], 16) != "typing") return null;
            var info = new TypingInfo
            { To = CleanPeerId(Str(env["to"], 128)),
              Auth = Str(env["auth"], 128) };
            try { info.Ts = env["ts"].GetValue<long>(); } catch { }
            try { info.Typing = env["typing"].GetValue<bool>(); }
            catch { }
            if (env["from"] is JsonObject from)
                info.FromId = CleanPeerId(Str(from["peerId"], 128));
            return info;
        }
        public static JsonObject MakeTyping(long ts, string fromId,
            string fromName, string to, bool typing, string auth = null)
        {
            var env = new JsonObject { ["kind"]="typing", ["v"]=Version,
                ["ts"]=ts, ["typing"]=typing,
                ["from"]=new JsonObject { ["peerId"]=fromId,
                    ["name"]=Trunc(fromName ?? "Passenger", 64) } };
            if (CleanPeerId(to) != null) env["to"] = CleanPeerId(to);
            if (!string.IsNullOrEmpty(auth)) env["auth"] = auth;
            return env;
        }

        public static JsonObject MakeAuth(string forPeerId, string fromPeerId,
                                          string proof) =>
            new JsonObject { ["kind"]="auth", ["v"]=Version,
                ["for"]=forPeerId, ["from"]=fromPeerId, ["proof"]=proof };
        public static JsonObject MakeAuthResult(bool ok, string reason,
                                                long? retryAfterMs) =>
            new JsonObject { ["kind"]="auth-result", ["v"]=Version,
                ["ok"]=ok,
                ["reason"]= reason == null ? null : JsonValue.Create(reason),
                ["retryAfterMs"]= retryAfterMs == null
                    ? null : JsonValue.Create(retryAfterMs.Value) };

        private static void WriteU16(byte[] b, int o, ushort v)
        { b[o] = (byte)(v >> 8); b[o+1] = (byte)v; }
        private static void WriteU32(byte[] b, int o, uint v)
        { b[o]=(byte)(v>>24); b[o+1]=(byte)(v>>16); b[o+2]=(byte)(v>>8); b[o+3]=(byte)v; }
        private static ushort ReadU16(byte[] b, int o) => (ushort)((b[o] << 8) | b[o+1]);
        private static uint ReadU32(byte[] b, int o) =>
            ((uint)b[o]<<24)|((uint)b[o+1]<<16)|((uint)b[o+2]<<8)|b[o+3];
    }

    public enum FrameType : byte
    {
        Hello = 1, Welcome = 2, Chat = 3, Ack = 4, Nack = 5,
        Ping = 6, Pong = 7, Bye = 8, Auth = 9, AuthResult = 10, Typing = 11
    }
    public enum AckStatus : byte
    {
        Accepted = 0, Malformed = 1, StoredAtRelay = 2, PrivateRejected = 3
    }

    public sealed class Frame
    {
        public FrameType Type;
        public uint MessageId;
        public int Seq, Total;
        public bool Relayed;
        public byte[] Payload = Array.Empty<byte>();
    }

    public enum AssemblyStatus { Waiting, Complete, Duplicate, Dropped }
    public sealed class AssemblyResult
    {
        public AssemblyStatus Status;
        public uint MessageId;
        public FrameType Type;
        public byte[] Payload;
        public List<int> Missing = new List<int>();
        public bool SawLastChunk;
    }

    public sealed class PacketAssembler
    {
        private sealed class Partial
        {
            public FrameType Type; public int Total, Bytes;
            public Dictionary<int, byte[]> Chunks = new Dictionary<int, byte[]>();
            public DateTime At;
        }
        private readonly Dictionary<uint, Partial> _partials =
            new Dictionary<uint, Partial>();
        private readonly Queue<uint> _doneOrder = new Queue<uint>();
        private readonly HashSet<uint> _done = new HashSet<uint>();

        public AssemblyResult Push(Frame frame)
        {
            Prune();
            uint id = frame.MessageId;
            if (_done.Contains(id))
                return new AssemblyResult { Status=AssemblyStatus.Duplicate,
                    MessageId=id, Type=frame.Type };
            if (!_partials.TryGetValue(id, out Partial p))
            {
                while (_partials.Count >= 32)
                {
                    uint oldest = 0; DateTime at = DateTime.MaxValue;
                    foreach (var kv in _partials)
                        if (kv.Value.At < at) { at = kv.Value.At; oldest = kv.Key; }
                    _partials.Remove(oldest);
                }
                p = new Partial { Type=frame.Type, Total=frame.Total, At=DateTime.UtcNow };
                _partials[id] = p;
            }
            if (p.Type != frame.Type || p.Total != frame.Total)
            { _partials.Remove(id);
              return new AssemblyResult { Status=AssemblyStatus.Dropped,
                  MessageId=id, Type=frame.Type }; }
            if (p.Chunks.TryGetValue(frame.Seq, out byte[] existing))
            {
                bool same = existing.Length == frame.Payload.Length;
                if (same) for (int i=0;i<existing.Length;i++)
                    if (existing[i] != frame.Payload[i]) { same=false; break; }
                if (!same) { _partials.Remove(id);
                    return new AssemblyResult { Status=AssemblyStatus.Dropped,
                        MessageId=id, Type=frame.Type }; }
            }
            else
            {
                p.Bytes += frame.Payload.Length;
                if (p.Bytes > PlaneChatProtocol.MaxEnvelopeBytes)
                { _partials.Remove(id);
                  return new AssemblyResult { Status=AssemblyStatus.Dropped,
                      MessageId=id, Type=frame.Type }; }
                p.Chunks[frame.Seq] = frame.Payload;
                p.At = DateTime.UtcNow;
            }
            if (p.Chunks.Count < p.Total)
            {
                var missing = new List<int>();
                for (int i=0;i<p.Total;i++) if (!p.Chunks.ContainsKey(i)) missing.Add(i);
                return new AssemblyResult { Status=AssemblyStatus.Waiting, MessageId=id,
                    Type=frame.Type, Missing=missing,
                    SawLastChunk = frame.Seq == p.Total - 1 };
            }
            var all = new byte[p.Bytes]; int off = 0;
            for (int i=0;i<p.Total;i++)
            { Buffer.BlockCopy(p.Chunks[i],0,all,off,p.Chunks[i].Length);
              off += p.Chunks[i].Length; }
            _partials.Remove(id);
            _done.Add(id); _doneOrder.Enqueue(id);
            while (_doneOrder.Count > 256) _done.Remove(_doneOrder.Dequeue());
            return new AssemblyResult { Status=AssemblyStatus.Complete, MessageId=id,
                Type=frame.Type, Payload=all };
        }
        private void Prune()
        {
            var stale = new List<uint>();
            foreach (var kv in _partials)
                if (DateTime.UtcNow - kv.Value.At > TimeSpan.FromSeconds(30))
                    stale.Add(kv.Key);
            foreach (uint id in stale) _partials.Remove(id);
        }
    }
}
