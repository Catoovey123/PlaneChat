import Foundation

public struct PrivateInfo: Codable, Equatable {
    public var required: Bool
    public var salt: String       // 32 hex, public by design
    public var challenge: String  // 32 hex, public by design
    public init(required: Bool, salt: String, challenge: String) {
        self.required = required; self.salt = salt; self.challenge = challenge
    }
}

public struct DirectoryEntry: Codable, Equatable {
    public var peerId: String
    public var name: String
    public var `private`: PrivateInfo?
    public init(peerId: String, name: String, `private`: PrivateInfo? = nil) {
        self.peerId = peerId; self.name = name; self.`private` = `private`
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
    public init(kind: String, peerId: String, name: String, app: String,
                maxFrame: Int, caps: [String], `private`: PrivateInfo? = nil,
                directory: [DirectoryEntry]? = nil) {
        self.kind = kind; self.peerId = peerId; self.name = name; self.app = app
        self.maxFrame = maxFrame; self.caps = caps
        self.`private` = `private`; self.directory = directory
    }
}

public struct ChatFrom: Codable, Equatable {
    public var peerId: String
    public var name: String
    public init(peerId: String, name: String) { self.peerId = peerId; self.name = name }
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
    public init(id: String, text: String, ts: Int64, from: ChatFrom? = nil,
                to: String? = nil, hops: Int? = nil, auth: String? = nil) {
        self.id = id; self.text = text; self.ts = ts
        self.from = from; self.to = to; self.hops = hops; self.auth = auth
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
    public init(id: String, name: String, platform: String, rssi: Int? = nil,
                lastSeen: Date = Date(), isConnected: Bool = false,
                privateInfo: PrivateInfo? = nil, maxFrame: Int = PlaneProtocol.defaultMaxFrame) {
        self.id = id; self.name = name; self.platform = platform; self.rssi = rssi
        self.lastSeen = lastSeen; self.isConnected = isConnected
        self.privateInfo = privateInfo; self.maxFrame = maxFrame
    }
    public static func isValidPeerID(_ id: String) -> Bool {
        (4...64).contains(id.count) && id.allSatisfy {
            $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" || $0 == "-"
        }
    }
}

public enum MessageState: String, Codable {
    case queued, sending, sent, delivered, failed, received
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
    public init(id: String = UUID().uuidString, peerID: String, text: String,
                outgoing: Bool, date: Date = Date(), state: MessageState,
                handoff: String? = nil) {
        self.id = id; self.peerID = peerID; self.text = text
        self.outgoing = outgoing; self.date = date; self.state = state
        self.handoff = handoff
    }
}

/// Everything persisted on disk, sealed as one AES-GCM blob (EncryptedStore).
public struct StoreSnapshot: Codable, Equatable {
    public var peers: [Peer] = []
    public var messages: [ChatMessage] = []
    public var queue: [QueuedFrame] = []
    public var seenMessageIDs: [String] = []
    public init() {}
}
