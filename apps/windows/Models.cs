using System;
using System.Collections.Generic;
using System.Text.Json.Serialization;

namespace PlaneChat
{
    // A passenger seen nearby over Bluetooth. No sample/demo people:
    // this list only ever contains real announced peers (plus people you
    // have chatted with before, kept for history, marked not nearby).
    public sealed class Passenger
    {
        public string Id { get; set; }
        public string Label { get; set; }
        public bool Nearby { get; set; }
        public long LastSeenMs { get; set; }
        // From their hello/directory: they require a key proof to message.
        public bool PrivateRequired { get; set; }
        public string PrivateSalt { get; set; }
        public string PrivateChallenge { get; set; }
        // Transient BLE signal (dBm); only for peers we discovered
        // ourselves (not via relay/directory). Never persisted.
        [JsonIgnore] public int? SignalDbm { get; set; }
        public string StatusText => Nearby
            ? "Nearby now"
            : "Not in range — messages wait in your outbox";
        public override string ToString() => Label;
    }

    // HandedOff: local note for a photo/video handed to Windows Share /
    // nearby sharing via Explorer (not AirDrop). Not sent over
    // Bluetooth; receipt is never confirmed. Appended last so the
    // numeric values of existing states in stored JSON stay stable.
    public enum MessageState { Waiting, Sending, Delivered, HeldByHost, Received, Failed, HandedOff }

    public sealed class ChatMessage
    {
        public string Mid { get; set; }
        public string PassengerId { get; set; }
        public string Body { get; set; }
        public bool Mine { get; set; }
        public long SentAt { get; set; }
        public MessageState State { get; set; }
        // Handoff kind for HandedOff notes (e.g. "windows-share-explorer").
        // Optional/backward compatible: absent in older stores -> null.
        public string Handoff { get; set; }
        public string StateText => State switch
        {
            MessageState.Waiting => "Waiting for someone in range",
            MessageState.Sending => "Sending…",
            MessageState.Delivered => "Delivered",
            MessageState.HeldByHost => "Stored at relay — not delivered yet",
            MessageState.Received => "",
            MessageState.HandedOff => "Handed off — PlaneChat can't confirm receipt",
            _ => "Couldn't send — will retry"
        };
    }

    public sealed class OutboxItem
    {
        public string Mid { get; set; }
        public string ToId { get; set; }
        public string Body { get; set; }
        public long SentAt { get; set; }
        public int Attempts { get; set; }
        public string Reason { get; set; }
    }

    // Profile/avatar helpers, mirrored in Android Models.kt (same
    // palette, initials and derived colour). The wire protocol carries
    // only the name, so a peer's circle colour is derived from their
    // peer id; your own chosen colour is stored locally for preview.
    public static class Profile
    {
        public static readonly string[] ColorNames = { "Sky", "Violet",
            "Pink", "Orange", "Green", "Teal", "Indigo", "Rose" };
        // ARGB ints; MainForm converts with Color.FromArgb.
        public static readonly int[] Colors = {
            unchecked((int)0xFF0284C7), unchecked((int)0xFF7C3AED),
            unchecked((int)0xFFDB2777), unchecked((int)0xFFEA580C),
            unchecked((int)0xFF16A34A), unchecked((int)0xFF0D9488),
            unchecked((int)0xFF4F46E5), unchecked((int)0xFFE11D48) };
        public static int ColorAt(int index) =>
            Colors[((index % Colors.Length) + Colors.Length) % Colors.Length];
        public static int DerivedIndex(string peerId)
        {
            int h = 0;
            foreach (char c in peerId ?? "") h = unchecked(h * 31 + c);
            return ((h % Colors.Length) + Colors.Length) % Colors.Length;
        }
        public static string Initials(string name)
        {
            var parts = (name ?? "").Trim().Split(
                new[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length == 0) return "?";
            string first = char.ToUpperInvariant(parts[0][0]).ToString();
            return parts.Length > 1
                ? first + char.ToUpperInvariant(parts[1][0]) : first;
        }
        // RSSI -> rough closeness (log-distance estimate, "~" always:
        // seats/bodies skew it; a word + bars, never a promise).
        public static string SignalLabel(int? dbm, bool nearby)
        {
            if (!nearby) return "Not in range";
            if (dbm == null) return "Nearby";
            double metres = Math.Pow(10.0, (-59.0 - dbm.Value) / 20.0);
            string dist = metres < 1.5 ? "~1 m"
                : metres < 10 ? "~" + Math.Round(metres) + " m" : "10 m+";
            string word = dbm >= -55 ? "Very close"
                : dbm >= -67 ? "Close" : dbm >= -78 ? "Nearby" : "Far";
            string bars = dbm >= -55 ? "●●●●"
                : dbm >= -67 ? "●●●○" : dbm >= -78 ? "●●○○" : "●○○○";
            return bars + " " + word + " · " + dist;
        }
        public static int SignalBucket(int? dbm) =>
            dbm == null ? -1 : dbm >= -55 ? 3 : dbm >= -67 ? 2
            : dbm >= -78 ? 1 : 0;
    }

