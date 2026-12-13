// PrivateKeyGate.cs — PlaneChat private mode per docs/PROTOCOL.md.
// "Someone needs your key to message you." My hello carries
// private:{required,salt,challenge}; senders prove they know my
// key without sending it:
//   verifier = PBKDF2-HMAC-SHA256(key, saltBytes, 60000, 32) hex
//   proof    = SHA256("planechat-private-v1:"+verifier+":"+challenge
//                     +":"+context) hex
//   contexts: auth handshake "<target>:<sender>",
//             per-message  "<target>:<sender>:<chatId>" in chat.auth
// I store only my verifier. For peers who shared their key with me I
// cache their verifier (in encrypted state), never the plain key.
// Wrong/missing proof: drop + ACK 3 / auth-result ok:false.
// 5 failures -> 60 s cooldown, even correct proofs rejected.
// Rotation: new key+salt+challenge, re-hello; old proofs die.
// Share code: PLANECHAT1:<peerId>:<10 letters/numbers, uppercase>
// (QR text). New keys: exactly 10 chars A-Za-z0-9 (no symbols/
// spaces), case-insensitive, normalised to uppercase before
// PBKDF2/storage/share/display; generated keys are 10 chars from
// A-Z0-9. Legacy exactly-5-digit keys are accepted only when
// entering/verifying a peer's old key or parsing a share code (and
// an existing stored legacy verifier keeps working); never when
// setting/rotating my own key or in onboarding.
// Honest limit: a legacy key is still only 100k combos; captured
// salt+challenge+proof can be brute-forced offline (PBKDF2 slows
// it). Convenience gate against nearby strangers, not strong crypto.
using System;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using PlaneChat.Protocol;

namespace PlaneChat
{
    public sealed class PrivateKeyGate
    {
        public const int Iterations = 60_000;
        public const int FailuresBeforeCooldown = 5;
        public const int CooldownSeconds = 60;

        private readonly AppState _state;
        public PrivateKeyGate(AppState state)
        {
            _state = state;
            // Fresh challenge each launch; salt/verifier persist until rotate.
            if (_state.PrivateModeEnabled && _state.MyPrivateVerifier != null)
                _state.MyPrivateChallenge = RandomHex16();
        }

        public bool Enabled => _state.PrivateModeEnabled &&
                               _state.MyPrivateVerifier != null;

        public PlaneChatProtocol.PrivateInfo MyPrivateInfo =>
            Enabled ? new PlaneChatProtocol.PrivateInfo {
                Required = true,
                Salt = _state.MyPrivateSalt,
                Challenge = _state.MyPrivateChallenge } : null;

        // ASCII-uppercase (a-z -> A-Z; legacy digits unchanged).
        public static string Normalize(string key)
        {
            if (key == null) return null;
            char[] chars = key.ToCharArray();
            for (int i = 0; i < chars.Length; i++)
                if (chars[i] >= 'a' && chars[i] <= 'z')
                    chars[i] = (char)(chars[i] - 32);
            return new string(chars);
        }
        // NEW key format only: exactly 10 chars, A-Za-z0-9.
        public static bool IsKeyFormat(string key) =>
            key != null && Regex.IsMatch(key, "^[A-Za-z0-9]{10}$");
        // Legacy key format: exactly 5 digits.
        public static bool IsLegacy(string key) =>
            key != null && Regex.IsMatch(key, "^[0-9]{5}$");
        // Accepted for a peer's key / share code: new or legacy.
        // NOT for setting/rotating my own key or onboarding.
        public static bool IsAccepted(string key) =>
            IsKeyFormat(key) || IsLegacy(key);
        // GetInt32(from, to) is unbiased (rejection sampling
        // internally), so each of the 36 chars is uniform.
        public static string GenerateKey()
        {
            const string alphabet =
                "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
            char[] chars = new char[10];
            for (int i = 0; i < chars.Length; i++)
                chars[i] = alphabet[
                    RandomNumberGenerator.GetInt32(0, alphabet.Length)];
            return new string(chars);
        }
        public string ShareCode(string key) =>
            "PLANECHAT1:" + _state.MyId + ":" + Normalize(key);

        public static bool TryParseShareCode(string text, out string peerId,
                                             out string key)
        {
            peerId = null; key = null;
            if (string.IsNullOrWhiteSpace(text)) return false;
            var parts = text.Trim().Split(':');
            if (parts.Length != 3 || parts[0] != "PLANECHAT1") return false;
            peerId = PlaneChatProtocol.CleanPeerId(parts[1]);
            key = Normalize(parts[2]);
            return peerId != null && IsAccepted(key);
        }

        // Set/rotate my key. Caller shows share code once, discards key.
        public bool SetMyKey(string key)
        {
            // Own key: NEW format only, never a legacy 5-digit key.
            if (!IsKeyFormat(key)) return false;
            _state.MyPrivateSalt = RandomHex16();
            _state.MyPrivateVerifier = VerifierHex(key, _state.MyPrivateSalt);
            _state.MyPrivateChallenge = RandomHex16();
            _state.PrivateFailures = 0;
            _state.PrivateCooldownUntilMs = 0;
            _state.PrivateModeEnabled = true;
            return true;
        }
        public void Disable()
        {
            _state.PrivateModeEnabled = false;
            _state.MyPrivateVerifier = null;
            _state.MyPrivateSalt = null;
            _state.MyPrivateChallenge = null;
        }

