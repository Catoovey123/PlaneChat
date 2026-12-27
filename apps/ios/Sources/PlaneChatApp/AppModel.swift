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
    @Published var bluetoothStatus = "Bluetooth not started yet"
    /// Hardware relay (ESP32/Pi) status for Settings. The relay is
    /// infrastructure, not a peer: it never enters `peers`.
    @Published var relayStatus = "Not connected to a relay"
    private var relayPeerID: String?
    /// Chosen identity (name, avatar colour, private mode), persisted
    /// in the encrypted store. Before the first-open sheet is saved
    /// this is a placeholder and is NOT persisted (see persist()).
    @Published var profile: UserProfile
    /// True until two-step first-open onboarding finishes (profile,
    /// then Bluetooth permission/connect). Drives the Liquid Glass
    /// onboarding sheet; Bluetooth managers are not even created
    /// until step 2, so the system permission prompt appears in
    /// context and we never advertise a name the user did not choose.
    @Published var needsOnboarding: Bool
    /// Which onboarding step to show/resume at (see Onboarding.step).
    @Published var onboardingStep: OnboardingStep
    private var onboardingDone: Bool?
    @Published var hasPrivateKey = false
    /// Open profile: always true. Private profile: true once the key
    /// has been entered this launch (it is also the session key used
    /// to prove ourselves to private peers who share it).
    @Published var isUnlocked = false
    @Published var lockWait: TimeInterval = 0
    /// Private peers whose code we have entered and they accepted
    /// (auth-result ok) this session. In memory only.
    @Published var unlockedPeerIDs: Set<String> = []
    @Published var pendingAuthPeerID: String?
    /// Private peers who rejected our session key as their code, so
    /// the composer falls back to asking for their code explicitly.
    @Published var rejectedPeerIDs: Set<String> = []
    @Published var authFeedback: [String: String] = [:]
    /// Conversations with unread incoming messages (blue dot).
    @Published var unreadPeerIDs: Set<String> = []
    /// Locked chats (persisted peer IDs): opening one needs the
    /// device passcode, Face ID or Touch ID.
    @Published var lockedChatPeerIDs: Set<String> = []
    /// Locked chats unlocked this session. In memory only; cleared
    /// when the app goes to the background (see RootView), on
    /// lock() and on wipe, so they re-lock automatically.
    @Published var sessionUnlockedChatPeerIDs: Set<String> = []
    /// Blocked peers: messages/typing/auth dropped, no
    /// notification, hidden from Nearby/New Message, marked in
    /// the conversation list, listed in Settings > Blocked.
    @Published var blockedPeerIDs: Set<String> = []
    /// Muted: still arrives + unread dot, but no notification
    /// and excluded from the app-icon badge.
    @Published var mutedPeerIDs: Set<String> = []
    @Published var pinnedPeerIDs: Set<String> = []
    @Published var archivedPeerIDs: Set<String> = []
    /// Group chats (synthetic "grp-…" peer in `peers` carries
    /// the conversation; this carries membership).
    @Published var groups: [GroupChat] = []
    /// Media send/receive progress 0...1 by message id.
    @Published var mediaProgress: [String: Double] = [:]
    private var mediaReassembler = MediaReassembler()
    /// Peers currently showing the three-dot typing bubble.
    /// In memory only; each entry expires after 6s without a refresh.
    @Published var typingPeerIDs: Set<String> = []
    /// Conversation on screen right now, so its incoming messages
    /// do not mark themselves unread or notify.
    var openPeerID: String?
    /// Scene is active (set by RootView). A chat left open while
    /// the app is backgrounded must still notify. Coming back to
    /// the foreground also refreshes discovery straight away and
    /// restarts the periodic refresh; leaving the foreground
    /// stops the periodic refresh so it never runs (or drains
    /// battery re-scanning) in the background.
    var appIsActive = true {
        didSet {
            guard oldValue != appIsActive else { return }
            if appIsActive {
                refreshNearby()
                startPeriodicRefresh()
            } else {
                stopPeriodicRefresh()
            }
        }
    }
    /// True while a manual/pull-to-refresh is in flight, so the
    /// refresh button can show a spinner instead of its icon.
    @Published var isRefreshing = false
    /// When discovery was last refreshed (any trigger).
    @Published var lastRefreshedAt: Date?
    /// Set when a notification is tapped; MessagesRootView
    /// observes it, opens that chat and clears it.
    @Published var pendingOpenPeerID: String?
    var displayName: String { profile.name }

    let deviceID: String   // peerId, e.g. "ios-8f3ka2"
    private let bluetooth = BluetoothService()
    private let store: EncryptedStore
    private var queue = OutboundQueue()
    private var reassembler = EnvelopeReassembler()
    private var gateRecord: GateRecord?
    private var rateLimiter = RateLimiter()
    private var sessionKey: String?      // in memory only, never persisted
    /// Codes entered for private peers, in memory only, never persisted.
    private var peerKeys: [String: String] = [:]
    private var bluetoothStarted = false
    private var nextWireId: UInt32 = UInt32.random(in: 1...1_000_000)
    private var flushTimer: Timer?
    /// Re-runs discovery every 30s while the app is active, so
    /// Nearby/conversations stay current without the user doing
    /// anything. Stopped whenever the scene leaves .active.
    private var discoveryTimer: Timer?
    private var lastDiscoveryRefresh: Date?
    private var typingExpiry: [String: Task<Void, Never>] = [:]
    private var lastTypingSent: [String: Date] = [:]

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
        let legacyName = UserDefaults.standard.string(forKey: "planechat.name")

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

        var savedProfile: UserProfile?
        var savedOnboardingDone: Bool?
        if let snapshot = try? store.load() {
            peers = snapshot.peers.map { var p = $0; p.isConnected = false; return p }
            messages = snapshot.messages
            queue = OutboundQueue(items: snapshot.queue, seenMessageIDs: snapshot.seenMessageIDs)
            savedProfile = snapshot.profile
            savedOnboardingDone = snapshot.onboardingDone
            unreadPeerIDs = Set(snapshot.unreadPeerIDs ?? [])
            lockedChatPeerIDs = Set(snapshot.lockedPeerIDs ?? [])
            blockedPeerIDs = Set(snapshot.blockedPeerIDs ?? [])
            mutedPeerIDs = Set(snapshot.mutedPeerIDs ?? [])
            pinnedPeerIDs = Set(snapshot.pinnedPeerIDs ?? [])
            archivedPeerIDs = Set(snapshot.archivedPeerIDs ?? [])
            groups = snapshot.groups ?? []
        }
        onboardingDone = savedOnboardingDone
        if let data = KeychainStore.load(account: "gate-record") {
            gateRecord = try? JSONDecoder().decode(GateRecord.self, from: data)
            hasPrivateKey = gateRecord != nil
        }
        if let savedProfile {
            profile = savedProfile
        } else if legacyName != nil || gateRecord != nil {
            // Existing user from before profiles: keep their name and
            // private key, pick a stable avatar colour, no sheet.
            profile = UserProfile(name: legacyName ?? Self.defaultName,
                                  colorIndex: UserProfile.colorIndex(forSeed: deviceID),
                                  privateMode: gateRecord != nil)
        } else {
            profile = UserProfile(name: "",
                                  colorIndex: UserProfile.colorIndex(forSeed: deviceID),
                                  privateMode: false)
        }
        let step = Onboarding.step(
            profileChosen: savedProfile != nil,
            onboardingDone: savedOnboardingDone,
            hasLegacyIdentity: legacyName != nil || gateRecord != nil)
        onboardingStep = step
        needsOnboarding = step != .done
        // The Keychain gate record is the truth about private mode.
        if !needsOnboarding { profile.privateMode = gateRecord != nil }
        isUnlocked = gateRecord == nil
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
        bluetooth.onRelayAdvertised = { [weak self] in
            Task { @MainActor in
                guard let self, self.relayPeerID == nil else { return }
                self.relayStatus =
                    "PlaneChat Relay nearby — connecting automatically…"
            }
        }
        bluetooth.onRelayGone = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.relayPeerID = nil
                self.relayStatus = "Relay disconnected — searching…"
            }
        }
        for group in groups { syncGroupPeer(group) }
        if !needsOnboarding {
            bluetoothStatus = "Starting Bluetooth…"
            bluetooth.start(displayName: displayName)
            bluetoothStarted = true
            persist() // writes a migrated profile back into the store
        }
        flushTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.flushQueue() }
        }
        // appIsActive defaults to true at launch; RootView's
        // scenePhase updates stop/restart this from then on.
        startPeriodicRefresh()
        NotificationService.shared.onOpenChat = { [weak self] peerID in
            self?.pendingOpenPeerID = peerID
        }
        NotificationService.shared.setBadgeCount(badgeCount)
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

    // MARK: Profile

    /// Save from the first-open sheet or Settings > Edit profile.
    /// `newKey` is only consulted when private mode is on: a non-empty
    /// value sets/rotates the key, empty keeps the existing one (and
    /// is invalid if there is none yet). Turning private mode off
    /// deletes the gate: anyone nearby can then message you, and hello
    /// stops advertising private info. Returns false on bad input and
    /// changes nothing.
    @discardableResult
    func saveProfile(name: String, colorIndex: Int, privateMode: Bool,
                     newKey: String?, status: String? = nil) -> Bool {
        let cleanName = UserProfile.normalizedName(name)
        guard !cleanName.isEmpty else { return false }
        let key = newKey?.trimmingCharacters(in: .whitespaces) ?? ""
        if privateMode {
            if !key.isEmpty {
                // Own key (onboarding or rotate): NEW format only,
                // never a legacy 5-digit key.
                guard PrivateKey.isValid(key) else { return false }
            } else {
                guard gateRecord != nil else { return false }
            }
        }
        let wasOnboarding = needsOnboarding
        profile = UserProfile(name: cleanName, colorIndex: colorIndex,
                              privateMode: privateMode,
                              status: status ?? profile.status,
                              photoData: profile.photoData)
        if wasOnboarding {
            // Step 1 done; step 2 (Bluetooth permission/connect) is
            // still ahead, so the sheet stays up and Bluetooth stays
            // unstarted until the user taps connect there. Persisted
            // as onboardingDone=false so a kill resumes at step 2.
            onboardingDone = false
            onboardingStep = .bluetooth
        }
        // Legacy key kept in sync so a downgrade keeps the name.
        UserDefaults.standard.set(cleanName, forKey: "planechat.name")
        if privateMode {
            if !key.isEmpty { applyPrivateKey(key) }
            else { isUnlocked = sessionKey != nil }
        } else {
            removePrivateKey()
        }
        persist()
        if wasOnboarding {
            // Nothing to re-hello yet: no Bluetooth until step 2.
        } else if bluetoothStarted {
            // Broadcast the updated username: re-advertise under the
            // new name and re-hello (below) so nearby peers update
            // straight away. If Bluetooth was never started (onboarding
            // skipped), don't trigger the permission prompt from a
            // profile edit — Settings > Connect starts it, and the
            // saved name is in the first hello after that.
            bluetooth.updateDisplayName(displayName)
        }
        sendHello(kind: "hello") // name/colour/private info may differ
        return true
    }

    /// Set/clear the profile photo thumbnail (already
    /// compressed by the caller to <=6 KB JPEG) and re-hello
    /// so nearby peers pick it up.
    func setProfilePhoto(_ data: Data?) {
        profile.photoData = (data?.count ?? 0)
            <= PlaneProtocol.maxAvatarPhotoBytes ? data : nil
        persist()
        sendHello(kind: "hello")
    }

    /// Onboarding step 2 / Settings > Bluetooth & pairing: create the
    /// CoreBluetooth managers (first time = system permission prompt)
    /// and start scanning + advertising under the chosen name. There
    /// is no pairing code: nearby PlaneChat devices connect
    /// automatically; private mode's key is separate.
    func connectBluetooth() {
        if bluetoothStarted {
            bluetooth.updateDisplayName(displayName)
        } else {
            bluetoothStatus = "Starting Bluetooth…"
            bluetooth.start(displayName: displayName)
            bluetoothStarted = true
        }
        sendHello(kind: "hello")
    }

    /// Settings > Bluetooth relay > Connect to relay. Native apps
    /// scan/connect automatically (no picker), so this (re)starts
    /// Bluetooth and re-hellos; a powered ESP32/Pi advertising
    /// "PlaneChat Relay" is picked up like any PlaneChat peripheral
    /// and its directory people appear in Nearby.
    func connectRelay() {
        if relayPeerID == nil {
            relayStatus = "Searching for PlaneChat Relay…"
        }
        connectBluetooth()
    }

    /// Finish onboarding and land on the clean Nearby screen. Called
    /// after connecting, or via "Not now" — in which case Bluetooth
    /// stays off for this session and can be started later from
    /// Settings (or automatically next launch, like any returning
    /// user, which is when the permission prompt would then appear).
    func finishOnboarding() {
        onboardingDone = true
        onboardingStep = .done
        needsOnboarding = false
        persist()
    }

    // MARK: Private key gate

    /// Set or rotate: new key + new salt + new challenge, re-hello so
    /// peers pick up the new public info. Old proofs stop working at once.
    func setPrivateKey(_ key: String) -> Bool {
        // Own key: NEW format only, never a legacy 5-digit key.
        guard PrivateKey.isValid(key) else { return false }
        applyPrivateKey(key)
        profile.privateMode = true
        persist()
        sendHello(kind: "hello")
        return true
    }

    private func applyPrivateKey(_ key: String) {
        let key = PrivateKey.normalize(key)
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
        retryAuthForAllPeers()
    }

    private func removePrivateKey() {
        gateRecord = nil
        hasPrivateKey = false
        sessionKey = nil
        isUnlocked = true // open profile: nothing to unlock
        KeychainStore.delete(account: "gate-record")
    }

    func unlock(with key: String) -> Bool {
        lockWait = rateLimiter.waitRemaining()
        guard lockWait <= 0, let record = gateRecord else { return false }
        // Existing stored verifier: a legacy 5-digit key still
        // unlocks (matches() normalises, legacy unchanged).
        if record.matches(key: key) {
            sessionKey = PrivateKey.normalize(key)
            isUnlocked = true
            rateLimiter.recordSuccess()
            persistRateLimiter()
            retryAuthForAllPeers()
            return true
        }
        rateLimiter.recordFailure()
        lockWait = rateLimiter.waitRemaining()
        persistRateLimiter()
        return false
    }

    func lock() {
        sessionUnlockedChatPeerIDs = []
        sessionKey = nil
        isUnlocked = false
        peerKeys = [:]
        unlockedPeerIDs = []
        rejectedPeerIDs = []
        pendingAuthPeerID = nil
    }

    // MARK: Messaging a private peer

    /// Open peers: tap and message, no code. Private peers: only once
    /// their code has been accepted, or we hold a session key of our
    /// own (the shared group key model: same key, proof attached).
    func canMessage(_ peer: Peer) -> Bool {
        if peer.isGroup {
            return !blockedPeerIDs.contains(peer.id)
                && group(for: peer.id)?.memberIDs
                    .contains(deviceID) == true
        }
        return !blockedPeerIDs.contains(peer.id)
            && (!peer.isPrivate || unlockedPeerIDs.contains(peer.id)
            || (sessionKey != nil && !rejectedPeerIDs.contains(peer.id)))
    }

    /// Enter a private peer's key (6 letters/numbers, case
    /// doesn't matter, or their legacy 5-digit key). Sends AUTH;
    /// the composer unlocks only when their auth-result comes back ok, so a wrong
    /// code is told to you here instead of silently queueing messages
    /// they will reject. The code is kept in memory for this session
    /// (per-message proofs still need it) and never persisted.
    func submitPeerCode(_ code: String, for peer: Peer) {
        guard peer.isPrivate, let info = peer.privateInfo else { return }
        guard PrivateKey.isAccepted(code) else {
            authFeedback[peer.id] = "Enter their 6-character key (letters/numbers, case sensitive) — or their old 5-digit key."
            return
        }
        let code = PrivateKey.normalize(code)
        peerKeys[peer.id] = code
        rejectedPeerIDs.remove(peer.id)
        authFeedback[peer.id] = nil
        sendAuth(code: code, info: info, peerID: peer.id)
    }

    private func sendAuth(code: String, info: PrivateInfo, peerID: String) {
        let proof = PrivateKey.proof(key: code, target: info,
                                     targetPeerId: peerID, senderPeerId: deviceID)
        let envelope = AuthEnvelope(for: peerID, from: deviceID, proof: proof)
        var sent = false
        if bluetooth.hasAnyLink, let data = try? JSONEncoder().encode(envelope),
           let frames = try? Wire.frames(type: .auth, messageId: freshWireId(),
                                         envelope: data,
                                         maxFrame: PlaneProtocol.defaultMaxFrame) {
            sent = bluetooth.send(frames: frames)
        }
        guard sent else {
            pendingAuthPeerID = nil
            authFeedback[peerID] =
                "Not in range right now. Your code is kept for this session — try again when they're nearby."
            return
        }
        pendingAuthPeerID = peerID
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            guard let self, self.pendingAuthPeerID == peerID else { return }
            self.pendingAuthPeerID = nil
            self.authFeedback[peerID] =
                "No reply. Check you're in range and the code is right, then try again."
        }
    }

    /// A private peer (re)appeared: re-run AUTH with a code we hold
    /// for them, or try our own session key (shared group key) so a
    /// private group still gets tap-and-message. A rejection is
    /// remembered, so we never spam their rate limiter retrying a
    /// code they already refused; the chat then asks for their code.
    private func retryAuthIfNeeded(for peer: Peer) {
        guard peer.isPrivate, let info = peer.privateInfo,
              !unlockedPeerIDs.contains(peer.id),
              pendingAuthPeerID == nil else { return }
        if let code = peerKeys[peer.id] {
            sendAuth(code: code, info: info, peerID: peer.id)
        } else if let key = sessionKey, !rejectedPeerIDs.contains(peer.id) {
            peerKeys[peer.id] = key
            sendAuth(code: key, info: info, peerID: peer.id)
        }
    }

    private func retryAuthForAllPeers() {
        for peer in peers { retryAuthIfNeeded(for: peer) }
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

    func send(text: String, to peer: Peer,
              replyTo: ChatMessage? = nil, forwarded: Bool = false) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Private peer with no accepted code / session key: refuse
        // here too, not just in the UI, so nothing queues up to be
        // rejected by their gate.
        guard canMessage(peer), !trimmed.isEmpty,
              trimmed.count <= PlaneProtocol.maxChatChars else { return }
        let message = ChatMessage(
            peerID: peer.id, text: trimmed, outgoing: true, state: .queued,
            replyToID: replyTo?.id,
            replyPreview: replyTo.map {
                String($0.displayText.prefix(120)) },
            forwarded: forwarded ? true : nil)
        archivedPeerIDs.remove(peer.id)
        messages.append(message)
        if peer.isGroup {
            enqueueGroup(message: message, groupPeer: peer)
        } else {
            enqueue(message: message, peer: peer)
        }
        lastTypingSent[peer.id] = nil
        sendTyping(to: peer, isTyping: false)
        persist()
        flushQueue()
    }

    /// Build + queue the wire envelope for an outgoing message.
    /// Shared by send() and retry() so a retried "Not Delivered"
    /// message keeps its end-to-end id (receiver dedupes on it).
    private func enqueue(message: ChatMessage, peer: Peer) {
        var envelope = ChatEnvelope(
            id: message.id, text: message.text,
            ts: Int64(message.date.timeIntervalSince1970 * 1000),
            from: ChatFrom(peerId: deviceID, name: displayName,
                           avatarColor: profile.colorIndex),
            to: peer.id, hops: 1, replyToID: message.replyToID,
            replyPreview: message.replyPreview,
            forwarded: message.forwarded)
        // Their code if we entered one, else our own session key
        // (shared group key). Per-message proof either way.
        if let info = peer.privateInfo, info.required,
           let key = peerKeys[peer.id] ?? sessionKey {
            envelope.auth = PrivateKey.proof(key: key, target: info, targetPeerId: peer.id,
                                             senderPeerId: deviceID, chatId: message.id)
        }
        if let data = try? JSONEncoder().encode(envelope) {
            queue.enqueue(QueuedFrame(id: message.id, peerID: peer.id,
                                      wireMessageId: freshWireId(), envelope: data))
        } else {
            updateState(message.id, .failed)
        }
    }

    /// Tap "Not Delivered" to try again with the same message id.
    func retry(message: ChatMessage, peer: Peer) {
        guard message.outgoing, message.state == .failed,
              canMessage(peer) else { return }
        updateState(message.id, .queued)
        if peer.isGroup {
            enqueueGroup(message: message, groupPeer: peer)
        } else {
            enqueue(message: message, peer: peer)
        }
        persist()
        flushQueue()
    }

    // MARK: Unread / conversation list

    /// Badge excludes muted/blocked conversations.
    var badgeCount: Int {
        unreadPeerIDs.subtracting(mutedPeerIDs)
            .subtracting(blockedPeerIDs).count
    }

    func markRead(peerID: String) {
        NotificationService.shared.clearDelivered(peerID: peerID)
        let wasUnread = unreadPeerIDs.remove(peerID) != nil
        NotificationService.shared.setBadgeCount(badgeCount)
        if wasUnread && !GroupChat.isGroupID(peerID) {
            sendReadReceipt(peerID: peerID)
        }
        persist()
    }

    private func sendReadReceipt(peerID: String) {
        guard let peer = peers.first(where: { $0.id == peerID }),
              let last = messages(for: peerID).last(where: { !$0.outgoing })
        else { return }
        sendControl(action: "read", targetID: last.id, text: nil, to: peer)
    }

    func toggleUnread(peerID: String) {
        if unreadPeerIDs.contains(peerID) { unreadPeerIDs.remove(peerID) }
        else { unreadPeerIDs.insert(peerID) }
        NotificationService.shared.setBadgeCount(badgeCount)
        persist()
    }

    // MARK: Locked chats

    /// Persisted lock on this conversation (regardless of session).
    func isChatLockEnabled(_ peerID: String) -> Bool {
        lockedChatPeerIDs.contains(peerID)
    }

    /// Locked right now: needs authentication to open / preview.
    func isChatLocked(_ peerID: String) -> Bool {
        lockedChatPeerIDs.contains(peerID)
            && !sessionUnlockedChatPeerIDs.contains(peerID)
    }

    /// Turn the lock on. The chat you are looking at stays open
    /// for this session; it locks when the app backgrounds.
    func lockChat(peerID: String) {
        lockedChatPeerIDs.insert(peerID)
        sessionUnlockedChatPeerIDs.insert(peerID)
        persist()
    }

    /// Turn the lock off entirely. Callers must authenticate
    /// first when the chat is not already session-unlocked.
    func removeChatLock(peerID: String) {
        lockedChatPeerIDs.remove(peerID)
        sessionUnlockedChatPeerIDs.remove(peerID)
        persist()
    }

    /// Authentication succeeded: open for this session only.
    func markChatUnlocked(peerID: String) {
        sessionUnlockedChatPeerIDs.insert(peerID)
    }

    /// App went to the background: every locked chat re-locks.
    /// (Not on .inactive — the Face ID prompt itself makes the
    /// scene inactive, which would re-lock mid-unlock.)
    func relockChats() {
        sessionUnlockedChatPeerIDs = []
    }

    // MARK: Block / mute / pin / archive

    func isBlocked(_ peerID: String) -> Bool {
        blockedPeerIDs.contains(peerID)
    }
    func block(peerID: String) {
        blockedPeerIDs.insert(peerID)
        unreadPeerIDs.remove(peerID)
        typingPeerIDs.remove(peerID)
        queue.remove(peerID: peerID)
        NotificationService.shared.clearDelivered(peerID: peerID)
        NotificationService.shared.setBadgeCount(badgeCount)
        persist()
    }
    func unblock(peerID: String) {
        blockedPeerIDs.remove(peerID)
        persist()
    }
    func toggleMuted(peerID: String) {
        if mutedPeerIDs.contains(peerID) { mutedPeerIDs.remove(peerID) }
        else { mutedPeerIDs.insert(peerID) }
        NotificationService.shared.setBadgeCount(badgeCount)
        persist()
    }
    func togglePinned(peerID: String) {
        if pinnedPeerIDs.contains(peerID) { pinnedPeerIDs.remove(peerID) }
        else { pinnedPeerIDs.insert(peerID) }
        persist()
    }
    func toggleArchived(peerID: String) {
        if archivedPeerIDs.contains(peerID) {
            archivedPeerIDs.remove(peerID)
        } else {
            archivedPeerIDs.insert(peerID)
            pinnedPeerIDs.remove(peerID)
        }
        persist()
    }

    /// Clear history but keep the conversation/peer + settings.
    func clearChat(peerID: String) {
        messages.removeAll { $0.peerID == peerID }
        queue.remove(peerID: peerID)
        unreadPeerIDs.remove(peerID)
        NotificationService.shared.setBadgeCount(badgeCount)
        NotificationService.shared.clearDelivered(peerID: peerID)
        persist()
    }

    /// Plain-text transcript for ShareLink export.
    func exportChat(peer: Peer) -> String {
        var lines = ["PlaneChat with \(peer.name)", ""]
        for m in messages(for: peer.id) {
            let who = m.outgoing ? profile.name
                : (m.senderName ?? peer.name)
            let when = m.date.formatted(date: .abbreviated,
                                        time: .shortened)
            var line = "[\(when)] \(who): \(m.displayText)"
            if m.edited == true { line += " (edited)" }
            if let r = m.reactions, !r.isEmpty {
                line += "  " + r.values.sorted().joined()
            }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    /// Full-text search across all conversations (locked chats
    /// excluded unless unlocked this session).
    func searchMessages(query: String) -> [ChatMessage] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return messages.filter {
            !blockedPeerIDs.contains($0.peerID)
                && !isChatLocked($0.peerID)
                && $0.displayText.localizedCaseInsensitiveContains(q)
        }.sorted { $0.date > $1.date }
    }

    func starredMessages() -> [ChatMessage] {
        messages.filter { $0.starred == true }
            .sorted { $0.date > $1.date }
    }

    // MARK: Message actions (reaction/edit/delete/star/forward)

    func toggleStar(messageID: String) {
        guard let i = messages.firstIndex(where: { $0.id == messageID })
        else { return }
        messages[i].starred = messages[i].starred == true ? nil : true
        persist()
    }

    func deleteMessageLocally(messageID: String) {
        messages.removeAll { $0.id == messageID }
        persist()
    }

    /// Tapback: same emoji again removes it. Applied locally and
    /// sent as control; old peers just never see it.
    func react(to message: ChatMessage, peer: Peer, emoji: String) {
        guard !blockedPeerIDs.contains(peer.id),
              let i = messages.firstIndex(where: { $0.id == message.id })
        else { return }
        var reactions = messages[i].reactions ?? [:]
        let removing = reactions["me"] == emoji
        if removing { reactions["me"] = nil } else { reactions["me"] = emoji }
        messages[i].reactions = reactions.isEmpty ? nil : reactions
        persist()
        sendControlFanout(action: "reaction", targetID: message.id,
                          text: removing ? "" : emoji, peer: peer)
    }

    func edit(message: ChatMessage, peer: Peer, newText: String) {
        let trimmed = newText.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard message.outgoing, !trimmed.isEmpty,
              trimmed.count <= PlaneProtocol.maxChatChars,
              let i = messages.firstIndex(where: { $0.id == message.id })
        else { return }
        messages[i].text = trimmed
        messages[i].edited = true
        persist()
        sendControlFanout(action: "edit", targetID: message.id,
                          text: trimmed, peer: peer)
    }

    /// Delete for everyone: local tombstone + control. Old peers
    /// keep their copy (they drop the control frame).
    func deleteForEveryone(message: ChatMessage, peer: Peer) {
        guard message.outgoing,
              let i = messages.firstIndex(where: { $0.id == message.id })
        else { return }
        messages[i].deleted = true
        messages[i].text = ""
        messages[i].reactions = nil
        persist()
        sendControlFanout(action: "delete", targetID: message.id,
                          text: nil, peer: peer)
    }

    func forward(message: ChatMessage, to peer: Peer) {
        send(text: message.displayText, to: peer, forwarded: true)
    }

    /// Share my contact card as a normal message.
    func shareContact(to peer: Peer) {
        var card = "Contact: \(profile.name)"
        if let status = profile.status { card += " — \(status)" }
        card += "\nPlaneChat ID: \(deviceID)"
        send(text: card, to: peer)
    }

    /// Control for a 1:1 peer, or fanned out to every group
    /// member (reactions/reply-thread edit/delete in groups).
    private func sendControlFanout(action: String, targetID: String,
                                   text: String?, peer: Peer) {
        if peer.isGroup, let group = group(for: peer.id) {
            for member in groupMembers(group) {
                sendControl(action: action, targetID: targetID,
                            text: text, to: member,
                            groupID: group.id)
            }
        } else {
            sendControl(action: action, targetID: targetID,
                        text: text, to: peer)
        }
    }

    private func sendControl(action: String, targetID: String,
                             text: String?, to peer: Peer,
                             groupID: String? = nil) {
        guard bluetooth.hasAnyLink,
              !blockedPeerIDs.contains(peer.id) else { return }
        var envelope = ControlEnvelope(
            action: action, targetID: targetID, text: text,
            ts: Int64(Date().timeIntervalSince1970 * 1000),
            from: ChatFrom(peerId: deviceID, name: displayName,
                           avatarColor: profile.colorIndex),
            to: peer.id, groupID: groupID)
        if let info = peer.privateInfo, info.required,
           let key = peerKeys[peer.id] ?? sessionKey {
            envelope.auth = PrivateKey.proof(
                key: key, target: info, targetPeerId: peer.id,
                senderPeerId: deviceID, chatId: envelope.id)
        }
        if let data = try? JSONEncoder().encode(envelope),
           let frames = try? Wire.frames(
               type: .control, messageId: freshWireId(),
               envelope: data,
               maxFrame: PlaneProtocol.defaultMaxFrame) {
            bluetooth.send(frames: frames)
        }
    }

    /// Swipe-to-delete a conversation: its messages and any queued
    /// frames go; the peer themselves stays discoverable in Nearby.
    func deleteConversation(peerID: String) {
        if GroupChat.isGroupID(peerID) {
            // Deleting a group conversation leaves the group.
            if let group = group(for: peerID) {
                sendGroupEnvelope(action: "leave", group: group,
                                  text: nil, messageID: nil)
            }
            groups.removeAll { $0.id == peerID }
            peers.removeAll { $0.id == peerID }
        }
        messages.removeAll { $0.peerID == peerID }
        queue.remove(peerID: peerID)
        unreadPeerIDs.remove(peerID)
        NotificationService.shared.setBadgeCount(badgeCount)
        NotificationService.shared.clearDelivered(peerID: peerID)
        lockedChatPeerIDs.remove(peerID)
        sessionUnlockedChatPeerIDs.remove(peerID)
        mutedPeerIDs.remove(peerID)
        pinnedPeerIDs.remove(peerID)
        archivedPeerIDs.remove(peerID)
        typingPeerIDs.remove(peerID)
        persist()
    }

    /// Last message per peer, for list previews/sorting.
    func lastMessage(for peerID: String) -> ChatMessage? {
        messages(for: peerID).last
    }

    // MARK: Typing indicator

    /// Fire-and-forget typing signal, throttled to one "on" per 3s
    /// per peer (the receiver expires it after 6s). Never queued:
    /// a stale typing bubble is worse than none. Private peers get
    /// the same proof treatment as chat, windowed so it goes stale.
    func sendTyping(to peer: Peer, isTyping: Bool) {
        if peer.isGroup, let group = group(for: peer.id) {
            for member in groupMembers(group) {
                sendTyping(to: member, isTyping: isTyping,
                           groupID: group.id)
            }
            return
        }
        sendTyping(to: peer, isTyping: isTyping, groupID: nil)
    }

    private func sendTyping(to peer: Peer, isTyping: Bool,
                            groupID: String?) {
        guard canMessage(peer), bluetooth.hasAnyLink else { return }
        if isTyping {
            let throttleKey = (groupID ?? "") + peer.id
            if let last = lastTypingSent[throttleKey],
               Date().timeIntervalSince(last) < 3 { return }
            lastTypingSent[throttleKey] = Date()
        } else {
            lastTypingSent[(groupID ?? "") + peer.id] = nil
        }
        let ts = Int64(Date().timeIntervalSince1970 * 1000)
        var envelope = TypingEnvelope(
            ts: ts,
            from: ChatFrom(peerId: deviceID, name: displayName,
                           avatarColor: profile.colorIndex),
            to: peer.id, typing: isTyping, groupID: groupID)
        if let info = peer.privateInfo, info.required,
           let key = peerKeys[peer.id] ?? sessionKey {
            envelope.auth = PrivateKey.proof(
                key: key, target: info, targetPeerId: peer.id,
                senderPeerId: deviceID,
                chatId: TypingEnvelope.proofChatID(ts: ts))
        }
        if let data = try? JSONEncoder().encode(envelope),
           let frames = try? Wire.frames(type: .typing,
                                         messageId: freshWireId(),
                                         envelope: data,
                                         maxFrame: PlaneProtocol.defaultMaxFrame) {
            bluetooth.send(frames: frames)
        }
    }

    private func noteTyping(peerID: String, isTyping: Bool) {
        typingExpiry[peerID]?.cancel()
        typingExpiry[peerID] = nil
        guard isTyping else {
            typingPeerIDs.remove(peerID)
            return
        }
        typingPeerIDs.insert(peerID)
        typingExpiry[peerID] = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            self?.typingPeerIDs.remove(peerID)
            self?.typingExpiry[peerID] = nil
        }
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
        for id in queue.prune() {
            updateState(Self.messageID(fromQueueID: id), .failed)
        }
        mediaReassembler.prune()
        guard bluetooth.hasAnyLink else { persist(); return }
        for peer in peers {
            // Stop-and-wait: one envelope in flight per peer.
            guard let item = queue.due(for: peer.id).first else { continue }
            let maxFrame = min(peer.maxFrame, PlaneProtocol.maxSendFrame)
            let type = item.frameTypeRaw
                .flatMap(FrameType.init(rawValue:)) ?? .chat
            if let frames = try? Wire.frames(type: type, messageId: item.wireMessageId,
                                             envelope: item.envelope, maxFrame: maxFrame),
               bluetooth.send(frames: frames) {
                queue.markAttempt(id: item.id)
                updateState(Self.messageID(fromQueueID: item.id), .sent)
            }
        }
        persist()
    }

    /// Restart discovery, re-hello connected peers and flush the
    /// outbound queue. Called when the Nearby/menu opens, every
    /// 30s while active, and on returning to the foreground.
    /// Automatic triggers are debounced so e.g. a Face ID prompt
    /// (inactive -> active) right after a periodic refresh does
    /// not restart the scan again; manual refresh passes
    /// `force: true` and always runs.
    func refreshNearby(force: Bool = false) {
        guard bluetoothStarted, !needsOnboarding else { return }
        if !force, let last = lastDiscoveryRefresh,
           Date().timeIntervalSince(last) < 5 { return }
        lastDiscoveryRefresh = Date()
        lastRefreshedAt = lastDiscoveryRefresh
        bluetooth.refreshDiscovery()
        sendHello(kind: "hello")
        flushQueue()
        objectWillChange.send()
    }

    /// Manual refresh (toolbar button / pull-to-refresh): always
    /// runs, and stays "refreshing" briefly so the spinner is
    /// visible and newly-discovered peers have a moment to land
    /// before it clears. Overlapping calls are ignored.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        refreshNearby(force: true)
        try? await Task.sleep(nanoseconds: 800_000_000)
        isRefreshing = false
    }

    /// Periodic discovery refresh every 30s while the scene is
    /// active. Idempotent; stopped on leaving the foreground.
    private func startPeriodicRefresh() {
        guard discoveryTimer == nil else { return }
        let timer = Timer.scheduledTimer(withTimeInterval: 30,
                                         repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.appIsActive else { return }
                self.refreshNearby()
            }
        }
        // Discovery does not need second-precision; let iOS
        // coalesce the wakeup with others to save battery.
        timer.tolerance = 5
        discoveryTimer = timer
    }

    private func stopPeriodicRefresh() {
        discoveryTimer?.invalidate()
        discoveryTimer = nil
    }

    private func sendHello(kind: String) {
        guard bluetooth.hasAnyLink else { return }
        let hello = HelloEnvelope(
            kind: kind, peerId: deviceID, name: displayName, app: appName,
            maxFrame: bluetooth.receiveMaxFrame, caps: PlaneProtocol.caps,
            private: gateRecord?.publicInfo, avatarColor: profile.colorIndex,
            status: profile.status,
            avatarPhoto: profile.photoData?.base64EncodedString())
        guard let data = try? JSONEncoder().encode(hello) else { return }
        // Hello at the negotiated link size (avatar photo
        // thumbnail rides along; 20-byte frames would make it
        // thousands of frames). Capped at 512, and every
        // receiver accepts frames up to maxReceiveFrame.
        let helloMaxFrame = max(PlaneProtocol.defaultMaxFrame,
            min(bluetooth.receiveMaxFrame,
                PlaneProtocol.maxSendFrame))
        if let frames = try? Wire.frames(type: kind == "hello" ? .hello : .welcome,
                                         messageId: freshWireId(), envelope: data,
                                         maxFrame: helloMaxFrame) {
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
                    // Group copies queue as "<id>|<member>".
                    updateState(Self.messageID(fromQueueID: id),
                                status == .accepted ? .delivered : .sent)
                }
            case .malformed:
                if let item = queue.item(wireMessageId: frame.messageId) {
                    _ = queue.acknowledge(wireMessageId: frame.messageId)
                    updateState(Self.messageID(fromQueueID: item.id),
                                .failed)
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
        case .hello, .welcome, .chat, .auth, .authResult, .typing, .control,
             .group, .media:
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
            if PlaneProtocol.isHardwareRelay(app: hello.app,
                                             peerId: hello.peerId) {
                // Infrastructure, not a person: status + directory
                // only, never a peer/conversation.
                relayPeerID = hello.peerId
                let people = (hello.directory ?? []).filter {
                    $0.peerId != deviceID
                        && !PlaneProtocol.isHardwareRelay(
                            app: nil, peerId: $0.peerId)
                }
                relayStatus = "Connected to PlaneChat Relay · "
                    + (people.count == 1
                        ? "1 person via relay"
                        : "\(people.count) people via relay")
                for entry in people
                where peers.first(where: { $0.id == entry.peerId }) == nil {
                    upsertPeer(Peer(id: entry.peerId, name: entry.name,
                                    platform: "via relay",
                                    lastSeen: Date(), isConnected: false,
                                    privateInfo: entry.`private`,
                                    avatarColorIndex: entry.avatarColor,
                                    status: entry.status,
                                    avatarPhotoData: Self.avatarPhoto(
                                        fromBase64: entry.avatarPhoto)))
                }
                if type == .hello { sendHello(kind: "welcome") }
                flushQueue()
                return
            }
            let existing = peers.first { $0.id == hello.peerId }
            let peer = Peer(id: hello.peerId, name: String(hello.name.prefix(64)),
                            platform: hello.app, rssi: existing?.rssi,
                            lastSeen: Date(), isConnected: true,
                            privateInfo: hello.`private`, maxFrame: max(20, hello.maxFrame),
                            avatarColorIndex: hello.avatarColor ?? existing?.avatarColorIndex,
                            status: hello.status ?? existing?.status,
                            avatarPhotoData: Self.avatarPhoto(
                                fromBase64: hello.avatarPhoto)
                                ?? existing?.avatarPhotoData)
            upsertPeer(peer)
            for entry in hello.directory ?? []
            where entry.peerId != deviceID
                && !PlaneProtocol.isHardwareRelay(app: nil,
                                                  peerId: entry.peerId) {
                if peers.first(where: { $0.id == entry.peerId }) == nil {
                    upsertPeer(Peer(id: entry.peerId, name: entry.name, platform: "via relay",
                                    lastSeen: Date(), isConnected: false,
                                    privateInfo: entry.`private`,
                                    avatarColorIndex: entry.avatarColor,
                                    status: entry.status,
                                    avatarPhotoData: Self.avatarPhoto(
                                        fromBase64: entry.avatarPhoto)))
                }
            }
            if !blockedPeerIDs.contains(peer.id) {
                retryAuthIfNeeded(for: peer)
            }
            if type == .hello { sendHello(kind: "welcome") } // duplicate hellos re-answered
            flushQueue()
        case .chat:
            guard let chat = try? JSONDecoder().decode(ChatEnvelope.self, from: data),
                  let from = chat.from, from.peerId != deviceID else {
                sendAck(wireMessageId: wireMessageId, status: .malformed)
                return
            }
            // Nobody messages the relay itself; drop without a chat.
            if PlaneProtocol.isHardwareRelay(app: nil,
                                             peerId: from.peerId) { return }
            // Relayed frame for someone else: drop without ACKing.
            if let to = chat.to, to != deviceID, to != "*" { return }
            // Blocked: ACK so retries stop, store/notify nothing.
            if blockedPeerIDs.contains(from.peerId) {
                sendAck(wireMessageId: wireMessageId, status: .accepted)
                return
            }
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
            if let i = peers.firstIndex(where: { $0.id == from.peerId }) {
                // Keep their avatar/name fresh even without a hello.
                if let color = from.avatarColor { peers[i].avatarColorIndex = color }
                peers[i].name = String(from.name.prefix(64))
                peers[i].lastSeen = Date()
            } else {
                upsertPeer(Peer(id: from.peerId, name: from.name, platform: "nearby",
                                lastSeen: Date(), isConnected: true,
                                avatarColorIndex: from.avatarColor))
            }
            noteTyping(peerID: from.peerId, isTyping: false)
            let viewingThisChat = appIsActive
                && openPeerID == from.peerId
                && !isChatLocked(from.peerId)
            if !viewingThisChat {
                unreadPeerIDs.insert(from.peerId)
            }
            let text = String(
                chat.text.prefix(PlaneProtocol.maxChatChars))
            archivedPeerIDs.remove(from.peerId)
            messages.append(ChatMessage(
                id: chat.id, peerID: from.peerId,
                text: text,
                outgoing: false,
                date: Date(timeIntervalSince1970: TimeInterval(chat.ts) / 1000),
                state: .received,
                replyToID: chat.replyToID,
                replyPreview: chat.replyPreview.map {
                    String($0.prefix(120)) },
                forwarded: chat.forwarded))
            NotificationService.shared.setBadgeCount(
                unreadPeerIDs.count)
            if !viewingThisChat && !mutedPeerIDs.contains(from.peerId) {
                // Local notification (no push server): app
                // backgrounded, or a different chat on screen.
                NotificationService.shared.notifyMessage(
                    peerID: from.peerId,
                    senderName: String(from.name.prefix(64)),
                    preview: text,
                    isLocked: isChatLocked(from.peerId),
                    badgeCount: badgeCount)
            }
            sendAck(wireMessageId: wireMessageId, status: .accepted)
            persist()
        case .auth:
            guard let auth = try? JSONDecoder().decode(AuthEnvelope.self, from: data),
                  auth.`for` == deviceID, let record = gateRecord,
                  !blockedPeerIDs.contains(auth.from) else { return }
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
            // auth-result carries no peer id, so it is matched to the
            // one AUTH we have outstanding. With several private peers
            // in range at once a stray result could be misattributed;
            // per-message proofs are still verified by the receiver,
            // so the worst case is a composer that unlocks early and
            // messages their gate then rejects.
            guard let peerID = pendingAuthPeerID,
                  let result = try? JSONDecoder().decode(AuthResultEnvelope.self, from: data)
            else { return }
            pendingAuthPeerID = nil
            if result.ok {
                unlockedPeerIDs.insert(peerID)
                rejectedPeerIDs.remove(peerID)
                authFeedback[peerID] = nil
            } else {
                peerKeys[peerID] = nil
                unlockedPeerIDs.remove(peerID)
                rejectedPeerIDs.insert(peerID)
                authFeedback[peerID] = result.reason == "cooldown"
                    ? "Too many wrong tries on their device. Wait a minute and try again."
                    : "That key didn't work for them. Ask for their 6-character key (or old 5-digit key) and enter it here."
            }
        case .typing:
            guard let typing = try? JSONDecoder().decode(
                    TypingEnvelope.self, from: data),
                  let from = typing.from, from.peerId != deviceID,
                  Peer.isValidPeerID(from.peerId),
                  typing.to == deviceID,
                  !blockedPeerIDs.contains(from.peerId) else { return }
            // Stale or future-dated signals are dropped, not shown.
            let ageMs = Int64(Date().timeIntervalSince1970 * 1000) - typing.ts
            guard ageMs > -30_000 && ageMs < 60_000 else { return }
            if let record = gateRecord {
                // Private profile: only a valid, fresh proof may put
                // a typing bubble on screen. No rate-limit penalty —
                // typing is unauthenticated noise until proved, and
                // punishing it would lock out real messages.
                let windows = [typing.ts, typing.ts - 30_000]
                let ok = typing.auth.map { proof in
                    windows.contains {
                        record.verify(
                            proof: proof, targetPeerId: deviceID,
                            senderPeerId: from.peerId,
                            chatId: TypingEnvelope.proofChatID(ts: $0))
                    }
                } ?? false
                guard ok else { return }
            }
            // Group typing shows in the group thread; only if
            // we are actually in that group with them.
            if let groupID = typing.groupID {
                guard group(for: groupID)?.memberIDs
                    .contains(from.peerId) == true else { return }
                noteTyping(peerID: groupID, isTyping: typing.typing)
            } else {
                noteTyping(peerID: from.peerId, isTyping: typing.typing)
            }
        case .control:
            guard let control = try? JSONDecoder().decode(
                    ControlEnvelope.self, from: data),
                  let from = control.from, from.peerId != deviceID,
                  Peer.isValidPeerID(from.peerId),
                  control.to == deviceID,
                  !blockedPeerIDs.contains(from.peerId) else { return }
            if let record = gateRecord {
                let ok = control.auth.map {
                    record.verify(proof: $0, targetPeerId: deviceID,
                                  senderPeerId: from.peerId,
                                  chatId: control.id)
                } ?? false
                guard ok else { return }
            }
            // Group control targets a message in the group
            // thread; 1:1 targets the sender's thread.
            let threadID = control.groupID ?? from.peerId
            if let groupID = control.groupID {
                guard group(for: groupID)?.memberIDs
                    .contains(from.peerId) == true else { return }
            }
            switch control.action {
            case "reaction":
                guard let i = messages.firstIndex(where: {
                    $0.id == control.targetID
                        && $0.peerID == threadID }) else { return }
                var reactions = messages[i].reactions ?? [:]
                let emoji = String((control.text ?? "").prefix(8))
                if emoji.isEmpty { reactions[from.peerId] = nil }
                else { reactions[from.peerId] = emoji }
                messages[i].reactions = reactions.isEmpty
                    ? nil : reactions
            case "edit":
                // Only the original sender may edit their message.
                guard let i = messages.firstIndex(where: {
                    $0.id == control.targetID
                        && $0.peerID == threadID && !$0.outgoing
                        && (control.groupID == nil
                            || $0.senderID == from.peerId) }),
                      let text = control.text, !text.isEmpty
                else { return }
                messages[i].text = String(
                    text.prefix(PlaneProtocol.maxChatChars))
                messages[i].edited = true
            case "delete":
                guard let i = messages.firstIndex(where: {
                    $0.id == control.targetID
                        && $0.peerID == threadID && !$0.outgoing
                        && (control.groupID == nil
                            || $0.senderID == from.peerId) })
                else { return }
                messages[i].deleted = true
                messages[i].text = ""
                messages[i].reactions = nil
            case "read":
                // Everything of ours up to that message is read.
                guard let target = messages.first(where: {
                    $0.id == control.targetID }) else { return }
                for i in messages.indices
                where messages[i].peerID == from.peerId
                    && messages[i].outgoing
                    && messages[i].date <= target.date
                    && messages[i].state == .delivered {
                    messages[i].state = .read
                }
            default:
                return
            }
            persist()
        case .group:
            handleGroupEnvelope(data, wireMessageId: wireMessageId)
        case .media:
            handleMediaEnvelope(data, wireMessageId: wireMessageId)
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
        unreadPeerIDs = []; typingPeerIDs = []; openPeerID = nil
        NotificationService.shared.setBadgeCount(0)
        lockedChatPeerIDs = []; sessionUnlockedChatPeerIDs = []
        blockedPeerIDs = []; mutedPeerIDs = []
        pinnedPeerIDs = []; archivedPeerIDs = []
        groups = []; mediaProgress = [:]
        typingExpiry.values.forEach { $0.cancel() }; typingExpiry = [:]
        gateRecord = nil; hasPrivateKey = false
        authFeedback = [:]
        KeychainStore.delete(account: "gate-record")
        UserDefaults.standard.removeObject(forKey: "planechat.name")
        // Back to first open: profile sheet again, Bluetooth off
        // until a new name is chosen.
        profile = UserProfile(name: "",
                              colorIndex: UserProfile.colorIndex(forSeed: deviceID),
                              privateMode: false)
        onboardingDone = false
        onboardingStep = .profile
        needsOnboarding = true
        bluetoothStatus = "Bluetooth not started yet"
        relayPeerID = nil
        relayStatus = "Not connected to a relay"
        isUnlocked = true
        rejectedPeerIDs = []
        bluetooth.updateDisplayName("PlaneChat")
        bluetooth.stop()
        bluetoothStarted = false
        try? store.wipe()
        persist()
    }

    private func persist() {
        var snapshot = StoreSnapshot()
        // Never persist the empty pre-onboarding placeholder, or the
        // next launch would think a profile was already chosen. A
        // chosen profile IS persisted during onboarding step 2 (with
        // onboardingDone=false) so an interruption resumes there.
        snapshot.profile = profile.name.isEmpty ? nil : profile
        snapshot.onboardingDone = onboardingDone
        snapshot.peers = peers
        snapshot.messages = messages
        snapshot.queue = queue.items
        snapshot.seenMessageIDs = Array(queue.seenMessageIDs)
        snapshot.unreadPeerIDs = Array(unreadPeerIDs).sorted()
        snapshot.lockedPeerIDs = Array(lockedChatPeerIDs).sorted()
        snapshot.blockedPeerIDs = Array(blockedPeerIDs).sorted()
        snapshot.mutedPeerIDs = Array(mutedPeerIDs).sorted()
        snapshot.pinnedPeerIDs = Array(pinnedPeerIDs).sorted()
        snapshot.archivedPeerIDs = Array(archivedPeerIDs).sorted()
        snapshot.groups = groups
        try? store.save(snapshot)
    }
}

