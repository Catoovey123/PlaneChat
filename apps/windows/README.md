# PlaneChat for Windows

Native C# WinForms app for chatting with nearby passengers over
Bluetooth LE — no internet, no account. Native device-to-device BLE
(peripheral + central) is the primary path: no ESP32, Raspberry Pi
or any other hardware is required. Zero HTML/WebView, zero NuGet
packages. Sleek minimal UI: nearby passengers, conversation, outbox,
settings, private mode.

Quality of life: unread count in the title/Messages heading, search
clear button, connection status under the conversation list, Recent
peers with last-seen in Nearby, click-to-retry on failed/queued
messages (plus Outbox > Retry now), copy-share-code where the key is
shown once, and shortcuts (Ctrl+N Nearby, Ctrl+F search, Ctrl+,
Settings, Ctrl+R retry, Esc clears search/goes back).

## How it works

- **Host role:** advertises the PlaneChat BLE service and accepts
  guests (`GattServiceProvider`). **Guest role:** scans for that
  service and connects (`BluetoothLEAdvertisementWatcher`). Both run
  at once (toggleable in Settings), so two laptops/phones find each
  other either way, and hosts pass messages on / hold them for absent
  passengers.
- **First-open onboarding (2 steps):** a Liquid Glass-style sheet
  first asks for your username, avatar initials/colour, and optional
  private mode (type a 10-character key — letters/numbers, case
  doesn't matter — or leave blank to generate one —
  a generated key/share code is shown once in step 2), then a
  pairing/Bluetooth step: there is no pairing code (and no Windows
  per-app Bluetooth permission prompt), nearby devices connect
  automatically, and **Turn on Bluetooth & connect** starts
  scanning/advertising, with a button to Windows Bluetooth settings
  if Bluetooth is off. Finishing lands on clean AirDrop-style
  the pure Messages list + thread; profile, Bluetooth/pairing and
  private-key controls live behind the ⚙ Settings button from then
  on. Username/profile are saved in the encrypted on-device cache,
  survive restart, and editing them in Settings → Edit profile…
  re-hellos so nearby devices see the new name straight away.
  Existing users are not nagged; an interruption between steps
  resumes at step 2. Only the name is broadcast — your chosen colour
  stays on this PC, and peers' circle colours are derived
  deterministically from their peer id (same palette/initials/hash
  on Android and Windows).
- **Main UI is pure Messages** (list with search/unread/times + thread with timestamps, Delivered, typing; light/dark). Pairing, account, privacy, Nearby and outbox live behind the avatar menu / Settings; compose opens Nearby.
- **Nearby (AirDrop-style, behind the avatar):** searching radar with your avatar in
  the middle; people pop in as avatar circles with name and rough
  signal/distance from BLE RSSI (`●●●○ Close · ~2 m`, always `~` —
  seats/bodies skew it). Click a circle to message: no code needed
  unless they show 🔒, then their key is asked for first and
  sending stays gated. Signal is only known for peers this PC
  discovered by scanning; relayed/inbound peers show just "Nearby".
  Recent chats stay listed below when out of range. This is the
  AirDrop look/flow only — transport is still PlaneChat BLE, not
  Apple AirDrop.
- **Look:** Apple Messages vibe — iMessage blue/grey rounded
  bubbles, Liquid Glass-style sheets/segmented chrome (WinForms has
  no real backdrop blur), minimal chrome, Apple spacing/colours,
  SF-like type via Segoe UI (SF itself cannot be bundled). Motion:
  eased glass fade-in sheets and eased mouse-wheel scrolling in the
  thread and Nearby panels.
- **Discovery:** passengers appear only when they announce nearby.
  There are no sample people or chats; first run is an empty state.
- **Outbox:** messages with nobody in range to carry them wait in the
  outbox and flush when someone appears. "Held by host" means a nearby
  device stored it — explicitly not delivered yet.
- **Encrypted storage:** chats/outbox/key-hashes in
  `%LocalAppData%\PlaneChat\state.enc`, AES-256-GCM with a random data
  key wrapped by Windows DPAPI (current user). Copying the folder to
  another user/PC won't decrypt it.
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

## Photos/videos: Windows Share / nearby sharing (not AirDrop)

Chat is text-only over Bluetooth; media never travels over BLE, and
Windows has no AirDrop. Click **Attach** in a chat and pick a
photo/video. `DataTransferManager` from WinForms needs HWND COM
interop (`IDataTransferManagerInterop`) that is unverified in this
uncompiled-on-Linux codebase, so instead of faking a share sheet,
PlaneChat opens Explorer with the file selected and tells you the
rest honestly: right-click it (Windows 11: the Share button) >
**Share > Nearby sharing**, then pick the person. Nearby sharing
must be enabled in Settings > System > Nearby sharing, and the
other device must support it. A local placeholder appears in the
thread ("Photo handed off to Windows Share / nearby sharing via
Explorer (not AirDrop) — PlaneChat can't confirm receipt"); it is
stored only on this PC, is not sent to the peer, and is never marked
delivered.

## Protocol

PlaneChat protocol v1 per `../../docs/PROTOCOL.md`,
defined in one alignment file:
`Protocol/PlaneChatProtocol.cs` (Android mirror:
`../android/.../protocol/PlaneChatProtocol.kt`). Keep both mirrors byte-identical to the doc + vectors.

- Service `706c616e-6563-4841-5400-000000000001`, inbox `…0002`
  (write), outbox `…0003` (notify).
- Frame: magic `0x50`, version/type, flags, messageId, seq/total,
  JSON envelope chunk, CRC-32 trailer (see docs/PROTOCOL.md).
- hello/welcome (+directory), chat, ack (accepted / malformed /
  stored-at-relay / private-rejected), nack, ping/pong, bye,
  auth/auth-result/typing. Stop-and-wait, 4 s timeout, ≤3 retries, dedupe,
  hops ≤4, store-and-forward 100/peer for 1 h.

## Honest limits

- **Uncompiled here:** written on Linux; build on Windows to verify.
  WinRT BLE calls (especially outbox notify targeting and guest MTU)
  need on-hardware checks — see comments in `Ble/NearbyBle.cs`.
- Bluetooth traffic is **plaintext** and identities are self-asserted;
  anyone in range can read or impersonate. Private mode is a privacy
  screen for this app (a legacy 5-digit key is only 100k combos),
  not encryption.
- Hosting needs a BLE adapter/driver with GATT-server support; if
  unavailable the status line says so and guest mode still works.

## Build

Needs .NET 8 SDK on Windows 10 2004+ / Windows 11.

```powershell
.\build.ps1              # publish\PlaneChat.exe (framework-dependent)
.\build.ps1 -SingleFile  # self-contained single PlaneChat.exe
.\build.ps1 -SelfTest    # protocol vectors + private-gate checks
```

Or directly: `dotnet publish PlaneChat.csproj -c Release -o publish`,
then `publish\PlaneChat.exe --selftest`.

## Layout

```
PlaneChat.csproj  Program.cs (--selftest)  MainForm.cs  Models.cs
ProfileUi.cs (profile sheet, radar, avatar cells, iMessage bubbles)
PrivateKeyGate.cs  MediaHandoff.cs (photo/video share handoff, not AirDrop)
Protocol/PlaneChatProtocol.cs   <- wire constants + codec (align here)
Protocol/MeshRouter.cs          hello/directory / relay / store-and-forward
Ble/NearbyBle.cs                host advertise + guest discovery (WinRT)
Storage/EncryptedStore.cs       AES-GCM + DPAPI
build.ps1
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
