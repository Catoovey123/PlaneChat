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
    /// Small JPEG thumbnail (<=6 KB) shown instead of initials.
    /// Optional: old stores/hellos decode nil.
    public var photoData: Data?
    public init(name: String, colorIndex: Int, privateMode: Bool,
                status: String? = nil, photoData: Data? = nil) {
        self.name = Self.normalizedName(name)
        self.colorIndex = Self.clampedColorIndex(colorIndex)
        self.privateMode = privateMode
        let clean = status?.trimmingCharacters(
            in: .whitespacesAndNewlines) ?? ""
        self.status = clean.isEmpty ? nil : String(clean.prefix(60))
        self.photoData = (photoData?.count ?? 0)
            <= PlaneProtocol.maxAvatarPhotoBytes ? photoData : nil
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
    /// Base64 JPEG thumbnail; absent from older senders.
    public var avatarPhoto: String?
    public init(peerId: String, name: String, `private`: PrivateInfo? = nil,
                avatarColor: Int? = nil, status: String? = nil,
                avatarPhoto: String? = nil) {
        self.peerId = peerId; self.name = name; self.`private` = `private`
        self.avatarColor = avatarColor; self.status = status
        self.avatarPhoto = avatarPhoto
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
    /// Base64 JPEG thumbnail (<=6 KB raw); older receivers
    /// ignore the unknown field, older senders omit it.
    public var avatarPhoto: String?
    public init(kind: String, peerId: String, name: String, app: String,
                maxFrame: Int, caps: [String], `private`: PrivateInfo? = nil,
                directory: [DirectoryEntry]? = nil, avatarColor: Int? = nil,
                status: String? = nil, avatarPhoto: String? = nil) {
        self.kind = kind; self.peerId = peerId; self.name = name; self.app = app
        self.maxFrame = maxFrame; self.caps = caps
        self.`private` = `private`; self.directory = directory
        self.avatarColor = avatarColor; self.status = status
        self.avatarPhoto = avatarPhoto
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
    /// Set when typing in a group (fanned out per member).
    public var groupID: String?
    public init(ts: Int64, from: ChatFrom? = nil, to: String? = nil,
                typing: Bool, auth: String? = nil,
                groupID: String? = nil) {
        self.ts = ts; self.from = from; self.to = to
        self.typing = typing; self.auth = auth
        self.groupID = groupID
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
    /// JPEG thumbnail the peer advertised in hello; nil for
    /// older peers/stores. Groups never have one (colour avatar).
    public var avatarPhotoData: Data?
    public init(id: String, name: String, platform: String, rssi: Int? = nil,
                lastSeen: Date = Date(), isConnected: Bool = false,
                privateInfo: PrivateInfo? = nil, maxFrame: Int = PlaneProtocol.defaultMaxFrame,
                avatarColorIndex: Int? = nil, status: String? = nil,
                avatarPhotoData: Data? = nil) {
        self.id = id; self.name = name; self.platform = platform; self.rssi = rssi
        self.lastSeen = lastSeen; self.isConnected = isConnected
        self.privateInfo = privateInfo; self.maxFrame = maxFrame
        self.avatarColorIndex = avatarColorIndex; self.status = status
        self.avatarPhotoData = avatarPhotoData
    }
    /// Groups ride the conversation machinery as a synthetic
    /// peer (platform "group", id "grp-…") so list/lock/mute/
    /// pin/archive/search all work unchanged.
    public var isGroup: Bool { platform == "group" }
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
    /// Group messages: who actually sent it (peerID is the
    /// group). Nil for 1:1, where peerID already says who.
    public var senderID: String?
    public var senderName: String?
    /// "photo" | "voice" for chunked-media messages; the bytes
    /// live in mediaData (sealed in the encrypted store).
    public var mediaKind: String?
    public var mediaData: Data?
    public var mediaDuration: Double?
    public init(id: String = UUID().uuidString, peerID: String, text: String,
                outgoing: Bool, date: Date = Date(), state: MessageState,
                handoff: String? = nil, replyToID: String? = nil,
                replyPreview: String? = nil,
                reactions: [String: String]? = nil, edited: Bool? = nil,
                deleted: Bool? = nil, starred: Bool? = nil,
                forwarded: Bool? = nil, senderID: String? = nil,
                senderName: String? = nil, mediaKind: String? = nil,
                mediaData: Data? = nil, mediaDuration: Double? = nil) {
        self.id = id; self.peerID = peerID; self.text = text
        self.outgoing = outgoing; self.date = date; self.state = state
        self.handoff = handoff; self.replyToID = replyToID
        self.replyPreview = replyPreview; self.reactions = reactions
        self.edited = edited; self.deleted = deleted
        self.starred = starred; self.forwarded = forwarded
        self.senderID = senderID; self.senderName = senderName
        self.mediaKind = mediaKind; self.mediaData = mediaData
        self.mediaDuration = mediaDuration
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
    /// Group chats the user is in. Optional: old stores nil.
    public var groups: [GroupChat]?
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
    /// Set for group reactions/edit/delete (fanned out per
    /// member). Old peers ignore the field and find no such
    /// 1:1 message, so nothing happens on their device.
    public var groupID: String?
    public init(id: String = UUID().uuidString, action: String,
                targetID: String, text: String? = nil, ts: Int64,
                from: ChatFrom? = nil, to: String? = nil,
                auth: String? = nil, groupID: String? = nil) {
        self.id = id; self.action = action; self.targetID = targetID
        self.text = text; self.ts = ts; self.from = from
        self.to = to; self.auth = auth; self.groupID = groupID
    }
}

/// A group chat. Membership is a plain peerId list including
/// the local user; there is no server and no group key — a
/// group message is fanned out pairwise to every member over
/// their normal 1:1 BLE link (private members still need
/// their key proof per copy). Anyone in range who is not a
/// member drops the frame (addressed `to` a member, and the
/// receiver checks it is itself in memberIDs).
public struct GroupChat: Codable, Equatable, Identifiable {
    public var id: String            // "grp-…" synthetic peer id
    public var name: String
    public var colorIndex: Int
    public var memberIDs: [String]   // includes creator + self
    public var creatorID: String
    public var createdAt: Date
    public init(id: String, name: String, colorIndex: Int,
                memberIDs: [String], creatorID: String,
                createdAt: Date = Date()) {
        self.id = id
        self.name = String(name.trimmingCharacters(
            in: .whitespacesAndNewlines).prefix(48))
        self.colorIndex = UserProfile.clampedColorIndex(colorIndex)
        self.memberIDs = Array(Set(memberIDs)).sorted()
        self.creatorID = creatorID
        self.createdAt = createdAt
    }
    public static func isGroupID(_ id: String) -> Bool {
        id.hasPrefix("grp-") && Peer.isValidPeerID(id)
    }
}

/// Group envelope (frame type 13). Actions:
/// "create" / "update" carry the full group snapshot (name,
/// colour, members) so a member who was out of range catches
/// up from any later update; "leave" = sender left (or, from
/// the creator with `removedID`, removed that member);
/// "message" is a group chat message. Fanned out: one copy
/// per member, `to` = that member, auth = that member's
/// private-key proof when they are private.
public struct GroupEnvelope: Codable, Equatable {
    public var kind: String = "group"
    public var v: Int = 1
    public var id: String
    public var action: String
    public var groupID: String
    public var groupName: String?
    public var colorIndex: Int?
    public var memberIDs: [String]?
    public var creatorID: String?
    public var removedID: String?
    public var text: String?
    public var ts: Int64
    public var from: ChatFrom?
    public var to: String?
    public var auth: String?
    public var replyToID: String?
    public var replyPreview: String?
    public init(id: String = UUID().uuidString, action: String,
                groupID: String, groupName: String? = nil,
                colorIndex: Int? = nil, memberIDs: [String]? = nil,
                creatorID: String? = nil, removedID: String? = nil,
                text: String? = nil, ts: Int64,
                from: ChatFrom? = nil, to: String? = nil,
                auth: String? = nil, replyToID: String? = nil,
                replyPreview: String? = nil) {
        self.id = id; self.action = action; self.groupID = groupID
        self.groupName = groupName; self.colorIndex = colorIndex
        self.memberIDs = memberIDs; self.creatorID = creatorID
        self.removedID = removedID; self.text = text; self.ts = ts
        self.from = from; self.to = to; self.auth = auth
        self.replyToID = replyToID; self.replyPreview = replyPreview
    }
}

/// One chunk of a photo/voice message (frame type 14). The
/// whole media item shares `id` (= the ChatMessage id);
/// chunks may arrive in any order and are reassembled by
/// seq. Every chunk carries the metadata, so any single
/// chunk identifies the item (progress = chunks seen/total).
/// Fanned out per recipient like group messages; groupID set
/// when the media belongs to a group thread.
public struct MediaEnvelope: Codable, Equatable {
    public var kind: String = "media"
    public var v: Int = 1
    public var id: String
    /// "photo" | "voice"
    public var mediaKind: String
    public var seq: Int
    public var total: Int
    /// Base64 raw chunk (<= PlaneProtocol.mediaChunkBytes).
    public var chunk: String
    public var totalBytes: Int
    public var duration: Double?
    public var caption: String?
    public var groupID: String?
    public var groupName: String?
    public var memberIDs: [String]?
    public var ts: Int64
    public var from: ChatFrom?
    public var to: String?
    public var auth: String?
    public init(id: String, mediaKind: String, seq: Int, total: Int,
                chunk: String, totalBytes: Int,
                duration: Double? = nil, caption: String? = nil,
                groupID: String? = nil, groupName: String? = nil,
                memberIDs: [String]? = nil, ts: Int64,
                from: ChatFrom? = nil, to: String? = nil,
                auth: String? = nil) {
        self.id = id; self.mediaKind = mediaKind
        self.seq = seq; self.total = total; self.chunk = chunk
        self.totalBytes = totalBytes; self.duration = duration
        self.caption = caption; self.groupID = groupID
        self.groupName = groupName; self.memberIDs = memberIDs
        self.ts = ts; self.from = from; self.to = to; self.auth = auth
    }
    /// Split media bytes into chunk envelopes for one recipient.
    public static func chunks(id: String, mediaKind: String,
                              data: Data, duration: Double? = nil,
                              caption: String? = nil,
                              groupID: String? = nil,
                              groupName: String? = nil,
                              memberIDs: [String]? = nil, ts: Int64,
                              from: ChatFrom?, to: String?,
                              auth: String?) -> [MediaEnvelope] {
        let size = PlaneProtocol.mediaChunkBytes
        let total = max(1, (data.count + size - 1) / size)
        return (0..<total).map { seq in
            let start = seq * size
            let end = min(start + size, data.count)
            return MediaEnvelope(
                id: id, mediaKind: mediaKind, seq: seq, total: total,
                chunk: data.subdata(in: start..<end)
                    .base64EncodedString(),
                totalBytes: data.count, duration: duration,
                caption: caption, groupID: groupID,
                groupName: groupName, memberIDs: memberIDs,
                ts: ts, from: from, to: to, auth: auth)
        }
    }
}

/// Reassembles chunked media by id. Bounded: items over the
/// caps or with inconsistent metadata are dropped, partials
/// expire so a half-sent photo cannot pin memory forever.
public final class MediaReassembler {
    public struct Partial {
        public var envelope: MediaEnvelope  // first chunk seen
        public var parts: [Int: Data] = [:]
        public var updatedAt = Date()
        public var progress: Double {
            envelope.total > 0
                ? Double(parts.count) / Double(envelope.total) : 0
        }
    }
    public private(set) var partials: [String: Partial] = [:]
    public init() {}
    /// Returns the assembled bytes when the last chunk lands.
    public func ingest(_ env: MediaEnvelope) -> Data? {
        let cap = env.mediaKind == "voice"
            ? PlaneProtocol.maxVoiceBytes
            : PlaneProtocol.maxPhotoBytes
        guard env.total >= 1, env.total <= 64,
              env.seq >= 0, env.seq < env.total,
              env.totalBytes >= 1, env.totalBytes <= cap,
              let raw = Data(base64Encoded: env.chunk),
              raw.count <= PlaneProtocol.mediaChunkBytes
        else { return nil }
        var partial = partials[env.id] ?? Partial(envelope: env)
        guard partial.envelope.total == env.total,
              partial.envelope.totalBytes == env.totalBytes,
              partial.envelope.mediaKind == env.mediaKind
        else { return nil }
        partial.parts[env.seq] = raw
        partial.updatedAt = Date()
        partials[env.id] = partial
        guard partial.parts.count == env.total else { return nil }
        var joined = Data()
        for seq in 0..<env.total {
            guard let part = partial.parts[seq] else { return nil }
            joined.append(part)
        }
        partials[env.id] = nil
        guard joined.count == env.totalBytes else { return nil }
        return joined
    }
    public func progress(id: String) -> Double? {
        partials[id]?.progress
    }
    public func prune(olderThan seconds: TimeInterval = 600) {
        let cutoff = Date().addingTimeInterval(-seconds)
        partials = partials.filter { $0.value.updatedAt > cutoff }
    }
}
