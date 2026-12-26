import XCTest
import CryptoKit
@testable import PlaneChatCore

/// Pinned to shared/test_vectors.json + docs/PROTOCOL.md.
final class PlaneChatCoreTests: XCTestCase {
    func testCRC32Vectors() {
        XCTAssertEqual(Wire.crc32(Data()), 0)
        XCTAssertEqual(Wire.crc32(Data("123456789".utf8)), 3_421_780_262)
        XCTAssertEqual(Wire.crc32(Data("PlaneChat".utf8)), 3_105_469_410)
    }

    func testFrameVectors() throws {
        let cases: [(Frame, String)] = [
            (Frame(type: .chat, messageId: 42, payload: Data("hi".utf8)),
             "501300000000002a0000000168690c384cf8"),
            (Frame(type: .ack, messageId: 42, payload: Data([0])),
             "501400000000002a0000000100b6ccb061"),
            (Frame(type: .chat, messageId: 1000, seq: 2, total: 5),
             "50130000000003e8000200059d64e0f8"),
            (Frame(type: .hello, messageId: 7, payload: Data("{\"kind\":\"hello\"}".utf8)),
             "5011000000000007000000017b226b696e64223a2268656c6c6f227daac140a9"),
            (Frame(type: .auth, messageId: 99, payload: Data("{\"kind\":\"auth\"}".utf8)),
             "5019000000000063000000017b226b696e64223a2261757468227d9beedc06"),
        ]
        for (frame, hex) in cases {
            let encoded = try Wire.encode(frame)
            XCTAssertEqual(encoded.map { String(format: "%02x", $0) }.joined(), hex)
            XCTAssertEqual(try Wire.decode(encoded), frame)
        }
    }

    func testCorruptFrameDropped() throws {
        var data = try Wire.encode(Frame(type: .chat, messageId: 1, payload: Data("x".utf8)))
        data[12] ^= 0xFF
        XCTAssertThrowsError(try Wire.decode(data)) { XCTAssertEqual($0 as? WireError, .badCRC) }
    }

    func testChunkingAndReassembly() throws {
        let envelope = Data(repeating: 65, count: 500)
        // 20-byte frames: 4 payload bytes each.
        let frames = try Wire.frames(type: .chat, messageId: 9, envelope: envelope, maxFrame: 20)
        XCTAssertEqual(frames.count, 125)
        XCTAssertTrue(frames.allSatisfy { $0.count <= 20 })
        let reassembler = EnvelopeReassembler()
        var result: Data?
        for data in frames.reversed() {
            if let done = reassembler.ingest(try Wire.decode(data)) { result = done.envelope }
        }
        XCTAssertEqual(result, envelope)
    }

    func testMissingSeqsForNack() throws {
        let frames = try Wire.frames(type: .chat, messageId: 3,
                                     envelope: Data(repeating: 1, count: 100), maxFrame: 36)
        let reassembler = EnvelopeReassembler()
        for (i, data) in frames.enumerated() where i != 2 {
            _ = reassembler.ingest(try Wire.decode(data))
        }
        XCTAssertEqual(reassembler.missingSeqs(messageId: 3), [2])
        XCTAssertEqual(Wire.nackSeqs(from: Wire.nackPayload(missing: [2, 5])), [2, 5])
    }

    func testPrivateVectors() {
        let verifier = PrivateKey.verifier(key: "A7K9QX2M4P",
                                           saltHex: "00112233445566778899aabbccddeeff")
        XCTAssertEqual(verifier,
                       "c769754001218a35666afa227342c3b501eb0844607dc0d01c304af42e8d9633")
        // Case-insensitive: lowercase derives the same verifier.
        XCTAssertEqual(PrivateKey.verifier(key: "a7k9qx2m4p",
                                           saltHex: "00112233445566778899aabbccddeeff"),
                       verifier)
        let proof = PrivateKey.proof(verifierHex: verifier,
                                     challengeHex: "ffeeddccbbaa99887766554433221100",
                                     context: "companion-pi-1:phone-8f3ka")
        XCTAssertEqual(proof,
                       "c11960511479f22a488698c2b908cac10acd387017dc89e52414fb3c036e2941")
    }