        // Cache a peer's verifier from a key they shared with me.
        public bool RememberPeerKey(Passenger peer, string key)
        {
            // Peer's key: new format, or their legacy 5-digit key.
            if (peer == null || !IsAccepted(key) ||
                string.IsNullOrEmpty(peer.PrivateSalt)) return false;
            _state.PeerVerifiers ??= new System.Collections.Generic
                .Dictionary<string, string>();
            _state.PeerVerifiers[peer.Id] = VerifierHex(key, peer.PrivateSalt);
            return true;
        }
        public bool HasPeerVerifier(string peerId) =>
            _state.PeerVerifiers != null &&
            _state.PeerVerifiers.ContainsKey(peerId);
        public void ForgetPeerVerifier(string peerId) =>
            _state.PeerVerifiers?.Remove(peerId);

        // Proof to message a private peer (per-message context).
        public string ProofForChat(Passenger peer, string chatId)
        {
            if (peer == null || !HasPeerVerifier(peer.Id) ||
                string.IsNullOrEmpty(peer.PrivateChallenge)) return null;
            return ProofHex(_state.PeerVerifiers[peer.Id], peer.PrivateChallenge,
                            peer.Id + ":" + _state.MyId + ":" + chatId);
        }
        public string ProofForAuth(Passenger peer)
        {
            if (peer == null || !HasPeerVerifier(peer.Id) ||
                string.IsNullOrEmpty(peer.PrivateChallenge)) return null;
            return ProofHex(_state.PeerVerifiers[peer.Id], peer.PrivateChallenge,
                            peer.Id + ":" + _state.MyId);
        }

        // Proof check with no rate-limit penalty (typing: noise
        // must not lock out real messages).
        public bool VerifyProofNoPenalty(string senderId, string chatId,
                                         string proof)
        {
            if (!Enabled) return true;
            string expected = ProofHex(_state.MyPrivateVerifier,
                _state.MyPrivateChallenge,
                _state.MyId + ":" + senderId + ":" + chatId);
            return proof != null && FixedTimeEqualsHex(expected, proof);
        }

        public enum VerifyOutcome { Ok, Rejected, Cooldown }
        // Verify an incoming proof addressed to me. Counts failures and
        // enforces cooldown (even correct proofs rejected in cooldown).
        public VerifyOutcome VerifyIncoming(string senderId, string chatId,
                                            string proof, out long retryAfterMs)
        {
            retryAfterMs = 0;
            if (!Enabled) return VerifyOutcome.Ok;
            long now = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds();
            if (_state.PrivateCooldownUntilMs > now)
            {
                retryAfterMs = _state.PrivateCooldownUntilMs - now;
                return VerifyOutcome.Cooldown;
            }
            string context = chatId == null
                ? _state.MyId + ":" + senderId
                : _state.MyId + ":" + senderId + ":" + chatId;
            string expected = ProofHex(_state.MyPrivateVerifier,
                                       _state.MyPrivateChallenge, context);
            bool ok = proof != null && FixedTimeEqualsHex(expected, proof);
            if (ok)
            {
                _state.PrivateFailures = 0;
                return VerifyOutcome.Ok;
            }
            _state.PrivateFailures++;
            if (_state.PrivateFailures >= FailuresBeforeCooldown)
            {
                _state.PrivateCooldownUntilMs = now + CooldownSeconds * 1000L;
                _state.PrivateFailures = 0;
                retryAfterMs = CooldownSeconds * 1000L;
                return VerifyOutcome.Cooldown;
            }
            return VerifyOutcome.Rejected;
        }

        public static string VerifierHex(string key, string saltHex)
        {
            byte[] salt = Convert.FromHexString(saltHex);
            byte[] hash = Rfc2898DeriveBytes.Pbkdf2(Normalize(key), salt,
                Iterations,
                HashAlgorithmName.SHA256, 32);
            return Convert.ToHexString(hash).ToLowerInvariant();
        }
        public static string ProofHex(string verifierHex, string challenge,
                                      string context)
        {
            string material = "planechat-private-v1:" + verifierHex + ":" +
                              challenge + ":" + context;
            byte[] hash = SHA256.HashData(Encoding.UTF8.GetBytes(material));
            return Convert.ToHexString(hash).ToLowerInvariant();
        }
        private static bool FixedTimeEqualsHex(string a, string b)
        {
            try
            {
                return CryptographicOperations.FixedTimeEquals(
                    Convert.FromHexString(a), Convert.FromHexString(b));
            }
            catch { return false; }
        }
        private static string RandomHex16() =>
            Convert.ToHexString(RandomNumberGenerator.GetBytes(16))
                .ToLowerInvariant();
    }
}
