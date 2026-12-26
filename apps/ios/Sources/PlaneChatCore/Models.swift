import Foundation

public struct PrivateInfo: Codable, Equatable, Hashable {
    public var required: Bool
    public var salt: String       // 32 hex, public by design
    public var challenge: String  // 32 hex, public by design
    public init(required: Bool, salt: String, challenge: String) {
        self.required = required; self.salt = salt; self.challenge = challenge
    }
}

/// The local user's chosen identity: display name, avatar colour and
/// whether private mode (6-character key gate) is on. Persisted inside the
/// encrypted StoreSnapshot; the key itself never is (Keychain verifier
/// only, see PrivateGate). Initials are derived from the name, never
/// stored, so they can never disagree with it.
public struct UserProfile: Codable, Equatable {
    public static let colorCount = 8
    public static let maxNameLength = 32
    public var name: String
    /// Index into the app's avatar palette, always 0..<colorCount.
    public var colorIndex: Int
    public var privateMode: Bool
    /// Short status/availability line shown to nearby peers.
    /// Optional: old stores/hellos decode nil.
    public var status: String?
    public init(name: String, colorIndex: Int, privateMode: Bool,
                status: String? = nil) {
        self.name = Self.normalizedName(name)
        self.colorIndex = Self.clampedColorIndex(colorIndex)
        self.privateMode = privateMode
        let clean = status?.trimmingCharacters(
            in: .whitespacesAndNewlines) ?? ""
        self.status = clean.isEmpty ? nil : String(clean.prefix(60))
    }
    public var initials: String { Self.initials(for: name) }
    public static func normalizedName(_ raw: String) -> String {
        String(raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(maxNameLength))
    }
    public static func clampedColorIndex(_ index: Int) -> Int {
        ((index % colorCount) + colorCount) % colorCount
    }
    /// "Caspar Toovey" -> "CT", "caspar" -> "C", "" -> "?".
    public static func initials(for name: String) -> String {
        let words = name.split(whereSeparator: { $0.isWhitespace })
        let letters = words.prefix(2).compactMap { $0.first }
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
    /// Stable palette pick for a peer that sent no colour (older app,
    /// relay directory entry): same peerId, same colour, every launch.
    public static func colorIndex(forSeed seed: String) -> Int {
        var hash: UInt32 = 5381
        for byte in seed.utf8 { hash = hash &* 33 &+ UInt32(byte) }
        return Int(hash % UInt32(colorCount))
    }
}

public struct DirectoryEntry: Codable, Equatable {
    public var peerId: String
    public var name: String
    public var `private`: PrivateInfo?
    /// Optional avatar palette index; absent from older senders.
    public var avatarColor: Int?
    public var status: String?
    public init(peerId: String, name: String, `private`: PrivateInfo? = nil,
                avatarColor: Int? = nil, status: String? = nil) {
        self.peerId = peerId; self.name = name; self.`private` = `private`
        self.avatarColor = avatarColor; self.status = status
    }
}

/// hello / welcome envelope (kind distinguishes them).
public struct HelloEnvelope: Codable, Equatable {
    public var kind: String
    public var v: Int = 1
    public var peerId: String
    public var name: String
    public var app: String
    public var maxFrame: Int
    public var caps: [String]
    public var `private`: PrivateInfo?
    public var directory: [DirectoryEntry]?
    /// Optional avatar palette index (UserProfile.colorIndex); absent
    /// from older senders, ignored by older receivers.
    public var avatarColor: Int?
    public var status: String?
    public init(kind: String, peerId: String, name: String, app: String,
                maxFrame: Int, caps: [String], `private`: PrivateInfo? = nil,
                directory: [DirectoryEntry]? = nil, avatarColor: Int? = nil,
                status: String? = nil) {
        self.kind = kind; self.peerId = peerId; self.name = name; self.app = app
        self.maxFrame = maxFrame; self.caps = caps
        self.`private` = `private`; self.directory = directory
        self.avatarColor = avatarColor; self.status = status
    }
}

public struct ChatFrom: Codable, Equatable {
    public var peerId: String
    public var name: String
    public var avatarColor: Int?
    public init(peerId: String, name: String, avatarColor: Int? = nil) {
        self.peerId = peerId; self.name = name; self.avatarColor = avatarColor
    }
}

public struct ChatEnvelope: Codable, Equatable {
    public var kind: String = "chat"
    public var v: Int = 1
    public var id: String
    public var text: String
    public var ts: Int64
    public var from: ChatFrom?
    public var to: String?
    public var hops: Int?
    public var auth: String?
    /// Reply/quote + forward markers. Optional: old peers ignore
    /// unknown JSON fields, old envelopes decode nil here.
    public var replyToID: String?
    public var replyPreview: String?
    public var forwarded: Bool?
    public init(id: String, text: String, ts: Int64, from: ChatFrom? = nil,
                to: String? = nil, hops: Int? = nil, auth: String? = nil,
                replyToID: String? = nil, replyPreview: String? = nil,
                forwarded: Bool? = nil) {
        self.id = id; self.text = text; self.ts = ts
        self.from = from; self.to = to; self.hops = hops; self.auth = auth
        self.replyToID = replyToID; self.replyPreview = replyPreview
        self.forwarded = forwarded
    }
}

/// Typing indicator envelope (frame type 11, no ACK, never stored).
/// `auth` carries the same private-key proof as chat when the
/// recipient is private, with chatId "typing:<30s window>" so a
/// captured proof goes stale within a minute.
public struct TypingEnvelope: Codable, Equatable {
    public var kind: String = "typing"
    public var v: Int = 1
    public var ts: Int64
    public var from: ChatFrom?
    public var to: String?
    public var typing: Bool
    public var auth: String?
    public init(ts: Int64, from: ChatFrom? = nil, to: String? = nil,
                typing: Bool, auth: String? = nil) {
        self.ts = ts; self.from = from; self.to = to
        self.typing = typing; self.auth = auth
    }
    /// 30-second proof window for a millisecond timestamp.
    public static func proofWindow(ts: Int64) -> Int64 { ts / 30_000 }
    public static func proofChatID(ts: Int64) -> String {
        "typing:\(proofWindow(ts: ts))"
    }
}

public struct AuthEnvelope: Codable, Equatable {
    public var kind: String = "auth"
    public var v: Int = 1
    public var `for`: String
    public var from: String
    public var proof: String
    public init(for target: String, from: String, proof: String) {
        self.`for` = target; self.from = from; self.proof = proof
    }
}

public struct AuthResultEnvelope: Codable, Equatable {
    public var kind: String = "auth-result"
    public var v: Int = 1
    public var ok: Bool
    public var reason: String?
    public var retryAfterMs: Int?
    public init(ok: Bool, reason: String? = nil, retryAfterMs: Int? = nil) {
        self.ok = ok; self.reason = reason; self.retryAfterMs = retryAfterMs
    }
}

public struct Peer: Codable, Identifiable, Equatable, Hashable {
    public var id: String            // peerId, stable per device
    public var name: String
    public var platform: String
    public var rssi: Int?
    public var lastSeen: Date
    public var isConnected: Bool
    public var privateInfo: PrivateInfo?
    public var maxFrame: Int
    /// Avatar palette index the peer advertised; nil in stores written
    /// before profiles existed and for peers that never sent one.
    public var avatarColorIndex: Int?
    public var status: String?
    public init(id: String, name: String, platform: String, rssi: Int? = nil,
                lastSeen: Date = Date(), isConnected: Bool = false,
                privateInfo: PrivateInfo? = nil, maxFrame: Int = PlaneProtocol.defaultMaxFrame,
                avatarColorIndex: Int? = nil, status: String? = nil) {
        self.id = id; self.name = name; self.platform = platform; self.rssi = rssi
        self.lastSeen = lastSeen; self.isConnected = isConnected
        self.privateInfo = privateInfo; self.maxFrame = maxFrame
        self.avatarColorIndex = avatarColorIndex; self.status = status
    }
    public var initials: String { UserProfile.initials(for: name) }
    public var resolvedAvatarColorIndex: Int {
        avatarColorIndex.map(UserProfile.clampedColorIndex)
            ?? UserProfile.colorIndex(forSeed: id)
    }
    /// Private peers need their key (6 letters/numbers, or a
    /// legacy 5-digit key) before you can message them; everyone
    /// else is tap-and-message.
    public var isPrivate: Bool { privateInfo?.required == true }
    public static func isValidPeerID(_ id: String) -> Bool {
        (4...64).contains(id.count) && id.allSatisfy {
            $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-"
        }
    }
}

public enum MessageState: String, Codable {
    case queued, sending, sent, delivered, read, failed, received
    /// Local note for a photo/video handed to AirDrop/Shortcut/share
    /// sheet. Not sent over Bluetooth; receipt is never confirmed.
    case handedOff
}

public struct ChatMessage: Codable, Identifiable, Equatable {
    public var id: String
    public var peerID: String
    public var text: String
    public var outgoing: Bool
    public var date: Date
    public var state: MessageState
    /// MediaHandoffMethod raw value for handedOff notes. Optional so
    /// stores written before media handoff still decode (nil).
    public var handoff: String?
    public var replyToID: String?
    public var replyPreview: String?
    /// Tapback reactions keyed by reactor peerId ("me" = local user).
    public var reactions: [String: String]?
    public var edited: Bool?
    public var deleted: Bool?
    public var starred: Bool?
    public var forwarded: Bool?
    public init(id: String = UUID().uuidString, peerID: String, text: String,
                outgoing: Bool, date: Date = Date(), state: MessageState,
                handoff: String? = nil, replyToID: String? = nil,
                replyPreview: String? = nil,
                reactions: [String: String]? = nil, edited: Bool? = nil,
                deleted: Bool? = nil, starred: Bool? = nil,
                forwarded: Bool? = nil) {
        self.id = id; self.peerID = peerID; self.text = text
        self.outgoing = outgoing; self.date = date; self.state = state
        self.handoff = handoff; self.replyToID = replyToID
        self.replyPreview = replyPreview; self.reactions = reactions
        self.edited = edited; self.deleted = deleted
        self.starred = starred; self.forwarded = forwarded
    }
    public var displayText: String {
        deleted == true ? "This message was deleted" : text
    }
}

/// First-open onboarding: step 1 chooses username/colour/private
/// key, step 2 asks for Bluetooth permission and connects, then the
/// clean AirDrop-style Nearby is the whole main screen (profile,
/// pairing and key controls live behind Settings from then on).
public enum OnboardingStep: Equatable {
    case profile
    case bluetooth
    case done
}

public enum Onboarding {
    /// `onboardingDone` is tri-state on purpose: nil = store written
    /// before onboarding existed (an existing profile/identity means
    /// never nag), false = onboarding started but not finished (so a
    /// kill between steps resumes at the Bluetooth step), true = done.
    public static func step(profileChosen: Bool,
                            onboardingDone: Bool?,
                            hasLegacyIdentity: Bool) -> OnboardingStep {
        switch onboardingDone {
        case .some(true):
            return .done
        case .some(false):
            return profileChosen ? .bluetooth : .profile
        case .none:
            return (profileChosen || hasLegacyIdentity) ? .done : .profile
        }
    }
}

/// Everything persisted on disk, sealed as one AES-GCM blob (EncryptedStore).
public struct StoreSnapshot: Codable, Equatable {
    /// Nil until the first-open profile sheet is saved (and in stores
    /// written before profiles existed).
    public var profile: UserProfile?
    /// Nil in stores written before two-step onboarding; see
    /// Onboarding.step for the tri-state meaning.
    public var onboardingDone: Bool?
    public var peers: [Peer] = []
    public var messages: [ChatMessage] = []
    public var queue: [QueuedFrame] = []
    public var seenMessageIDs: [String] = []
    /// Conversations with an unread incoming message (blue dot in
    /// the list). Optional so stores written before unread tracking
    /// still decode (nil = nothing unread).
    public var unreadPeerIDs: [String]?
    /// Conversations the user locked (Face ID / passcode to open,
    /// preview hidden in the list). Optional so stores written
    /// before locked chats still decode (nil = none locked).
    /// Only the peer IDs persist; which locked chats are unlocked
    /// for the current session is in-memory only (AppModel).
    public var lockedPeerIDs: [String]?
    /// Conversation management sets. All optional: old stores
    /// decode nil (= empty).
    public var blockedPeerIDs: [String]?
    public var mutedPeerIDs: [String]?
    public var pinnedPeerIDs: [String]?
    public var archivedPeerIDs: [String]?
    public init() {}
}

/// Post-send message actions (frame type 12): reaction / edit /
/// delete / read-receipt. New frame type, so old peers drop it
/// whole (badType) and simply never see the action — the original
/// message still stands on their device. `auth` is the same
/// private-key proof as chat, chatId = this envelope's id.
public struct ControlEnvelope: Codable, Equatable {
    public var kind: String = "control"
    public var v: Int = 1
    public var id: String
    /// "reaction" | "edit" | "delete" | "read"
    public var action: String
    public var targetID: String
    /// New text (edit) or emoji (reaction; empty removes it).
    public var text: String?
    public var ts: Int64
    public var from: ChatFrom?
    public var to: String?
    public var auth: String?
    public init(id: String = UUID().uuidString, action: String,
                targetID: String, text: String? = nil, ts: Int64,
                from: ChatFrom? = nil, to: String? = nil,
                auth: String? = nil) {
        self.id = id; self.action = action; self.targetID = targetID
        self.text = text; self.ts = ts; self.from = from
        self.to = to; self.auth = auth
    }
}