// MARK: Groups + chunked media

extension AppModel {
    static func messageID(fromQueueID id: String) -> String {
        String(id.split(separator: "|").first ?? Substring(id))
    }
    static func avatarPhoto(fromBase64 raw: String?) -> Data? {
        guard let raw,
              let data = Data(base64Encoded: raw),
              data.count <= PlaneProtocol.maxAvatarPhotoBytes
        else { return nil }
        return data
    }

    func group(for id: String) -> GroupChat? {
        groups.first { $0.id == id }
    }
    /// Members we can actually address (known peers, not self,
    /// not blocked). Unknown members are skipped until seen.
    func groupMembers(_ group: GroupChat) -> [Peer] {
        group.memberIDs.compactMap { id in
            guard id != deviceID, !blockedPeerIDs.contains(id)
            else { return nil }
            return peers.first { $0.id == id && !$0.isGroup }
        }
    }
    private func syncGroupPeer(_ group: GroupChat) {
        let peer = Peer(id: group.id, name: group.name,
                        platform: "group", lastSeen: Date(),
                        isConnected: groupMembers(group)
                            .contains { $0.isConnected },
                        avatarColorIndex: group.colorIndex,
                        status: "\(group.memberIDs.count) members")
        if let i = peers.firstIndex(where: { $0.id == group.id }) {
            peers[i] = peer
        } else {
            peers.append(peer)
        }
    }
    private func groupSystemMessage(_ group: GroupChat,
                                    text: String) {
        messages.append(ChatMessage(
            peerID: group.id, text: text, outgoing: false,
            state: .received, senderID: "system",
            senderName: group.name))
    }

