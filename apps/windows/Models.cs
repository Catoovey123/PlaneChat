using System;
using System.Collections.Generic;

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

    public sealed class AppState
    {
        public string MyId { get; set; } = Identity.NewPassengerId();
        public string MyLabel { get; set; } = "Passenger";
        public List<Passenger> Passengers { get; set; } = new List<Passenger>();
        public List<ChatMessage> Messages { get; set; } = new List<ChatMessage>();
        public List<OutboxItem> Outbox { get; set; } = new List<OutboxItem>();
        // Private mode: others need my 5-digit key to message me.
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