    func testLegacyPrivateVectorStillVerifies() {
        // Existing stored legacy verifier: unchanged derivation.
        let verifier = PrivateKey.verifier(key: "12345",
                                           saltHex: "00112233445566778899aabbccddeeff")
        XCTAssertEqual(verifier,
                       "457378f7901e786a79a3400134607256015cb6e23dbc721ef6296df91467f64d")
        XCTAssertEqual(PrivateKey.proof(verifierHex: verifier,
                                        challengeHex: "ffeeddccbbaa99887766554433221100",
                                        context: "companion-pi-1:phone-8f3ka"),
                       "2232781180178d72df416fa87c7454cb21dd76af45f635634b9f10d43684a3ef")
    }

    func testPrivateKeyFormats() {
        XCTAssertTrue(PrivateKey.isValid("A7K9QX2M4P"))
        XCTAssertTrue(PrivateKey.isValid("a7k9qx2m4p"))
        XCTAssertFalse(PrivateKey.isValid("12345"))       // legacy, not new
        XCTAssertFalse(PrivateKey.isValid("A7K9QX2M4"))    // 9 chars
        XCTAssertFalse(PrivateKey.isValid("A7K9QX2M4PX"))  // 11 chars
        XCTAssertFalse(PrivateKey.isValid("A7K9QX2M4!"))   // symbol
        XCTAssertFalse(PrivateKey.isValid("A7K9QX2M P"))   // space
        XCTAssertTrue(PrivateKey.isLegacy("04213"))
        XCTAssertFalse(PrivateKey.isLegacy("0421a"))
        XCTAssertFalse(PrivateKey.isLegacy("A7K9QX2M4P"))
        XCTAssertTrue(PrivateKey.isAccepted("A7K9QX2M4P"))
        XCTAssertTrue(PrivateKey.isAccepted("04213"))
        XCTAssertFalse(PrivateKey.isAccepted("4213"))
        XCTAssertEqual(PrivateKey.normalize("a7k9qx2m4p"), "A7K9QX2M4P")
        XCTAssertEqual(PrivateKey.normalize("04213"), "04213")
        for _ in 0..<50 {
            let generated = PrivateKey.generate()
            XCTAssertEqual(generated.count, 10)
            XCTAssertTrue(PrivateKey.isValid(generated))
            XCTAssertEqual(generated, PrivateKey.normalize(generated))
        }
    }

    func testGateRecordRotationAndProof() {
        let record = GateRecord(key: "A7K9QX2M4P")
        XCTAssertTrue(record.matches(key: "A7K9QX2M4P"))
        XCTAssertTrue(record.matches(key: "a7k9qx2m4p"))
        XCTAssertFalse(record.matches(key: "A7K9QX2M4Q"))
        let proof = PrivateKey.proof(key: "a7k9qx2m4p", target: record.publicInfo,
                                     targetPeerId: "ios-abc123", senderPeerId: "mac-xyz789",
                                     chatId: "chat-1")
        XCTAssertTrue(record.verify(proof: proof, targetPeerId: "ios-abc123",
                                    senderPeerId: "mac-xyz789", chatId: "chat-1"))
        XCTAssertFalse(record.verify(proof: proof, targetPeerId: "ios-abc123",
                                     senderPeerId: "mac-xyz789", chatId: "chat-2"))
        let rotated = GateRecord(key: "Z3B8N6K1QW")
        XCTAssertFalse(rotated.matches(key: "A7K9QX2M4P"))
        XCTAssertNotEqual(record.salt, rotated.salt)
        XCTAssertFalse(rotated.verify(proof: proof, targetPeerId: "ios-abc123",
                                      senderPeerId: "mac-xyz789", chatId: "chat-1"))
    }

    func testRateLimiterCooldown() {
        var limiter = RateLimiter()
        let now = Date()
        for _ in 0..<4 { limiter.recordFailure(now: now) }
        XCTAssertEqual(limiter.waitRemaining(now: now), 0)
        limiter.recordFailure(now: now)
        XCTAssertEqual(limiter.waitRemaining(now: now), 60, accuracy: 0.1)
        limiter.recordSuccess()
        XCTAssertEqual(limiter.waitRemaining(now: now), 0)
    }