    @discardableResult
    func createGroup(name: String, colorIndex: Int,
                     memberIDs: [String]) -> Peer? {
        let known = Set(peers.filter { !$0.isGroup }.map(\.id))
        let members = Array(Set(memberIDs + [deviceID]))
            .filter { $0 == deviceID || known.contains($0) }
        guard members.count >= 2,
              members.count <= PlaneProtocol.maxGroupMembers,
              !name.trimmingCharacters(
                in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        let suffix = String((0..<8).map { _ in
            "abcdefghjkmnpqrstuvwxyz23456789".randomElement()! })
        let group = GroupChat(id: "grp-\(suffix)", name: name,
                              colorIndex: colorIndex,
                              memberIDs: members,
                              creatorID: deviceID)
        groups.append(group)
        syncGroupPeer(group)
        groupSystemMessage(group, text: "You created this group")
        sendGroupEnvelope(action: "create", group: group,
                          text: nil, messageID: nil)
        persist()
        return peers.first { $0.id == group.id }
    }

    /// Rename / recolour / add members. Creator or any member
    /// may add; only the creator removes others (see below).
    func updateGroup(_ group: GroupChat, name: String? = nil,
                     colorIndex: Int? = nil,
                     addMemberIDs: [String] = []) {
        guard let i = groups.firstIndex(where: { $0.id == group.id })
        else { return }
        if let name, !name.trimmingCharacters(
            in: .whitespacesAndNewlines).isEmpty {
            groups[i].name = String(name.prefix(48))
        }
        if let colorIndex {
            groups[i].colorIndex =
                UserProfile.clampedColorIndex(colorIndex)
        }
        let added = addMemberIDs.filter {
            !groups[i].memberIDs.contains($0) }
        groups[i].memberIDs = Array(Set(
            groups[i].memberIDs + added)).sorted()
        guard groups[i].memberIDs.count
            <= PlaneProtocol.maxGroupMembers else { return }
        syncGroupPeer(groups[i])
        if !added.isEmpty {
            let names = added.compactMap { id in
                peers.first { $0.id == id }?.name
            }.joined(separator: ", ")
            groupSystemMessage(groups[i],
                               text: "Added \(names)")
        }
        sendGroupEnvelope(action: "update", group: groups[i],
                          text: nil, messageID: nil)
        persist()
    }

    func removeGroupMember(_ group: GroupChat, memberID: String) {
        guard group.creatorID == deviceID, memberID != deviceID,
              let i = groups.firstIndex(where: { $0.id == group.id })
        else { return }
        // Tell everyone (including the removed member) first,
        // with the old snapshot, then shrink locally.
        sendGroupEnvelope(action: "leave", group: group,
                          text: nil, messageID: nil,
                          removedID: memberID)
        groups[i].memberIDs.removeAll { $0 == memberID }
        syncGroupPeer(groups[i])
        let name = peers.first { $0.id == memberID }?.name
            ?? "A member"
        groupSystemMessage(groups[i], text: "\(name) was removed")
        persist()
    }

    func leaveGroup(_ group: GroupChat) {
        sendGroupEnvelope(action: "leave", group: group,
                          text: nil, messageID: nil)
        groups.removeAll { $0.id == group.id }
        peers.removeAll { $0.id == group.id }
        messages.removeAll { $0.peerID == group.id }
        unreadPeerIDs.remove(group.id)
        lockedChatPeerIDs.remove(group.id)
        sessionUnlockedChatPeerIDs.remove(group.id)
        mutedPeerIDs.remove(group.id)
        pinnedPeerIDs.remove(group.id)
        archivedPeerIDs.remove(group.id)
        NotificationService.shared.setBadgeCount(badgeCount)
        persist()
    }

    /// Fan a group envelope out pairwise: one addressed copy
    /// per member, each with that member's private proof.
    /// Messages go through the offline queue; create/update/
    /// leave are fire-and-forget (next update re-syncs).
    private func sendGroupEnvelope(action: String,
                                   group: GroupChat,
                                   text: String?,
                                   messageID: String?,
                                   removedID: String? = nil,
                                   replyToID: String? = nil,
                                   replyPreview: String? = nil) {
        for member in groupMembers(group) {
            var envelope = GroupEnvelope(
                id: messageID ?? UUID().uuidString,
                action: action, groupID: group.id,
                groupName: group.name,
                colorIndex: group.colorIndex,
                memberIDs: group.memberIDs,
                creatorID: group.creatorID,
                removedID: removedID, text: text,
                ts: Int64(Date().timeIntervalSince1970 * 1000),
                from: ChatFrom(peerId: deviceID,
                               name: displayName,
                               avatarColor: profile.colorIndex),
                to: member.id,
                replyToID: replyToID,
                replyPreview: replyPreview)
            if let info = member.privateInfo, info.required,
               let key = peerKeys[member.id] ?? sessionKey {
                envelope.auth = PrivateKey.proof(
                    key: key, target: info,
                    targetPeerId: member.id,
                    senderPeerId: deviceID,
                    chatId: envelope.id)
            }
            guard let data = try? JSONEncoder().encode(envelope)
            else { continue }
            if action == "message" {
                queue.enqueue(QueuedFrame(
                    id: "\(envelope.id)|\(member.id)",
                    peerID: member.id,
                    wireMessageId: freshWireId(),
                    envelope: data,
                    frameTypeRaw: FrameType.group.rawValue))
            } else if bluetooth.hasAnyLink,
                      let frames = try? Wire.frames(
                        type: .group,
                        messageId: freshWireId(),
                        envelope: data,
                        maxFrame: min(member.maxFrame,
                            PlaneProtocol.maxSendFrame)) {
                bluetooth.send(frames: frames)
            }
        }
        if action == "message" { flushQueue() }
    }

    private func enqueueGroup(message: ChatMessage,
                              groupPeer: Peer) {
        guard let group = group(for: groupPeer.id) else {
            updateState(message.id, .failed); return
        }
        // Members we cannot message (private, no key) are
        // skipped; the rest still get it.
        let reachable = groupMembers(group)
            .filter { canMessage($0) }
        guard !reachable.isEmpty else {
            updateState(message.id, .failed); return
        }
        var reachableGroup = group
        reachableGroup.memberIDs = reachable.map(\.id)
            + [deviceID]
        sendGroupEnvelope(action: "message",
                          group: reachableGroup,
                          text: message.text,
                          messageID: message.id,
                          replyToID: message.replyToID,
                          replyPreview: message.replyPreview)
        persist()
    }

    private func verifyPrivateProof(auth: String?,
                                    senderID: String,
                                    chatID: String) -> Bool {
        guard let record = gateRecord else { return true }
        guard let auth else { return false }
        return record.verify(proof: auth,
                             targetPeerId: deviceID,
                             senderPeerId: senderID,
                             chatId: chatID)
    }

    private func handleGroupEnvelope(_ data: Data,
                                     wireMessageId: UInt32) {
        guard let env = try? JSONDecoder().decode(
                GroupEnvelope.self, from: data),
              let from = env.from, from.peerId != deviceID,
              Peer.isValidPeerID(from.peerId),
              GroupChat.isGroupID(env.groupID),
              env.to == deviceID else { return }
        if blockedPeerIDs.contains(from.peerId)
            || blockedPeerIDs.contains(env.groupID) {
            sendAck(wireMessageId: wireMessageId,
                    status: .accepted)
            return
        }
        guard verifyPrivateProof(auth: env.auth,
                                 senderID: from.peerId,
                                 chatID: env.id) else {
            sendAck(wireMessageId: wireMessageId,
                    status: .privateRejected)
            return
        }
        let members = env.memberIDs ?? []
        switch env.action {
        case "create", "update":
            guard members.contains(deviceID),
                  members.contains(from.peerId),
                  members.count >= 2,
                  members.count
                      <= PlaneProtocol.maxGroupMembers,
                  let name = env.groupName, !name.isEmpty
            else { return }
            let incoming = GroupChat(
                id: env.groupID, name: name,
                colorIndex: env.colorIndex ?? 0,
                memberIDs: members,
                creatorID: env.creatorID ?? from.peerId)
            if let i = groups.firstIndex(
                where: { $0.id == env.groupID }) {
                // Only members may update; creator stays.
                guard groups[i].memberIDs
                    .contains(from.peerId) else { return }
                var merged = incoming
                merged.creatorID = groups[i].creatorID
                merged.createdAt = groups[i].createdAt
                groups[i] = merged
            } else {
                groups.append(incoming)
                groupSystemMessage(
                    incoming,
                    text: "\(from.name) added you to this group")
                unreadPeerIDs.insert(env.groupID)
            }
            syncGroupPeer(group(for: env.groupID) ?? incoming)
            sendAck(wireMessageId: wireMessageId,
                    status: .accepted)
            persist()
        case "leave":
            guard var existing = group(for: env.groupID)
            else { return }
            if let removed = env.removedID {
                // Only the creator removes others.
                guard existing.creatorID == from.peerId
                else { return }
                if removed == deviceID {
                    groups.removeAll { $0.id == env.groupID }
                    peers.removeAll { $0.id == env.groupID }
                    messages.removeAll {
                        $0.peerID == env.groupID }
                    unreadPeerIDs.remove(env.groupID)
                } else {
                    existing.memberIDs.removeAll {
                        $0 == removed }
                    if let i = groups.firstIndex(
                        where: { $0.id == env.groupID }) {
                        groups[i] = existing
                    }
                    syncGroupPeer(existing)
                    groupSystemMessage(
                        existing,
                        text: "A member was removed")
                }
            } else {
                existing.memberIDs.removeAll {
                    $0 == from.peerId }
                if let i = groups.firstIndex(
                    where: { $0.id == env.groupID }) {
                    groups[i] = existing
                }
                syncGroupPeer(existing)
                groupSystemMessage(existing,
                                   text: "\(from.name) left")
            }
            sendAck(wireMessageId: wireMessageId,
                    status: .accepted)
            persist()
        case "message":
            guard let existing = group(for: env.groupID),
                  existing.memberIDs.contains(from.peerId),
                  existing.memberIDs.contains(deviceID),
                  let text = env.text, !text.isEmpty
            else { return }
            if !queue.markSeen(env.id) {
                sendAck(wireMessageId: wireMessageId,
                        status: .accepted)
                persist(); return
            }
            noteTyping(peerID: env.groupID, isTyping: false)
            let viewing = appIsActive
                && openPeerID == env.groupID
                && !isChatLocked(env.groupID)
            if !viewing { unreadPeerIDs.insert(env.groupID) }
            archivedPeerIDs.remove(env.groupID)
            let clean = String(
                text.prefix(PlaneProtocol.maxChatChars))
            messages.append(ChatMessage(
                id: env.id, peerID: env.groupID, text: clean,
                outgoing: false,
                date: Date(timeIntervalSince1970:
                    TimeInterval(env.ts) / 1000),
                state: .received,
                replyToID: env.replyToID,
                replyPreview: env.replyPreview.map {
                    String($0.prefix(120)) },
                senderID: from.peerId,
                senderName: String(from.name.prefix(64))))
            NotificationService.shared.setBadgeCount(badgeCount)
            if !viewing
                && !mutedPeerIDs.contains(env.groupID) {
                NotificationService.shared.notifyMessage(
                    peerID: env.groupID,
                    senderName: existing.name,
                    preview: "\(from.name): \(clean)",
                    isLocked: isChatLocked(env.groupID),
                    badgeCount: badgeCount)
            }
            sendAck(wireMessageId: wireMessageId,
                    status: .accepted)
            persist()
        default:
            return
        }
    }

    // MARK: Chunked media send/receive

    /// Send a compressed photo or short voice note, 1:1 or
    /// group (fan-out). Chunks go sequentially with progress;
    /// state .sent means handed to Bluetooth, not confirmed
    /// (no per-chunk receipt tracking — honest label).
    func sendMedia(data: Data, kind: String,
                   duration: Double? = nil, to peer: Peer) {
        let cap = kind == "voice"
            ? PlaneProtocol.maxVoiceBytes
            : PlaneProtocol.maxPhotoBytes
        guard canMessage(peer), !data.isEmpty,
              data.count <= cap else { return }
        let label = kind == "voice"
            ? "🎙 Voice message" : "📷 Photo"
        let message = ChatMessage(
            peerID: peer.id, text: label, outgoing: true,
            state: .sending, mediaKind: kind, mediaData: data,
            mediaDuration: duration)
        archivedPeerIDs.remove(peer.id)
        messages.append(message)
        mediaProgress[message.id] = 0
        persist()
        let recipients: [Peer]
        var groupSnapshot: GroupChat?
        if peer.isGroup, let group = group(for: peer.id) {
            recipients = groupMembers(group)
                .filter { canMessage($0) }
            groupSnapshot = group
        } else {
            recipients = [peer]
        }
        guard bluetooth.hasAnyLink, !recipients.isEmpty else {
            updateState(message.id, .failed)
            mediaProgress[message.id] = nil
            persist(); return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            var sentAny = false
            let totalChunks = max(1, (data.count
                + PlaneProtocol.mediaChunkBytes - 1)
                / PlaneProtocol.mediaChunkBytes)
            var done = 0
            for recipient in recipients {
                var auth: String?
                if let info = recipient.privateInfo,
                   info.required,
                   let key = self.peerKeys[recipient.id]
                       ?? self.sessionKey {
                    auth = PrivateKey.proof(
                        key: key, target: info,
                        targetPeerId: recipient.id,
                        senderPeerId: self.deviceID,
                        chatId: message.id)
                }
                let chunks = MediaEnvelope.chunks(
                    id: message.id, mediaKind: kind,
                    data: data, duration: duration,
                    groupID: groupSnapshot?.id,
                    groupName: groupSnapshot?.name,
                    memberIDs: groupSnapshot?.memberIDs,
                    ts: Int64(message.date
                        .timeIntervalSince1970 * 1000),
                    from: ChatFrom(
                        peerId: self.deviceID,
                        name: self.displayName,
                        avatarColor: self.profile.colorIndex),
                    to: recipient.id, auth: auth)
                for chunk in chunks {
                    if let payload = try? JSONEncoder()
                        .encode(chunk),
                       let frames = try? Wire.frames(
                        type: .media,
                        messageId: self.freshWireId(),
                        envelope: payload,
                        maxFrame: min(recipient.maxFrame,
                            PlaneProtocol.maxSendFrame)),
                       self.bluetooth.send(frames: frames) {
                        sentAny = true
                    }
                    done += 1
                    self.mediaProgress[message.id] =
                        Double(done)
                        / Double(totalChunks
                            * recipients.count)
                    // Pace chunks so the BLE write queue and
                    // the receiver's reassembler keep up.
                    try? await Task.sleep(
                        nanoseconds: 30_000_000)
                }
            }
            self.updateState(message.id,
                             sentAny ? .sent : .failed)
            self.mediaProgress[message.id] = nil
            self.persist()
        }
    }

    private func handleMediaEnvelope(_ data: Data,
                                     wireMessageId: UInt32) {
        guard let env = try? JSONDecoder().decode(
                MediaEnvelope.self, from: data),
              let from = env.from, from.peerId != deviceID,
              Peer.isValidPeerID(from.peerId),
              env.to == deviceID,
              env.mediaKind == "photo"
                  || env.mediaKind == "voice" else { return }
        if blockedPeerIDs.contains(from.peerId) {
            sendAck(wireMessageId: wireMessageId,
                    status: .accepted)
            return
        }
        guard verifyPrivateProof(auth: env.auth,
                                 senderID: from.peerId,
                                 chatID: env.id) else {
            sendAck(wireMessageId: wireMessageId,
                    status: .privateRejected)
            return
        }
        // Group media: must be a known group we're both in.
        // (Unknown group: drop — create/update must come first,
        // so media can't invent a group.)
        var threadID = from.peerId
        var groupName: String?
        if let groupID = env.groupID {
            if blockedPeerIDs.contains(groupID) {
                sendAck(wireMessageId: wireMessageId,
                        status: .accepted)
                return
            }
            guard let existing = group(for: groupID),
                  existing.memberIDs.contains(from.peerId),
                  existing.memberIDs.contains(deviceID)
            else { return }
            threadID = groupID
            groupName = existing.name
        }
        sendAck(wireMessageId: wireMessageId, status: .accepted)
        if messages.contains(where: { $0.id == env.id }) {
            return // already have the whole item
        }
        guard let assembled = mediaReassembler.ingest(env)
        else {
            if let progress = mediaReassembler
                .progress(id: env.id) {
                mediaProgress[env.id] = progress
            }
            return
        }
        mediaProgress[env.id] = nil
        _ = queue.markSeen(env.id)
        let viewing = appIsActive && openPeerID == threadID
            && !isChatLocked(threadID)
        if !viewing { unreadPeerIDs.insert(threadID) }
        archivedPeerIDs.remove(threadID)
        let label = env.mediaKind == "voice"
            ? "🎙 Voice message" : "📷 Photo"
        messages.append(ChatMessage(
            id: env.id, peerID: threadID,
            text: env.caption ?? label, outgoing: false,
            date: Date(timeIntervalSince1970:
                TimeInterval(env.ts) / 1000),
            state: .received,
            senderID: env.groupID == nil ? nil : from.peerId,
            senderName: env.groupID == nil ? nil
                : String(from.name.prefix(64)),
            mediaKind: env.mediaKind, mediaData: assembled,
            mediaDuration: env.duration))
        NotificationService.shared.setBadgeCount(badgeCount)
        if !viewing && !mutedPeerIDs.contains(threadID) {
            NotificationService.shared.notifyMessage(
                peerID: threadID,
                senderName: groupName
                    ?? String(from.name.prefix(64)),
                preview: env.groupID == nil ? label
                    : "\(from.name): \(label)",
                isLocked: isChatLocked(threadID),
                badgeCount: badgeCount)
        }
        persist()
    }
}