    // First-open onboarding: step 1 username/colour/private key,
    // step 2 Bluetooth connect, then clean AirDrop-style Nearby
    // (profile/pairing/key controls behind Settings from then on).
    public enum OnboardingStep { Profile, Bluetooth, Done }

    public static class Onboarding
    {
        // onboardingDone is tri-state: null = state written before
        // onboarding existed (existing profile/identity = never nag),
        // false = started but not finished (resume at Bluetooth
        // step), true = done.
        public static OnboardingStep Step(bool profileChosen,
            bool? onboardingDone, bool hasLegacyIdentity)
        {
            if (onboardingDone == true) return OnboardingStep.Done;
            if (onboardingDone == false)
                return profileChosen ? OnboardingStep.Bluetooth
                                     : OnboardingStep.Profile;
            return (profileChosen || hasLegacyIdentity)
                ? OnboardingStep.Done : OnboardingStep.Profile;
        }
    }

    public sealed class AppState
    {
        public string MyId { get; set; } = Identity.NewPassengerId();
        public string MyLabel { get; set; } = "Passenger";
        // First-open profile sheet completed (name/avatar chosen).
        // Username/profile persist in the encrypted on-device cache
        // and survive restart; edit in Settings.
        public bool ProfileChosen { get; set; }
        // Two-step onboarding finished; null in pre-onboarding state.
        public bool? OnboardingDone { get; set; }
        public int AvatarColorIndex { get; set; }
        public List<Passenger> Passengers { get; set; } = new List<Passenger>();
        public List<ChatMessage> Messages { get; set; } = new List<ChatMessage>();
        public List<OutboxItem> Outbox { get; set; } = new List<OutboxItem>();
        // Private mode: others need my 10-character key to message me.
        // Only the PBKDF2 verifier is stored, never the key.
        public bool PrivateModeEnabled { get; set; }
        public string MyPrivateSalt { get; set; }
        public string MyPrivateVerifier { get; set; }
        public string MyPrivateChallenge { get; set; }
        public int PrivateFailures { get; set; }
        public long PrivateCooldownUntilMs { get; set; }
        // peerId -> verifier hex derived from a key they shared with me,
        // so I can make proofs without storing their plain key.
        public Dictionary<string, string> PeerVerifiers { get; set; } =
            new Dictionary<string, string>();
        // Conversations with unread incoming messages (blue dot).
        public List<string> UnreadIds { get; set; } = new List<string>();
        public bool HostForOthers { get; set; } = true;   // advertise + pass on
        public bool LookForPassengers { get; set; } = true; // scan + connect
    }

    public static class Identity
    {
        public static string NewPassengerId() =>
            "pc-" + Guid.NewGuid().ToString("N").Substring(0, 12);
        public static string NewMessageId() =>
            "t-" + Guid.NewGuid().ToString("N").Substring(0, 20);
    }
}