    func testShareCodeAndPeerID() {
        XCTAssertEqual(ShareCode.make(peerId: "ios-8f3ka2", key: "a7k9qx2m4p"),
                       "PLANECHAT1:ios-8f3ka2:A7K9QX2M4P")
        let parsed = ShareCode.parse("PLANECHAT1:ios-8f3ka2:a7k9qx2m4p")
        XCTAssertEqual(parsed?.peerId, "ios-8f3ka2")
        XCTAssertEqual(parsed?.key, "A7K9QX2M4P")
        // Legacy share codes still parse.
        XCTAssertEqual(ShareCode.parse("PLANECHAT1:ios-8f3ka2:04213")?.key,
                       "04213")
        XCTAssertNil(ShareCode.parse("PLANECHAT1:ios-8f3ka2:4213"))
        XCTAssertNil(ShareCode.parse("PLANECHAT1:ios-8f3ka2:A7K9QX2M4!"))
        XCTAssertTrue(Peer.isValidPeerID("phone-8f3ka"))
        XCTAssertFalse(Peer.isValidPeerID("bad id!"))
    }

    func testQueueRetryAckExpiryDedup() {
        var queue = OutboundQueue()
        let start = Date()
        queue.enqueue(QueuedFrame(id: "m1", peerID: "b", wireMessageId: 77,
                                  envelope: Data([1]), enqueuedAt: start))
        XCTAssertEqual(queue.due(for: "b", now: start).count, 1)
        queue.markAttempt(id: "m1", now: start)
        XCTAssertEqual(queue.due(for: "b", now: start).count, 0)
        XCTAssertEqual(queue.due(for: "b", now: start.addingTimeInterval(5)).count, 1)
        XCTAssertEqual(queue.acknowledge(wireMessageId: 77), "m1")
        XCTAssertNil(queue.acknowledge(wireMessageId: 77))

        queue.enqueue(QueuedFrame(id: "m2", peerID: "b", wireMessageId: 78,
                                  envelope: Data([2]), enqueuedAt: start))
        XCTAssertEqual(queue.prune(now: start.addingTimeInterval(PlaneProtocol.queueTTL + 1)), ["m2"])
        XCTAssertTrue(queue.markSeen("m3"))
        XCTAssertFalse(queue.markSeen("m3"))
    }

