# PlaneChat for Android

Native Kotlin app (`com.caspar.planechat`) for chatting with nearby
passengers over Bluetooth LE — no internet, no account. Native
phone-to-phone BLE (peripheral + central) is the primary path: no
ESP32, Raspberry Pi or any other hardware is required. Zero
HTML/WebView, no Compose/AppCompat; views built in code. Sleek
minimal UI: nearby passengers, conversation, outbox, settings,
private mode.

Quality of life: unread-count badge beside Messages, search with a
clear button, connection status under the conversation list, relative
last-seen for recent people, tap-to-retry on failed/queued messages
(plus Outbox > Retry now), and copy-share-code where the key is shown
once (onboarding/key dialogs — Settings stores only a verifier).

## How it works

- **Host role:** `BluetoothLeAdvertiser` + `BluetoothGattServer`
  (uplink write, outbox notify). **Guest role:**
  `BluetoothLeScanner` filtered on the PlaneChat service UUID +
  `connectGatt`. Both run at once (toggleable), hosts pass messages
  on and hold them for absent passengers.
- **First-open onboarding (2 steps):** a Liquid Glass-style sheet
  first asks for your username, avatar initials/colour, and optional
  private mode (type a 10-character key — letters/numbers, case
  doesn't matter — or leave blank to generate one —
  a generated key/share code is shown once in step 2), then a
  pairing/Bluetooth step: there is no pairing code, nearby devices
  connect automatically, and **Allow Bluetooth & connect** is what
  requests the Android Bluetooth permissions (not requested at
  launch over step 1) and starts scanning/advertising. Finishing
  lands on the pure Messages list + thread;
  profile, Bluetooth/pairing and private-key controls live behind
  the ⚙ gear (Settings) from then on. Username/profile are saved in
  the encrypted on-device cache, survive restart, and editing them
  in Settings → Edit profile… re-hellos so nearby devices see the
  new name straight away. Existing users are not nagged; an
  interruption between steps resumes at step 2. Only the name is
  broadcast — your chosen colour stays on this device, and peers'
  circle colours are derived deterministically from their peer id
  (same palette/initials/hash on Android and Windows).
- **Main UI is pure Messages** (list with search/unread/times + thread with timestamps, Delivered, typing; light/dark). Pairing, account, privacy, Nearby and outbox live behind the avatar menu / Settings; compose opens Nearby.
- **Nearby (AirDrop-style, behind the avatar):** searching radar with your avatar in
  the middle; people pop in as avatar circles with name and rough
  signal/distance from BLE RSSI (`●●●○ Close · ~2 m`, always `~` —
  seats/bodies skew it). Tap a circle to message: no code needed
  unless they show 🔒, then their key is asked for first and
  sending stays gated. Signal is only known for peers this device
  discovered by scanning; relayed/inbound peers show just "Nearby".
  Recent chats stay listed below when out of range. This is the
  AirDrop look/flow only — transport is still PlaneChat BLE, not
  Apple AirDrop.
- **Look:** Apple Messages vibe — iMessage blue/grey rounded
  bubbles, Liquid Glass sheets/segmented chrome, minimal chrome,
  Apple spacing/colours, SF-like type via the system sans (SF itself
  cannot be bundled). Motion: springy overshoot sheet/nearby entrances,
  pulsing typing dots, smooth-scroll to the latest message.
- **Discovery:** passengers appear only when they announce nearby.
  No sample people or chats; first run is an empty state. Runtime
  permissions (scan/advertise/connect on Android 12+, location on
  older) are requested in onboarding step 2, or at launch for
  returning users.
- **Outbox:** messages with nobody in range wait and flush when
  someone appears. "Held by host" = stored by a nearby device, not
  delivered yet.
- **Encrypted storage:** state JSON in `filesDir/state.enc`,
  AES-256-GCM with an Android Keystore key. `allowBackup=false`.
