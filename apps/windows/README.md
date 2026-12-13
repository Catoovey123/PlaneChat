# PlaneChat for Windows

Native C# WinForms app for chatting with nearby passengers over
Bluetooth LE — no internet, no account. Zero HTML/WebView, zero NuGet
packages. Sleek minimal UI: nearby passengers, conversation, outbox,
settings, private mode.

## How it works

- **Host role:** advertises the PlaneChat BLE service and accepts
  guests (`GattServiceProvider`). **Guest role:** scans for that
  service and connects (`BluetoothLEAdvertisementWatcher`). Both run
  at once (toggleable in Settings), so two laptops/phones find each
  other either way, and hosts pass messages on / hold them for absent
  passengers.
- **Discovery:** passengers appear only when they announce nearby.
  There are no sample people or chats; first run is an empty state.
- **Outbox:** messages with nobody in range to carry them wait in the
  outbox and flush when someone appears. "Held by host" means a nearby
  device stored it — explicitly not delivered yet.
- **Encrypted storage:** chats/outbox/key-hashes in
  `%LocalAppData%\PlaneChat\state.enc`, AES-256-GCM with a random data
  key wrapped by Windows DPAPI (current user). Copying the folder to
  another user/PC won't decrypt it.
- **Private mode:** "Require my key" toggle — others need your
  5-digit key to message you, proven without sending it
  (PBKDF2 verifier + SHA-256 proof per docs/PROTOCOL.md; ACK 3 /
  auth-result on failure, 5 failures → 60 s cooldown). Set/rotate
  in Settings, share code `PLANECHAT1:<peerId>:<key>` face-to-face.
  To message a private passenger, enter their key/share code once;
  only a verifier is cached in encrypted storage.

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
  auth/auth-result. Stop-and-wait, 4 s timeout, ≤3 retries, dedupe,
  hops ≤4, store-and-forward 100/peer for 1 h.

## Honest limits

- **Uncompiled here:** written on Linux; build on Windows to verify.
  WinRT BLE calls (especially outbox notify targeting and guest MTU)
  need on-hardware checks — see comments in `Ble/NearbyBle.cs`.
- Bluetooth traffic is **plaintext** and identities are self-asserted;
  anyone in range can read or impersonate. Private mode is a privacy
  screen for this app (5 digits = 100k combos), not encryption.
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
PrivateKeyGate.cs
Protocol/PlaneChatProtocol.cs   <- wire constants + codec (align here)
Protocol/MeshRouter.cs          hello/directory / relay / store-and-forward
Ble/NearbyBle.cs                host advertise + guest discovery (WinRT)
Storage/EncryptedStore.cs       AES-GCM + DPAPI
build.ps1
```