    func testEncryptedStoreRoundTripAndTamperFails() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("planechat-test-\(UUID().uuidString).sealed")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = EncryptedStore(fileURL: url, key: EncryptedStore.newDeviceKey())
        XCTAssertEqual(try store.load(), StoreSnapshot())
        var snapshot = StoreSnapshot()
        snapshot.messages = [ChatMessage(id: "m1", peerID: "b", text: "secret-ish",
                                         outgoing: true, state: .queued)]
        try store.save(snapshot)
        XCTAssertEqual(try store.load(), snapshot)
        let other = EncryptedStore(fileURL: url, key: EncryptedStore.newDeviceKey())
        XCTAssertThrowsError(try other.load())
        let raw = try Data(contentsOf: url)
        XCTAssertNil(raw.range(of: Data("secret-ish".utf8)))
    }

    func testShortcutURLIsEncoded() {
        XCTAssertEqual(MediaHandoff.shortcutURL()?.absoluteString,
                       "shortcuts://run-shortcut?name=PlaneChat%20AirDrop")
        XCTAssertEqual(MediaHandoff.shortcutURL(name: "A & B")?.absoluteString,
                       "shortcuts://run-shortcut?name=A%20%26%20B")
    }

    func testMediaHandoffPlaceholderNeverClaimsReceipt() {
        XCTAssertEqual(
            MediaHandoff.placeholderText(fileName: "IMG_1.jpg", via: .shareSheet),
            "Photo handed off to AirDrop via share sheet (IMG_1.jpg) — PlaneChat can't confirm receipt")
        XCTAssertEqual(
            MediaHandoff.placeholderText(fileName: "clip.mov", via: .shortcut),
            "Video handed off to AirDrop via Shortcut (clip.mov) — PlaneChat can't confirm receipt")
        XCTAssertEqual(MediaHandoff.mediaKind(fileName: "a.MP4"), "Video")
        XCTAssertEqual(MediaHandoff.mediaKind(fileName: "a.heic"), "Photo")
    }

    func testChatMessageDecodesWithoutHandoffField() throws {
        // Store written before media handoff existed: no handoff key.
        let old = Data(#"{"id":"m1","peerID":"b","text":"hi","outgoing":true,"date":0,"state":"sent"}"#.utf8)
        let decoded = try JSONDecoder().decode(ChatMessage.self, from: old)
        XCTAssertNil(decoded.handoff)
        XCTAssertEqual(decoded.state, .sent)
        let note = ChatMessage(peerID: "b", text: "note", outgoing: true,
                               state: .handedOff,
                               handoff: MediaHandoffMethod.shareSheet.rawValue)
        let roundTripped = try JSONDecoder().decode(
            ChatMessage.self, from: JSONEncoder().encode(note))
        XCTAssertEqual(roundTripped, note)
    }

    func testProfileInitialsColourAndName() {
        XCTAssertEqual(UserProfile.initials(for: "Caspar Toovey"), "CT")
        XCTAssertEqual(UserProfile.initials(for: "caspar"), "C")
        XCTAssertEqual(UserProfile.initials(for: "  "), "?")
        XCTAssertEqual(UserProfile(name: "  Caspar  ", colorIndex: 9,
                                   privateMode: false).name, "Caspar")
        XCTAssertEqual(UserProfile(name: "Caspar", colorIndex: 9,
                                   privateMode: false).colorIndex, 1)
        XCTAssertEqual(UserProfile(name: "Caspar", colorIndex: -1,
                                   privateMode: true).colorIndex, 7)
        // Stable seed colour for peers that sent none.
        XCTAssertEqual(UserProfile.colorIndex(forSeed: "ios-abc123"),
                       UserProfile.colorIndex(forSeed: "ios-abc123"))
        XCTAssertTrue((0..<UserProfile.colorCount).contains(
            UserProfile.colorIndex(forSeed: "mac-xyz789")))
    }

    func testOldStoreAndHelloDecodeWithoutProfileFields() throws {
        // Store written before profiles: no profile key, peer without
        // avatarColorIndex.
        let oldStore = Data(#"{"peers":[{"id":"ios-abc123","name":"Sam","platform":"iPhone","lastSeen":0,"isConnected":false,"maxFrame":182}],"messages":[],"queue":[],"seenMessageIDs":[]}"#.utf8)
        let snapshot = try JSONDecoder().decode(StoreSnapshot.self, from: oldStore)
        XCTAssertNil(snapshot.profile)
        XCTAssertNil(snapshot.peers.first?.avatarColorIndex)
        XCTAssertEqual(snapshot.peers.first?.initials, "S")
        XCTAssertEqual(snapshot.peers.first?.isPrivate, false)
        // Hello from an older sender: no avatarColor.
        let oldHello = Data(#"{"kind":"hello","v":1,"peerId":"ios-abc123","name":"Sam","app":"planechat-ios","maxFrame":182,"caps":["chat"]}"#.utf8)
        let hello = try JSONDecoder().decode(HelloEnvelope.self, from: oldHello)
        XCTAssertNil(hello.avatarColor)
        XCTAssertNil(hello.private)
        // Profile round-trips inside the snapshot.
        var withProfile = StoreSnapshot()
        withProfile.profile = UserProfile(name: "Caspar", colorIndex: 3,
                                          privateMode: true)
        let roundTripped = try JSONDecoder().decode(
            StoreSnapshot.self, from: JSONEncoder().encode(withProfile))
        XCTAssertEqual(roundTripped.profile, withProfile.profile)
    }

    func testOnboardingSteps() throws {
        // Genuine first open: profile first, then Bluetooth.
        XCTAssertEqual(Onboarding.step(profileChosen: false,
                                       onboardingDone: nil,
                                       hasLegacyIdentity: false), .profile)
        // Killed between steps: resume at Bluetooth, don't re-ask name.
        XCTAssertEqual(Onboarding.step(profileChosen: true,
                                       onboardingDone: false,
                                       hasLegacyIdentity: false), .bluetooth)
        XCTAssertEqual(Onboarding.step(profileChosen: false,
                                       onboardingDone: false,
                                       hasLegacyIdentity: false), .profile)
        // Finished, and pre-onboarding stores: never nag again.
        XCTAssertEqual(Onboarding.step(profileChosen: true,
                                       onboardingDone: true,
                                       hasLegacyIdentity: false), .done)
        XCTAssertEqual(Onboarding.step(profileChosen: true,
                                       onboardingDone: nil,
                                       hasLegacyIdentity: false), .done)
        XCTAssertEqual(Onboarding.step(profileChosen: false,
                                       onboardingDone: nil,
                                       hasLegacyIdentity: true), .done)
        // Tri-state survives the store round-trip; old stores decode nil.
        var snapshot = StoreSnapshot()
        snapshot.onboardingDone = false
        let roundTripped = try JSONDecoder().decode(
            StoreSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(roundTripped.onboardingDone, false)
        let old = Data(#"{"peers":[],"messages":[],"queue":[],"seenMessageIDs":[]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(
            StoreSnapshot.self, from: old).onboardingDone)
    }

    func testProtocolConstants() {
        XCTAssertEqual(PlaneProtocol.serviceUUID, "706C616E-6563-4841-5400-000000000001")
        XCTAssertEqual(PlaneProtocol.inboxUUID, "706C616E-6563-4841-5400-000000000002")
        XCTAssertEqual(PlaneProtocol.outboxUUID, "706C616E-6563-4841-5400-000000000003")
    }

    func testHardwareRelayIdentification() {
        XCTAssertEqual(PlaneProtocol.relayDeviceName, "PlaneChat Relay")
        XCTAssertTrue(PlaneProtocol.isHardwareRelay(
            app: "planechat-esp32-relay", peerId: "esp32-relay-a1b2c3"))
        XCTAssertTrue(PlaneProtocol.isHardwareRelay(
            app: "planechat-pi-relay", peerId: "pi-relay-a1b2c3"))
        XCTAssertTrue(PlaneProtocol.isHardwareRelay(
            app: nil, peerId: "pi-relay-a1b2c3"))
        XCTAssertFalse(PlaneProtocol.isHardwareRelay(
            app: "planechat-ios", peerId: "ios-a1b2c3"))
        XCTAssertFalse(PlaneProtocol.isHardwareRelay(
            app: nil, peerId: nil))
    }

    func testMessagesPresentation() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let locale = Locale(identifier: "en_US_POSIX")
        let now = cal.date(from: DateComponents(
            year: 2026, month: 12, day: 13, hour: 12))!
        let earlier = now.addingTimeInterval(-3_600)
        XCTAssertTrue(MessagesPresentation.showsTimestamp(
            previous: nil, current: now, calendar: cal))
        XCTAssertFalse(MessagesPresentation.showsTimestamp(
            previous: now.addingTimeInterval(-60), current: now,
            calendar: cal))
        XCTAssertTrue(MessagesPresentation.showsTimestamp(
            previous: earlier, current: now, calendar: cal))
        XCTAssertEqual(MessagesPresentation.timestampLabel(
            for: now, now: now, calendar: cal, locale: locale),
            "Today 12:00 PM")
        XCTAssertEqual(MessagesPresentation.listTimeLabel(
            for: now.addingTimeInterval(-86_400), now: now,
            calendar: cal, locale: locale), "Yesterday")
        let a = ChatMessage(peerID: "p", text: "hi", outgoing: true,
                            date: now, state: .delivered)
        let b = ChatMessage(peerID: "p", text: "there", outgoing: true,
                            date: now.addingTimeInterval(30),
                            state: .delivered)
        let c = ChatMessage(peerID: "p", text: "yo", outgoing: false,
                            date: now.addingTimeInterval(40),
                            state: .received)
        XCTAssertTrue(MessagesPresentation.sameGroup(
            previous: a, current: b, calendar: cal))
        XCTAssertFalse(MessagesPresentation.sameGroup(
            previous: b, current: c, calendar: cal))
        XCTAssertEqual(MessagesPresentation.emojiOnlyCount("🎉"), 1)
        XCTAssertEqual(MessagesPresentation.emojiOnlyCount("👍🏽👍🏽"), 2)
        XCTAssertNil(MessagesPresentation.emojiOnlyCount("hi 🎉"))
        XCTAssertNil(MessagesPresentation.emojiOnlyCount("123"))
        XCTAssertTrue(MessagesPresentation.matches(
            query: "sam", name: "Sam", preview: ""))
        XCTAssertTrue(MessagesPresentation.matches(
            query: "plane", name: "Sam", preview: "on the plane"))
        XCTAssertFalse(MessagesPresentation.matches(
            query: "zzz", name: "Sam", preview: "hi"))
        XCTAssertNil(MessagesPresentation.unreadBadgeLabel(count: 0))
        XCTAssertEqual(MessagesPresentation.unreadBadgeLabel(count: 3),
                       "3")
        XCTAssertEqual(MessagesPresentation.unreadBadgeLabel(count: 150),
                       "99+")
        XCTAssertEqual(MessagesPresentation.presenceLabel(
            isConnected: true, lastSeen: earlier, now: now,
            calendar: cal, locale: locale), "Nearby now")
        XCTAssertEqual(MessagesPresentation.presenceLabel(
            isConnected: false,
            lastSeen: now.addingTimeInterval(-300), now: now,
            calendar: cal, locale: locale), "Last seen 5m ago")
        XCTAssertEqual(MessagesPresentation.presenceLabel(
            isConnected: false, lastSeen: earlier, now: now,
            calendar: cal, locale: locale), "Last seen 1h ago")
        // Typing envelope + proof window round-trip.
        let typing = TypingEnvelope(ts: 90_000, typing: true)
        XCTAssertEqual(TypingEnvelope.proofChatID(ts: 90_000), "typing:3")
        let decoded = try! JSONDecoder().decode(
            TypingEnvelope.self, from: JSONEncoder().encode(typing))
        XCTAssertEqual(decoded, typing)
        XCTAssertEqual(FrameType.typing.rawValue, 11)
        // Unread list: old stores decode nil, new ones round-trip.
        var snapshot = StoreSnapshot()
        snapshot.unreadPeerIDs = ["ios-abc123"]
        let roundTripped = try! JSONDecoder().decode(
            StoreSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(roundTripped.unreadPeerIDs, ["ios-abc123"])
        // Locked chats: same optional-field deal — old stores
        // (no lockedPeerIDs key) decode nil, new ones round-trip.
        XCTAssertNil(roundTripped.lockedPeerIDs)
        snapshot.lockedPeerIDs = ["ios-abc123", "mac-xyz789"]
        let lockedRoundTripped = try! JSONDecoder().decode(
            StoreSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(lockedRoundTripped.lockedPeerIDs,
                       ["ios-abc123", "mac-xyz789"])
    }

    func testControlAndConversationSetsBackwardsCompatible() throws {
        XCTAssertEqual(FrameType.control.rawValue, 12)
        let control = ControlEnvelope(
            action: "reaction", targetID: "m1", text: "❤️", ts: 1,
            from: ChatFrom(peerId: "ios-abc123", name: "Sam"),
            to: "ios-def456")
        XCTAssertEqual(try JSONDecoder().decode(
            ControlEnvelope.self,
            from: JSONEncoder().encode(control)), control)
        // Old chat envelope: no reply/forward fields.
        let oldChat = Data(#"{"kind":"chat","v":1,"id":"m1","text":"hi","ts":1}"#.utf8)
        let chat = try JSONDecoder().decode(ChatEnvelope.self, from: oldChat)
        XCTAssertNil(chat.replyToID)
        XCTAssertNil(chat.forwarded)
        // Old store: no blocked/muted/pinned/archived keys.
        var snapshot = StoreSnapshot()
        XCTAssertNil(snapshot.blockedPeerIDs)
        snapshot.blockedPeerIDs = ["ios-abc123"]
        snapshot.mutedPeerIDs = ["ios-abc123"]
        snapshot.pinnedPeerIDs = ["mac-xyz789"]
        snapshot.archivedPeerIDs = ["mac-xyz789"]
        let round = try JSONDecoder().decode(
            StoreSnapshot.self, from: JSONEncoder().encode(snapshot))
        XCTAssertEqual(round.blockedPeerIDs, ["ios-abc123"])
        XCTAssertEqual(round.pinnedPeerIDs, ["mac-xyz789"])
        // Deleted tombstone display + status trimming.
        var msg = ChatMessage(peerID: "b", text: "", outgoing: false,
                              state: .received, deleted: true)
        XCTAssertEqual(msg.displayText, "This message was deleted")
        msg.reactions = ["me": "👍"]
        XCTAssertEqual(try JSONDecoder().decode(
            ChatMessage.self, from: JSONEncoder().encode(msg)), msg)
        XCTAssertEqual(UserProfile(name: "Sam", colorIndex: 0,
                                   privateMode: false,
                                   status: "  hi  ").status, "hi")
        XCTAssertNil(UserProfile(name: "Sam", colorIndex: 0,
                                 privateMode: false,
                                 status: "   ").status)
    }

    func testGroupAndMediaBackwardsCompatible() throws {
        XCTAssertEqual(FrameType.group.rawValue, 13)
        XCTAssertEqual(FrameType.media.rawValue, 14)
        // Unknown-to-old-peers types are still valid frames here.
        let frame = Frame(type: .group, messageId: 5,
                          payload: Data("x".utf8))
        XCTAssertEqual(try Wire.decode(Wire.encode(frame)), frame)
        let group = GroupChat(id: "grp-abc12345", name: "Crew",
                              colorIndex: 2,
                              memberIDs: ["ios-b", "ios-a", "ios-a"],
                              creatorID: "ios-a")
        XCTAssertEqual(group.memberIDs, ["ios-a", "ios-b"])
        XCTAssertTrue(GroupChat.isGroupID(group.id))
        XCTAssertFalse(GroupChat.isGroupID("ios-abc123"))
        let env = GroupEnvelope(
            action: "message", groupID: group.id,
            groupName: "Crew", colorIndex: 2,
            memberIDs: group.memberIDs, creatorID: "ios-a",
            text: "hi all", ts: 1,
            from: ChatFrom(peerId: "ios-a", name: "Sam"),
            to: "ios-b")
        XCTAssertEqual(try JSONDecoder().decode(
            GroupEnvelope.self,
            from: JSONEncoder().encode(env)), env)
        // Old store: no groups key.
        let oldStore = Data(
            #"{"peers":[],"messages":[],"queue":[],"seenMessageIDs":[]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(
            StoreSnapshot.self, from: oldStore).groups)
        var snapshot = StoreSnapshot()
        snapshot.groups = [group]
        XCTAssertEqual(try JSONDecoder().decode(
            StoreSnapshot.self,
            from: JSONEncoder().encode(snapshot)).groups,
            [group])
        // Old hello: no avatarPhoto. Old profile: no photoData.
        let oldHello = Data(#"{"kind":"hello","v":1,"peerId":"ios-a","name":"Sam","app":"planechat-ios","maxFrame":182,"caps":[]}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(
            HelloEnvelope.self, from: oldHello).avatarPhoto)
        XCTAssertNil(UserProfile(
            name: "Sam", colorIndex: 0, privateMode: false,
            photoData: Data(repeating: 1,
                            count: PlaneProtocol
                                .maxAvatarPhotoBytes + 1))
            .photoData)
    }

    func testMediaChunkingAndReassembly() {
        let data = Data((0..<50_000).map { UInt8($0 % 251) })
        let chunks = MediaEnvelope.chunks(
            id: "m1", mediaKind: "photo", data: data, ts: 1,
            from: ChatFrom(peerId: "ios-a", name: "Sam"),
            to: "ios-b", auth: nil)
        XCTAssertEqual(chunks.count, 4) // 16 KB chunks
        // Every chunk envelope fits the 64 KB envelope cap.
        for chunk in chunks {
            let encoded = try! JSONEncoder().encode(chunk)
            XCTAssertLessThanOrEqual(
                encoded.count, PlaneProtocol.maxEnvelopeBytes)
        }
        let reassembler = MediaReassembler()
        var result: Data?
        for chunk in chunks.reversed() {
            if let done = reassembler.ingest(chunk) {
                result = done
            }
        }
        XCTAssertEqual(result, data)
        // Over-cap and inconsistent chunks are dropped.
        var bad = chunks[0]
        bad.totalBytes = PlaneProtocol.maxPhotoBytes + 1
        XCTAssertNil(MediaReassembler().ingest(bad))
        let partial = MediaReassembler()
        _ = partial.ingest(chunks[0])
        XCTAssertEqual(partial.progress(id: "m1") ?? 0,
                       0.25, accuracy: 0.001)
    }
}
