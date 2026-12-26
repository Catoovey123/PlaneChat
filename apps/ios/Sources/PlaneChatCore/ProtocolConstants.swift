import Foundation

/// PlaneChat Protocol v1 — mirrors docs/PROTOCOL.md byte-for-byte.
/// If this file and the doc disagree, the doc + shared/test_vectors.json win.
public enum PlaneProtocol {
    public static let version: UInt8 = 1
    public static let serviceUUID = "706C616E-6563-4841-5400-000000000001"
    public static let inboxUUID = "706C616E-6563-4841-5400-000000000002"
    public static let outboxUUID = "706C616E-6563-4841-5400-000000000003"
    public static let magic: UInt8 = 0x50 // 'P'
    public static let headerBytes = 12
    public static let trailerBytes = 4   // CRC-32
    public static let defaultMaxFrame = 20
    public static let maxSendFrame = 512
    public static let maxReceiveFrame = 1024
    public static let maxEnvelopeBytes = 64 * 1024
    public static let maxChatChars = 4000
    public static let ackTimeout: TimeInterval = 4
    public static let maxRetries = 3
    public static let queueTTL: TimeInterval = 60 * 60
    public static let caps = ["chat", "ack", "nack", "crc32", "private", "typing",
                         "control", "reactions", "reply", "status",
                         "groups", "media", "photo", "voice",
                         "avatar-photo"]
    /// Chunked media (frame type 14): each chunk is its own
    /// envelope under maxEnvelopeBytes. Raw bytes per chunk;
    /// base64 inflates by 4/3, so 16 KB raw -> ~22 KB envelope.
    public static let mediaChunkBytes = 16 * 1024
    public static let maxPhotoBytes = 300 * 1024
    public static let maxVoiceBytes = 600 * 1024
    public static let maxVoiceSeconds = 120
    /// Profile photo thumbnail cap (JPEG, travels in hello —
/// kept tiny because hello is sent before frame-size
/// negotiation is fully trusted).
    public static let maxAvatarPhotoBytes = 6 * 1024
    public static let maxGroupMembers = 32
    /// Hardware relays (ESP32 / Raspberry Pi, docs/PROTOCOL.md):
    /// advertised local name + hello app ids. Infrastructure, not a
    /// person: never listed in Nearby/conversations.
    public static let relayDeviceName = "PlaneChat Relay"
    public static let hardwareRelayApps = ["planechat-esp32-relay",
                                           "planechat-pi-relay"]
    public static func isHardwareRelay(app: String?, peerId: String?) -> Bool {
        if let app, hardwareRelayApps.contains(app) { return true }
        guard let peerId else { return false }
        return peerId.hasPrefix("esp32-relay-")
            || peerId.hasPrefix("pi-relay-")
    }
}
