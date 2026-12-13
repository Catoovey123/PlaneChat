# PlaneChat — iOS

Offline chat for the plane (or anywhere with no signal). Devices find each
other over Bluetooth Low Energy and exchange messages directly: no server,
no account, no internet. Someone needs your 5-digit private key to message
you; share it in person (share code `PLANECHAT1:<peerId>:<5 digits>`).

Bundle ID: `com.caspar.planechat.ios` · SwiftUI + CoreBluetooth + CryptoKit · no web views.

Implements **PlaneChat Protocol v1** (`../../docs/PROTOCOL.md`,
pinned by `../../shared/test_vectors.json`): GATT service
`706c616e-6563-4841-5400-000000000001`, 12-byte-header frames with CRC-32,
JSON envelopes (hello/welcome/chat/ack/nack/ping/pong/bye/auth/auth-result),
20-byte frames until hello negotiates `maxFrame`.

## How it works

- **Discovery, both roles.** Advertises the PlaneChat service and scans
  for it at the same time (central + peripheral), so two native devices
  in range talk directly; relay directory entries from a companion also
  appear in Nearby.
- **5-digit private key.** Only a PBKDF2-HMAC-SHA256 verifier (60,000
  iterations) is stored, in the Keychain; hello advertises a public
  salt+challenge and senders attach a per-message SHA-256 proof. The key
  itself is never sent. 5 wrong proofs → 60s cooldown (persisted).
  Rotation = new key + salt + challenge + re-hello; old proofs die at once.
- **Encrypted local storage.** Peers, messages and the outbound queue are
  one AES-256-GCM sealed file; the device key lives in the Keychain.
- **Queue.** Stop-and-wait per peer, ~4s ACK timeout, ≤3 retries reusing
  the wire messageId, NACK-triggered resend, 1-hour TTL, duplicate
  suppression with re-ACK. ACK status 2 (stored at relay) is shown as
  sent-not-delivered, never as delivered.

## Honest limits

- Five digits is 100,000 combinations: a convenience gate against nearby
  strangers, **not** strong crypto. Captured salt+challenge+proof can be
  brute-forced offline (PBKDF2 only slows it), identity is self-asserted,
  and chat text is plaintext on the radio unless BLE link encryption is
  negotiated. Never reuse an important PIN.
- Bluetooth range is tens of metres, less through cabin walls and bodies.
  Keep the app open: iOS restricts background Bluetooth advertising and
  scanning, so a locked phone may disappear from Nearby.

## Build

```sh
./scripts/build.sh   # xcodegen generate + xcodebuild (needs Xcode + XcodeGen)
./scripts/test.sh    # xcodebuild test, or swift test for the core
```
`Package.swift` also builds the core and app target with `swift build` on a
Mac; `project.yml` (XcodeGen) is the route to a signed iOS app.

## Status

Written fresh for PlaneChat. **Not compiled**: authored on Linux with no
Swift/Xcode toolchain, so expect to fix small compile errors on first
build on a Mac. Core logic is covered by `Tests/PlaneChatCoreTests`,
including the shared protocol test vectors.
