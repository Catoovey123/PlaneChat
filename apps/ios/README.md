# PlaneChat — iOS

Offline chat for the plane (or anywhere with no signal), with an Apple
Messages feel: SF type, iMessage bubbles, Liquid Glass sheets and
AirDrop-style nearby discovery. Devices find each other over Bluetooth
Low Energy and exchange messages directly: no server, no account, no
internet.

First open is a two-step Liquid Glass onboarding sheet: (1) username,
avatar colour and optional private key (off by default), then (2)
pairing/Bluetooth — there is no pairing code, so this step explains
that nearby devices connect automatically and its **Allow Bluetooth &
connect** button is what triggers the system Bluetooth permission
prompt (Bluetooth managers aren't created before that, so no prompt
over step 1). Finishing lands on the pure Messages UI: conversation list
(search, unread dots, previews, times) and thread (grouped tailed
bubbles, centred timestamps, Delivered, typing dots, capsule
composer; light/dark). Everything else lives behind your avatar
menu / Settings — Nearby radar discovery, pairing/Bluetooth,
account/profile, private key and privacy — and compose opens a
New Message picker of nearby people. Anyone nearby can tap your
name there and message you, no code. Turn private mode on (in step
1, or later in Settings > your profile) and people need your
10-character key first — exactly 10 letters/numbers, case doesn't
matter, no symbols or spaces. They enter it in the chat, it is
proved over Bluetooth (AUTH) and never sent or stored; share it in
person (share code `PLANECHAT1:<peerId>:<10 letters/numbers>`).
A peer's old 5-digit key (or old share code) is still accepted when
entering it, and an existing 5-digit key still unlocks this app,
but you can't set/rotate to a 5-digit key any more. Your username/profile is kept in
the encrypted on-device cache and survives restart; editing it in
Settings re-advertises and re-hellos so nearby devices see the new
name straight away. The avatar colour travels as an optional
`avatarColor` field in hello/chat envelopes, so older senders without
one just get a stable colour derived from their peer id. If the app
is killed between steps, onboarding resumes at step 2; existing
users are not re-onboarded.

Quality of life: unread-count badge on the avatar menu, copy-share-code
button in Settings > Privacy, connection-status banner when Bluetooth
needs attention, relative last-seen in New Message, tap-to-retry on
failed messages, and keyboard shortcuts (⌘N new message, ⇧⌘N Nearby,
⌘F search, ⌘, Settings — Mac/iPad keyboard).

Bundle ID: `com.caspar.planechat.ios` · SwiftUI + CoreBluetooth + CryptoKit · no web views.

Implements **PlaneChat Protocol v1** (`../../docs/PROTOCOL.md`,
pinned by `../../shared/test_vectors.json`): GATT service
`706c616e-6563-4841-5400-000000000001`, 12-byte-header frames with CRC-32,
JSON envelopes (hello/welcome/chat/ack/nack/ping/pong/bye/auth/auth-result/typing),
20-byte frames until hello negotiates `maxFrame`.

## How it works

- **Discovery, both roles.** Advertises the PlaneChat service and scans
  for it at the same time (central + peripheral), so two native devices
  in range talk directly, phone-to-phone. That is the primary path:
  no ESP32, Raspberry Pi or any other hardware is required.
- **Optional 10-character private key.** Off unless you turn private mode
  on. Only a PBKDF2-HMAC-SHA256 verifier (60,000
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

## Photos/videos via AirDrop (handoff)

Chat is text-only over Bluetooth; media never travels over BLE. Tap
the photo button in a chat, pick a photo/video (PhotosPicker), then:

- **AirDrop via share sheet (recommended)** — the reliable path. The
  system share sheet (`UIActivityViewController`) is handed the
  actual file; tap AirDrop and the person inside it.
- **Run "PlaneChat AirDrop" Shortcut** — launches your shortcut via
  `shortcuts://run-shortcut?name=PlaneChat%20AirDrop`. A URL-run
  shortcut **cannot receive the file bytes**, so it will ask you to
  choose the file again. It also can't tell PlaneChat whether the
  shortcut exists or ran.

Either way a local placeholder appears in the thread ("Photo handed
off to AirDrop via share sheet/Shortcut — PlaneChat can't confirm
receipt"). It is stored only on this device, is not sent to the peer,
and is never marked delivered: AirDrop gives PlaneChat no receipt.
Cancelling the share sheet adds no placeholder; sharing to something
other than AirDrop adds none either (you'll be told). The picked item
is loaded as data and copied to a temp file first, so very large
videos use a lot of memory — prefer the share sheet and keep videos
short. The temp copy is deleted after the handoff finishes.

### Set up the "PlaneChat AirDrop" shortcut (once, in Shortcuts)

1. Open **Shortcuts**, tap **+**, and name it exactly
   **PlaneChat AirDrop** (tap the title / rename).
2. Open the shortcut's settings (ⓘ): turn on **Show in Share Sheet**,
   set **Receive** to **Files, Images and Media** (deselect the rest
   if you like), and set **If there's no input** to **Ask For** —
   this is what makes the URL-launched shortcut ask you to pick the
   photo/video, since PlaneChat can't pass it the file.
3. Add the **Share** action (search "Share"), with **Shortcut Input**
   as what it shares. There is no direct "AirDrop" action in
   Shortcuts: Share opens the share sheet, where you tap **AirDrop**
   and the person.
4. Run it once from Shortcuts to grant any prompts, then use the
   Shortcut button in PlaneChat.

Exact wording of the receive/no-input options varies by iOS version.

## Honest limits

- The private key is a convenience gate against nearby strangers,
  **not** strong crypto (and a legacy 5-digit key is only 100,000
  combinations). Captured salt+challenge+proof can be brute-forced
  offline (PBKDF2 only slows it), identity is self-asserted, and chat
  text is plaintext on the radio unless BLE link encryption is
  negotiated. Never reuse an important password or PIN.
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

## Bluetooth relay (ESP32 / Raspberry Pi, optional)

Settings (behind the avatar) has a **Bluetooth relay** section with
status, **Connect to relay** and a **Relay setup guide**: pick ESP32
or Raspberry Pi, then tick off choose → flash/install → power →
connect (reuses **Connect to relay**) → test, with a progress bar.
The guide is optional — Skip/Close leaves with no warning, and
nothing is saved, so it never nags. Power an ESP32
(`../../hardware/esp32/relay/`) or Raspberry Pi
(`../../hardware/raspberry-pi/relay/`) relay — it advertises as
**PlaneChat Relay** — and this app connects automatically; people
connected to the relay appear in Nearby (tap a person, not the
relay, which is never listed as a conversation). Mainly for web/
Bluefy users who cannot advertise; native apps need no hardware.
"Stored at relay" means the relay is holding the message, not that
it is on their phone. Messages are plaintext inside the relay.
