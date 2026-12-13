import Foundation
import CryptoKit
import PlaneChatCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

@MainActor
final class AppModel: ObservableObject {
    @Published var peers: [Peer] = []
    @Published var messages: [ChatMessage] = []
    @Published var bluetoothStatus = "Starting Bluetooth…"
    @Published var displayName: String {
        didSet { UserDefaults.standard.set(displayName, forKey: "planechat.name") }
    }
    @Published var hasPrivateKey = false
    @Published var isUnlocked = false
    @Published var lockWait: TimeInterval = 0

    let deviceID: String   // peerId, e.g. "ios-8f3ka2"
    private let bluetooth = BluetoothService()
    private let store: EncryptedStore
    private var queue = OutboundQueue()
    private var reassembler = EnvelopeReassembler()
    private var gateRecord: GateRecord?
    private var rateLimiter = RateLimiter()
    private var sessionKey: String?      // in memory only, never persisted
    private var nextWireId: UInt32 = UInt32.random(in: 1...1_000_000)
    private var flushTimer: Timer?

    init() {
        if let saved = KeychainStore.load(account: "peer-id"),
           let id = String(data: saved, encoding: .utf8), Peer.isValidPeerID(id) {
            deviceID = id
        } else {
            #if os(iOS)
            let prefix = "ios"
            #else
            let prefix = "mac"
            #endif
            let suffix = String((0..<6).map { _ in "abcdefghjkmnpqrstuvwxyz23456789".randomElement()! })
            deviceID = "\(prefix)-\(suffix)"
            KeychainStore.save(Data(deviceID.utf8), account: "peer-id")
        }
        displayName = UserDefaults.standard.string(forKey: "planechat.name") ?? Self.defaultName

        let key: SymmetricKey
        if let saved = KeychainStore.load(account: "store-key") {
            key = EncryptedStore.key(from: saved)
        } else {
            key = EncryptedStore.newDeviceKey()
            KeychainStore.save(EncryptedStore.data(from: key), account: "store-key")
        }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PlaneChat", isDirectory: true)
        store = EncryptedStore(fileURL: dir.appendingPathComponent("store.sealed"), key: key)

        if let snapshot = try? store.load() {
            peers = snapshot.peers.map { var p = $0; p.isConnected = false; return p }
            messages = snapshot.messages
            queue = OutboundQueue(items: snapshot.queue, seenMessageIDs: snapshot.seenMessageIDs)
        }
        if let data = KeychainStore.load(account: "gate-record") {
            gateRecord = try? JSONDecoder().decode(GateRecord.self, from: data)
            hasPrivateKey = gateRecord != nil
        }
        if let data = KeychainStore.load(account: "rate-limiter") {
            rateLimiter = (try? JSONDecoder().decode(RateLimiter.self, from: data)) ?? RateLimiter()
        }
        lockWait = rateLimiter.waitRemaining()

        bluetooth.onStateChange = { [weak self] status in
            Task { @MainActor in self?.bluetoothStatus = status }
        }
        bluetooth.onPeerSeen = { [weak self] rssi in
            Task { @MainActor in self?.noteRSSI(rssi) }
        }
        bluetooth.onLinkChange = { [weak self] connected in
            Task { @MainActor in
                guard let self, connected else { return }
                self.sendHello(kind: "hello")
                self.flushQueue()
            }
        }
        bluetooth.onFrameData = { [weak self] data in
            Task { @MainActor in self?.handleFrameData(data) }
        }
        bluetooth.start(displayName: displayName)
        flushTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.flushQueue() }
        }
    }

    static var defaultName: String {
        #if os(iOS)
        return UIDevice.current.name
        #else
        return Host.current().localizedName ?? "Mac"
        #endif
    }
    static var platformName: String {
        #if os(iOS)
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #else
        return "Mac"
        #endif
    }
    var appName: String {
        #if os(iOS)
        return "planechat-ios"
        #else
        return "planechat-mac"
        #endif
    }
    var shareCode: String? {
        sessionKey.map { ShareCode.make(peerId: deviceID, key: $0) }
    }

    // MARK: Private key gate

    /// Set or rotate: new key + new salt + new challenge, re-hello so
    /// peers pick up the new public info. Old proofs stop working at once.
    func setPrivateKey(_ key: String) -> Bool {
        guard PrivateKey.isValid(key) else { return false }
        let record = GateRecord(key: key)
        gateRecord = record
        hasPrivateKey = true
        if let data = try? JSONEncoder().encode(record) {
            KeychainStore.save(data, account: "gate-record")
        }
        sessionKey = key
        isUnlocked = true
        rateLimiter.recordSuccess()
        persistRateLimiter()
        sendHello(kind: "hello")
        return true
    }

    func unlock(with key: String) -> Bool {
        lockWait = rateLimiter.waitRemaining()
        guard lockWait <= 0, let record = gateRecord else { return false }
        if record.matches(key: key) {
            sessionKey = key
            isUnlocked = true
            rateLimiter.recordSuccess()
            persistRateLimiter()
            return true
        }
        rateLimiter.recordFailure()
        lockWait = rateLimiter.waitRemaining()
        persistRateLimiter()
        return false
    }

    func lock() {
        sessionKey = nil
        isUnlocked = false
    }

    private func persistRateLimiter() {
        if let data = try? JSONEncoder().encode(rateLimiter) {
            KeychainStore.save(data, account: "rate-limiter")
        }
    }

    // MARK: Sending

    func messages(for peerID: String) -> [ChatMessage] {
        messages.filter { $0.peerID == peerID }.sorted { $0.date < $1.date }
    }

    func send(text: String, to peer: Peer) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= PlaneProtocol.maxChatChars else { return }
        let message = ChatMessage(peerID: peer.id, text: trimmed, outgoing: true, state: .queued)
        messages.append(message)
        var envelope = ChatEnvelope(
            id: message.id, text: trimmed,
            ts: Int64(Date().timeIntervalSince1970 * 1000),
            from: ChatFrom(peerId: deviceID, name: displayName),
            to: peer.id, hops: 1)
        if let info = peer.privateInfo, info.required, let key = sessionKey {
            envelope.auth = PrivateKey.proof(key: key, target: info, targetPeerId: peer.id,
                                             senderPeerId: deviceID, chatId: message.id)
        }
        if let data = try? JSONEncoder().encode(envelope) {
            queue.enqueue(QueuedFrame(id: message.id, peerID: peer.id,
                                      wireMessageId: freshWireId(), envelope: data))
        } else {
            updateState(message.id, .failed)
        }
        persist()
        flushQueue()
    }

    /// Record a photo/video AirDrop handoff as a local placeholder in
    /// the thread. Deliberately NOT queued or sent over Bluetooth and
    /// never marked delivered: the share sheet / Shortcut gives us no
    /// receipt, and the peer does not see this note.
    func recordMediaHandoff(fileName: String, via method: MediaHandoffMethod,
                            to peer: Peer) {
        messages.append(ChatMessage(
            peerID: peer.id,
            text: MediaHandoff.placeholderText(fileName: fileName, via: method),
            outgoing: true, state: .handedOff, handoff: method.rawValue))
        persist()
    }

    private func flushQueue() {
        for id in queue.prune() { updateState(id, .failed) }
        guard bluetooth.hasAnyLink else { persist(); return }
        for peer in peers {
            // Stop-and-wait: one envelope in flight per peer.
            guard let item = queue.due(for: peer.id).first else { continue }
            let maxFrame = min(peer.maxFrame, PlaneProtocol.maxSendFrame)
            if let frames = try? Wire.frames(type: .chat, messageId: item.wireMessageId,
                                             envelope: item.envelope, maxFrame: maxFrame),
               bluetooth.send(frames: frames) {
                queue.markAttempt(id: item.id)
                updateState(item.id, .sent)
            }
        }
        persist()
    }

    private func sendHello(kind: String) {
        guard bluetooth.hasAnyLink else { return }
        let hello = HelloEnvelope(
            kind: kind, peerId: deviceID, name: displayName, app: appName,
            maxFrame: bluetooth.receiveMaxFrame, caps: PlaneProtocol.caps,
            private: gateRecord?.publicInfo)
        guard let data = try? JSONEncoder().encode(hello) else { return }
        // Hello goes at 20-byte frames until sizes are negotiated; a
        // welcome can use the peer's advertised size, but 20 always works.
        if let frames = try? Wire.frames(type: kind == "hello" ? .hello : .welcome,
                                         messageId: freshWireId(), envelope: data,
                                         maxFrame: PlaneProtocol.defaultMaxFrame) {
            bluetooth.send(frames: frames)
        }
    }

    private func sendAck(wireMessageId: UInt32, status: AckStatus) {
        if let frame = try? Wire.encode(Frame(type: .ack, messageId: wireMessageId,
                                              payload: Data([status.rawValue]))) {
            bluetooth.send(frames: [frame])
        }
    }

    private func freshWireId() -> UInt32 {
        nextWireId &+= 1
        if nextWireId == 0 { nextWireId = 1 }
        return nextWireId
    }

    // MARK: Receiving

    private func handleFrameData(_ data: Data) {
        guard let frame = try? Wire.decode(data) else { return } // drop whole, no NACK
        switch frame.type {
        case .ack:
            guard let raw = frame.payload.first, let status = AckStatus(rawValue: raw) else { return }
            switch status {
            case .accepted, .storedAtRelay:
                if let id = queue.acknowledge(wireMessageId: frame.messageId) {
                    // Stored-at-relay is not delivered; UI label says so via .sent.
                    updateState(id, status == .accepted ? .delivered : .sent)
                }
            case .malformed:
                if let item = queue.item(wireMessageId: frame.messageId) {
                    _ = queue.acknowledge(wireMessageId: frame.messageId)
                    updateState(item.id, .failed)
                }
            case .privateRejected:
                if let item = queue.item(wireMessageId: frame.messageId) {
                    queue.requeue(id: item.id, now: Date().addingTimeInterval(60))
                }
            }
            persist()
        case .nack:
            // Resend whole envelope, same messageId (missing-seqs-only
            // resend is an optimisation; dedupe makes whole-resend safe).
            if let item = queue.item(wireMessageId: frame.messageId) {
                queue.requeue(id: item.id)
                flushQueue()
            }
        case .ping:
            if let pong = try? Wire.encode(Frame(type: .pong, messageId: frame.messageId)) {
                bluetooth.send(frames: [pong])
            }
        case .pong, .bye:
            break
        case .hello, .welcome, .chat, .auth, .authResult:
            guard let assembled = reassembler.ingest(frame) else {
                // Final chunk but gaps: NACK the missing seqs.
                if frame.seq == frame.total - 1 {
                    let missing = reassembler.missingSeqs(messageId: frame.messageId)
                    if !missing.isEmpty,
                       let nack = try? Wire.encode(Frame(
                           type: .nack, messageId: frame.messageId,
                           payload: Wire.nackPayload(missing: Array(missing.prefix(2))))) {
                        bluetooth.send(frames: [nack])
                    }
                }
                return
            }
            handleEnvelope(type: assembled.type, wireMessageId: assembled.messageId,
                           data: assembled.envelope)
        }
    }

    private func handleEnvelope(type: FrameType, wireMessageId: UInt32, data: Data) {
        switch type {
        case .hello, .welcome:
            guard let hello = try? JSONDecoder().decode(HelloEnvelope.self, from: data),
                  hello.peerId != deviceID, Peer.isValidPeerID(hello.peerId) else { return }
            upsertPeer(Peer(id: hello.peerId, name: String(hello.name.prefix(64)),
                            platform: hello.app, rssi: peers.first { $0.id == hello.peerId }?.rssi,
                            lastSeen: Date(), isConnected: true,
                            privateInfo: hello.`private`, maxFrame: max(20, hello.maxFrame)))
            for entry in hello.directory ?? [] where entry.peerId != deviceID {
                if peers.first(where: { $0.id == entry.peerId }) == nil {
                    upsertPeer(Peer(id: entry.peerId, name: entry.name, platform: "via relay",
                                    lastSeen: Date(), isConnected: false,
                                    privateInfo: entry.`private`))
                }
            }
            if type == .hello { sendHello(kind: "welcome") } // duplicate hellos re-answered
            flushQueue()
        case .chat:
            guard let chat = try? JSONDecoder().decode(ChatEnvelope.self, from: data),
                  let from = chat.from, from.peerId != deviceID else {
                sendAck(wireMessageId: wireMessageId, status: .malformed)
                return
            }
            // Relayed frame for someone else: drop without ACKing.
            if let to = chat.to, to != deviceID, to != "*" { return }
            if !queue.markSeen(chat.id) {
                sendAck(wireMessageId: wireMessageId, status: .accepted) // re-ACK duplicate
                persist()
                return
            }
            if let record = gateRecord {
                let wait = rateLimiter.waitRemaining()
                let ok = wait <= 0 && chat.auth.map {
                    record.verify(proof: $0, targetPeerId: deviceID,
                                  senderPeerId: from.peerId, chatId: chat.id)
                } ?? false
                guard ok else {
                    rateLimiter.recordFailure()
                    persistRateLimiter()
                    sendAck(wireMessageId: wireMessageId, status: .privateRejected)
                    persist()
                    return
                }
                rateLimiter.recordSuccess()
                persistRateLimiter()
            }
            if peers.first(where: { $0.id == from.peerId }) == nil {
                upsertPeer(Peer(id: from.peerId, name: from.name, platform: "nearby",
                                lastSeen: Date(), isConnected: true))
            }
            messages.append(ChatMessage(
                id: chat.id, peerID: from.peerId,
                text: String(chat.text.prefix(PlaneProtocol.maxChatChars)),
                outgoing: false,
                date: Date(timeIntervalSince1970: TimeInterval(chat.ts) / 1000),
                state: .received))
            sendAck(wireMessageId: wireMessageId, status: .accepted)
            persist()
        case .auth:
            guard let auth = try? JSONDecoder().decode(AuthEnvelope.self, from: data),
                  auth.`for` == deviceID, let record = gateRecord else { return }
            let wait = rateLimiter.waitRemaining()
            let ok = wait <= 0 && record.verify(proof: auth.proof, targetPeerId: deviceID,
                                                senderPeerId: auth.from)
            if ok { rateLimiter.recordSuccess() } else { rateLimiter.recordFailure() }
            persistRateLimiter()
            let result = AuthResultEnvelope(
                ok: ok, reason: ok ? nil : (wait > 0 ? "cooldown" : "bad-proof"),
                retryAfterMs: wait > 0 ? Int(wait * 1000) : nil)
            if let payload = try? JSONEncoder().encode(result),
               let frames = try? Wire.frames(type: .authResult, messageId: freshWireId(),
                                             envelope: payload,
                                             maxFrame: PlaneProtocol.defaultMaxFrame) {
                bluetooth.send(frames: frames)
            }
        case .authResult:
            break // per-message proofs are our path; result is informational
        default:
            break
        }
    }

    private func noteRSSI(_ rssi: Int) {
        for i in peers.indices where peers[i].isConnected { peers[i].rssi = rssi }
    }

    private func upsertPeer(_ peer: Peer) {
        if let i = peers.firstIndex(where: { $0.id == peer.id }) { peers[i] = peer }
        else { peers.append(peer) }
        persist()
    }

    private func updateState(_ id: String, _ state: MessageState) {
        if let i = messages.firstIndex(where: { $0.id == id }) { messages[i].state = state }
    }

    func wipeEverything() {
        lock()
        peers = []; messages = []; queue = OutboundQueue()
        gateRecord = nil; hasPrivateKey = false
        KeychainStore.delete(account: "gate-record")
        try? store.wipe()
        persist()
    }

    private func persist() {
        var snapshot = StoreSnapshot()
        snapshot.peers = peers
        snapshot.messages = messages
        snapshot.queue = queue.items
        snapshot.seenMessageIDs = Array(queue.seenMessageIDs)
        try? store.save(snapshot)
    }
}