- **Private mode:** "Require my key" toggle in Settings — others need
  your 10-character key (exactly 10 letters/numbers, case doesn't
  matter, no symbols or spaces) to message you, proven without
  sending it
  (PBKDF2 verifier + SHA-256 proof per docs/PROTOCOL.md; ACK 3 /
  auth-result on failure, 5 failures → 60 s cooldown). Set/rotate
  in Settings, share code `PLANECHAT1:<peerId>:<key>` face-to-face.
  To message a private passenger, enter their key/share code once
  (a peer's old 5-digit key/share code is still accepted there, and
  an existing stored legacy verifier keeps working — but setting/
  rotating your own key or onboarding requires the new format);
  only a verifier is cached in encrypted storage.

## Photos/videos: Nearby Share / share sheet (not AirDrop)

Chat is text-only over Bluetooth; media never travels over BLE, and
Android has no AirDrop. Tap 📎 in a chat, pick a photo/video
(`ACTION_OPEN_DOCUMENT`, images/videos only), confirm, and PlaneChat
hands the actual file to the Android share sheet (`ACTION_SEND` with
a read-permission grant), labelled **"Nearby Share / share sheet
(not AirDrop)"**. Nearby Share (Quick Share) appears there only if
the device/Android version supports it — otherwise pick another app
in the sheet. A local placeholder appears in the thread ("Photo
handed off to Nearby Share / share sheet (not AirDrop) — PlaneChat
can't confirm receipt"); it is stored only on this phone, is not
sent to the peer, and is never marked delivered. It is recorded when
the share sheet opens, so cancelling the sheet still leaves the note
(handed to the sheet is all PlaneChat knows). Some Android versions
don't show the chooser title.

## Protocol

PlaneChat protocol v1 per `../../../docs/PROTOCOL.md`,
one alignment file:
`app/src/main/java/com/caspar/planechat/protocol/PlaneChatProtocol.kt`
(Windows mirror: `../../windows/Protocol/PlaneChatProtocol.cs`).
Keep both mirrors byte-identical to the doc + vectors.

- Service `706c616e-6563-4841-5400-000000000001`, inbox `…0002`,
  outbox `…0003`.
- Frame: magic `0x50`, version/type, flags, messageId, seq/total,
  JSON envelope chunk, CRC-32 trailer (see docs/PROTOCOL.md).
- hello/welcome (+directory), chat, ack, nack, ping/pong, bye,
  auth/auth-result/typing; stop-and-wait, 4 s timeout, ≤3 retries, dedupe,
  hops ≤4, store-and-forward 100/peer for 1 h.

## Honest limits

- **Uncompiled here:** written on Linux, no Android SDK/gradle
  wrapper jar vendored. Build with Android Studio or system gradle
  and verify BLE on real hardware (advertising support varies).
- Background hosting is best-effort without a foreground service —
  keep PlaneChat open in the cabin. (A `connectedDevice` foreground
  service is the known next step, deliberately not half-added.)
- Bluetooth traffic is **plaintext**, identities self-asserted.
  Private mode is a privacy screen (a legacy 5-digit key is only
  100k combos), not encryption or proof of identity.

## Build

Needs JDK 17 + Android SDK (compileSdk 34, minSdk 26).

```sh
./build-apk.sh        # assembleDebug + unit tests -> app-debug.apk
# or: gradle :app:assembleDebug :app:testDebugUnitTest
```

Unit tests (`PlaneChatProtocolTest`) assert the same packet vectors
as Windows `PlaneChat.exe --selftest`.

## Layout

```
app/src/main/java/com/caspar/planechat/
  MainActivity.kt        sleek minimal native UI + private gate dialogs
  PrivateKeyGate.kt      private key hash / lockout
  media/MediaHandoff.kt  photo/video share-sheet handoff (not AirDrop)
  model/Models.kt        passengers, messages, outbox, state JSON
  protocol/PlaneChatProtocol.kt  <- wire constants + codec (align here)
  protocol/MeshRouter.kt hello/directory / relay / store-and-forward
  ble/NearbyBle.kt       advertiser+GATT server, scanner+GATT client
  storage/EncryptedStore.kt      Keystore AES-GCM
app/src/test/.../PlaneChatProtocolTest.kt
build-apk.sh / build-apk.ps1
```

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
