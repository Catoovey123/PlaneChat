# PlaneChat


**Web app:** https://planechat-catoovey123-6468s-projects.vercel.app

PlaneChat is an offline Bluetooth chat application for planes and other
places without internet access. Nearby devices exchange text messages
directly over Bluetooth Low Energy (BLE). PlaneChat requires no server,
no account, and no internet connection.

Native applications are the primary implementation. Each native app acts
as both a BLE peripheral and a BLE central, allowing two phones or
computers to discover each other and communicate directly. A web version
is also provided for browsers that support Web Bluetooth.

## Features

- Direct device-to-device text messaging over Bluetooth Low Energy
- Native applications for iOS, macOS, Android, Windows, and Linux
- Web application for Bluefy on iPhone/iPad and Chrome or Edge on
  desktop and Android
- First-open onboarding in a Liquid Glass sheet: step 1 username,
  avatar colour and optional private 10-character key (letters and
  numbers); step 2 Bluetooth
  pairing. Afterwards the main screen is clean AirDrop-style Nearby —
  pairing, profile and key controls live behind Settings
- AirDrop-style nearby discovery: people pop in as avatar circles
  over a searching radar, with name and rough signal/distance; tap
  (or click) a person to message them — no code needed unless they
  show a lock
- Apple Messages look on Android and Windows: iMessage blue/grey
  bubbles, Liquid Glass sheets and segmented chrome, minimal chrome,
  Apple spacing and colours, SF-like typography (system sans —
  Roboto on Android, Segoe UI on Windows; SF itself cannot be
  bundled)
- Store-and-forward relay through nearby native apps
- Encrypted on-device storage for chats, drafts, identity, known peers,
  and queued messages
- Automatic message queueing when a peer is out of range, with delivery
  attempted again after reconnection
- Delivery receipts that distinguish peer acknowledgement from storage at
  a relay
- Optional private mode requiring a 10-character letters-and-numbers
  key before another person can message the user (legacy 5-digit keys
  still work until rotated)
- Photo and video handoff through AirDrop on Apple platforms, Nearby
  Share on Android, and Windows sharing on Windows
- Optional ESP32 relay in a 3D-printed MagSafe case for web and Bluefy
  users
- Native quality of life: unread-count badges, conversation search
  with clear/no-results states, connection status, recent peers with
  last-seen, tap/click-to-retry on failed or queued messages,
  copy-share-code where the key is shown, and desktop keyboard
  shortcuts (new message, search, settings, retry)

## Platforms

| Platform | Implementation | Notes |
| --- | --- | --- |
| iOS | SwiftUI and CoreBluetooth | Direct phone-to-phone communication; AirDrop media handoff |
| macOS | SwiftUI and CoreBluetooth | Direct device-to-device communication; AirDrop media handoff |
| Android | Kotlin | Direct phone-to-phone communication; Nearby Share media handoff |
| Windows | C# and WinForms | Direct device-to-device communication; Windows sharing media handoff |
| Linux | Python/Tkinter + BlueZ | Direct device-to-device communication |
| Web | HTML, CSS, and JavaScript | Web Bluetooth central; connects to a native app or optional ESP32 relay |

Native applications do not require additional hardware. The web version
cannot advertise itself over Bluetooth, so it must connect to a nearby
native PlaneChat app or to the optional ESP32 relay.

## How it works

1. Each native app advertises the PlaneChat BLE service.
2. Each native app also scans for other devices advertising that service.
3. Connected devices exchange identity information using the PlaneChat
   protocol.
4. Messages are sent directly when possible.
5. If the recipient is not directly reachable, a nearby native app may
   store and forward the message.
6. Messages that cannot be sent are stored in an encrypted on-device
   queue and retried when a suitable connection becomes available.

The wire protocol is documented in
[`docs/PROTOCOL.md`](docs/PROTOCOL.md). Reference implementations and
shared test vectors are in [`shared/`](shared/README.md).

## Tutorial

### 1. Choose an installation method

PlaneChat is currently distributed as source code. No prebuilt binaries
are included in this repository.

#### iOS

Requirements:

- A Mac with Xcode
- XcodeGen

Build and test:

```sh
cd apps/ios
./scripts/build.sh
./scripts/test.sh
```

`project.yml` defines the Xcode project. `Package.swift` can also be
used to build the core and application target with Swift Package Manager
on a Mac.

See [`apps/ios/README.md`](apps/ios/README.md) for platform details.

#### macOS

Requirements:

- A Mac with the Swift toolchain

Build and test:

```sh
cd apps/mac
./scripts/build.sh
./scripts/test.sh
```

The build script assembles `PlaneChat.app` and applies an ad-hoc
signature.

See [`apps/mac/README.md`](apps/mac/README.md) for platform details.

#### Android

Requirements:

- JDK 17
- Android SDK
- Android SDK Platform 34

Build the debug APK and run unit tests:

```sh
cd apps/android
./build-apk.sh
```

The resulting APK can be installed on an Android device using Android
Studio or `adb`.

See [`apps/android/README.md`](apps/android/README.md) for platform
details.

#### Windows

Requirements:

- Windows 10 version 2004 or later, or Windows 11
- .NET 8 SDK

Build from PowerShell:

```powershell
cd apps\windows
.\build.ps1
```

Build a self-contained single-file executable:

```powershell
.\build.ps1 -SingleFile
```

Run the built-in protocol and private-key checks:

```powershell
.\build.ps1 -SelfTest
```

See [`apps/windows/README.md`](apps/windows/README.md) for platform
details.

#### Linux

Requirements: Python 3.10+, `python3-tk` for the GUI, BlueZ +
`python3-dbus` + `python3-gi` for Bluetooth (Debian/Ubuntu names).

```sh
cd apps/linux
python3 -m planechat_linux   # GUI
./build.sh                   # single-file .pyz in dist/
```

See [`apps/linux/README.md`](apps/linux/README.md) for platform
details.

#### Web

The web application is available as a single self-contained file:

[`apps/web/planechat.html`](apps/web/planechat.html)

For Web Bluetooth, the page must be served over HTTPS or from
`localhost`. A deployable copy is provided in `apps/web/deploy/`.

Run the web version locally from the repository root:

```sh
npm run serve
```

Then open:

```text
http://localhost:8000
```

Build the minified single-file release (about 91 KB, about 26 KB
gzipped), deployment drop, and checksums:

```sh
npm run build
```

Browser requirements:

- iPhone and iPad: Bluefy
- Desktop and Android: Chrome or Edge
- Safari does not support Web Bluetooth and cannot be used for PlaneChat
  messaging

See [`apps/web/README.md`](apps/web/README.md) and
[`docs/BLUEFY.md`](docs/BLUEFY.md) for details.

### 2. Set up your profile (first open)

The first time you open the Android or Windows app, a Liquid
Glass-style sheet asks who you are. There is no account and nothing
to sign up for:

1. **Username** — the name people nearby will see (for example
   `Caspar · 14A`). This is the only part of your profile sent to
   nearby devices.
2. **Avatar** — your initials are taken from your name; pick a
   colour for your circle. The colour is saved on your device and
   shown in your profile preview and Settings. Other devices show
   your initials on a colour derived from your peer id, because the
   wire protocol carries only the name.
3. **Private mode (optional)** — leave it off and anyone nearby can
   message you with no code at all. Turn it on if only people you
   give your private key to should be able to message you: type your
   own key — exactly 10 characters, letters and numbers only
   (`A-Za-z0-9`, no symbols or spaces; case doesn't matter) — or
   leave the key blank and PlaneChat generates one from `A-Z0-9` and
   shows it (with its share code) once. Write it down or share it
   face-to-face, and don't reuse an important password as your key.
4. Tap **Start chatting** (Android) or click **Start chatting**
   (Windows). Your profile is saved in the app's encrypted on-device
   storage, so you only do this once.

To change your name, avatar colour, or private mode later, open
**Settings → Edit profile…**. If you already used PlaneChat with a
custom name before profiles existed, you are not asked again; use
**Edit profile…** whenever you like.

### 3. Start a first chat

#### Native app to native app (AirDrop-style nearby)

1. Install PlaneChat on both devices.
2. Turn Bluetooth on for both devices.
3. Open PlaneChat on both devices and keep it in the foreground.
   Complete the first-open profile sheet if it appears.
4. Grant Bluetooth permissions when requested.
5. Watch the **Nearby** screen: a radar pulses while PlaneChat
   searches, and each person who comes in range pops in as an
   avatar circle with their name and a rough signal reading
   (for example `●●●○ Close · ~2 m`).
6. Tap (Android) or click (Windows) the person's circle and send a
   message. **No code is needed** — unless their circle shows 🔒,
   which means they use private mode: PlaneChat then asks for their
   private key before you can send — a 10-character key, or their
   legacy 5-digit key if they haven't rotated yet (see
   [Use private mode](#5-use-private-mode)).
7. People you have chatted with before stay under **Recent** when
   they are out of range; messages to them wait in the outbox.

The signal/distance reading comes from Bluetooth signal strength
(RSSI) and is only a rough guide — seats, bodies, and bags skew it,
which is why it is shown with `~`. It is only available for people
your device discovered directly; someone reached through a relay, or
who connected to you first, just shows as **Nearby**.

> "AirDrop-style" describes the look and flow only. Discovery and
> messaging still run over Bluetooth LE with the PlaneChat protocol;
> no Apple AirDrop is involved on Android or Windows.

Wi-Fi and mobile data may be turned off. Bluetooth must remain on, and
airline instructions for Bluetooth use must be followed.

#### Web app to native app

1. Open the native PlaneChat app on the other person's device.
2. Open the HTTPS PlaneChat web address in Bluefy, Chrome, or Edge.
3. Allow Bluetooth access when the browser requests it.
4. Select **Find nearby PlaneChat app**.
5. Choose the native app from the browser's device picker.
6. Wait for the connection confirmation.
7. Select a nearby passenger and send a message.

Two devices running only the web version cannot discover each other
because a web page cannot advertise over Bluetooth.

### 4. Understand message status

PlaneChat reports the state of each message:

- **Queued:** the message is stored encrypted on the sending device and
  has not yet been transmitted successfully.
- **Stored at relay:** a nearby native app or relay has accepted the
  message for forwarding, but the recipient's device has not acknowledged
  it.
- **Delivered:** the recipient's device has acknowledged the message.
- **Private-mode rejected:** the recipient requires a private key and
  the sender did not provide a valid proof.

A message stored at a relay is not reported as delivered.

### 5. Use private mode

Private mode prevents other PlaneChat users from messaging an account
unless they know its private key. New keys are exactly 10 characters,
letters and numbers only (`A-Za-z0-9`, no symbols or spaces). Keys are
case-insensitive: PlaneChat normalises them to uppercase, so
`a1b2c3d4e5` and `A1B2C3D4E5` are the same key. Keys PlaneChat
generates use `A-Z0-9`.

Older PlaneChat versions used 5-digit keys. An existing legacy
5-digit gate keeps working, and you can still enter someone's old
5-digit key (or an old share code containing one) to message them or
use their relay. But setting or rotating your own key now requires a
new 10-character key — rotate to upgrade.

#### Enable private mode

Either turn it on in the first-open profile sheet, or later:

1. Open **Settings → Edit profile…** (or the **Require my key**
   toggle).
2. Enable **Private mode — require my key**.
3. Type a 10-character letters-and-numbers key (no symbols or
   spaces; case doesn't matter), or leave it blank to generate one
   (shown once, with its share code). Don't reuse an important
   password. When editing, leaving it blank keeps your current key —
   including a legacy 5-digit key, which keeps working until you
   rotate it to a new 10-character key.
4. Share the key or share code in person with the people who are allowed
   to send messages.

With private mode off, anyone nearby can tap your avatar circle and
message you with no code. With it on, your circle shows 🔒 and
PlaneChat asks them for the key first.

The share-code format is:

```text
PLANECHAT1:<peerId>:<10-char-key>
```

The share code contains the key (normalised to uppercase) and must be
treated as private information. Old share codes containing a legacy
5-digit key are still accepted when entered, until that person
rotates.

#### Message a person using private mode

1. Obtain the person's private key or complete share code — a new
   10-character key, or their legacy 5-digit key if they haven't
   rotated yet.
2. Enter it in PlaneChat when prompted (case doesn't matter for
   10-character keys), or save it under private-mode settings.
3. Send the message normally.

The key itself is not transmitted. PlaneChat stores a verifier and sends
a cryptographic proof for each message. Five incorrect attempts trigger
a 60-second cooldown.

#### Rotate the key

Change the key in settings to invalidate the previous key. Rotating
requires a new 10-character letters-and-numbers key — this is also how
you upgrade a legacy 5-digit key. Existing share codes containing the
old key will no longer work. Share the new code only with people who
should retain access.

Private mode is an access gate against nearby strangers, not a
substitute for strong encryption or identity verification. A random
10-character key has 36^10 ≈ 3.7e15 possible combinations (36, not 62,
because keys are case-insensitive and normalised to uppercase), but a
key you choose yourself can be far more predictable — let PlaneChat
generate one, and don't reuse an important password. A legacy 5-digit
key has only 100,000 combinations, so rotate it when you can. Message
text is still plaintext over Bluetooth and inside any relay (see
[Limitations and security](#limitations-and-security)).

### 6. Send a photo or video

PlaneChat text messages travel over Bluetooth. Photos and videos are
transferred using the operating system's nearby-sharing system because
Bluetooth Low Energy is not suitable for large media files.

#### iPhone, iPad, and Mac

1. Open a conversation.
2. Select the attachment button.
3. Choose a photo or video.
4. Select **Share sheet (AirDrop)** and choose the recipient in AirDrop,
   or select **AirDrop via Shortcut** if the PlaneChat AirDrop Shortcut
   has been configured.

The share-sheet method transfers the selected file directly. The
Shortcut method starts a Shortcut named **PlaneChat AirDrop**. Because a
Shortcut URL cannot carry the selected file, the Shortcut asks the user
to select the photo or video again.

One-time Shortcut setup is documented in
[`docs/AIRDROP.md`](docs/AIRDROP.md).

#### Android

1. Open a conversation.
2. Select the attachment button.
3. Choose a photo or video.
4. Select **Nearby Share / share sheet** and choose the recipient or
   application.

Android does not support AirDrop.

#### Windows

1. Open a conversation.
2. Select **Attach**.
3. Choose a photo or video.
4. In File Explorer, use **Share > Nearby sharing** and choose the
   recipient.

Windows does not support AirDrop.

PlaneChat records a local placeholder after a media handoff. It cannot
confirm that the recipient accepted the file.

### 7. Use an optional hardware relay (ESP32 or Raspberry Pi)

Hardware relays are optional for native/Linux apps (their setup
guide can be skipped with no warning — phone-to-phone works).
On the web they are effectively required unless a nearby native
app relays: web onboarding step 2 is an interactive ESP32/Pi
setup checklist (choose, flash/install, power, connect, test),
and skipping it warns that two Bluefy/web phones can't see each
other and needs explicit confirmation. One relay acts as a Bluetooth peripheral for nearby web and
Bluefy users, useful when no participant is running a native
PlaneChat app that can relay web traffic. Full index:
[`hardware/README.md`](hardware/README.md); consolidated parts lists:
[`hardware/BOM.md`](hardware/BOM.md).

#### ESP32

1. Flash the firmware in
   [`hardware/esp32/relay/`](hardware/esp32/relay/README.md).
2. Power the ESP32 from its internal battery (merged battery + USB-C
   design; charge and flash over USB-C — see below).
3. Open PlaneChat in Bluefy, Chrome, or Edge.
4. Select **Settings → Bluetooth relay → Connect to relay** (or
   **Find nearby PlaneChat app**).
5. Choose **PlaneChat Relay** from the device picker.

| ESP32 case | Folder | Power versions |
| --- | --- | --- |
| MagSafe | [`hardware/esp32/cases/magsafe/`](hardware/esp32/cases/magsafe/README.md) | Battery + USB-C (one merged design) |
| Plain (non-MagSafe) | [`hardware/esp32/cases/plain/`](hardware/esp32/cases/plain/README.md) | Battery + USB-C (one merged design) |
| MacBook Pro 2020 shell | [`hardware/esp32/cases/macbook-pro-2020-shell/`](hardware/esp32/cases/macbook-pro-2020-shell/README.md) | Battery + USB-C (one merged design) |

The MagSafe case includes a recessed pocket for a standard 56 mm
MagSafe ring with glue channels and retention lips, an
alignment-magnet slot, USB-C cutout, ventilation slots, antenna
clearance with an optional antenna housing channel, printable STL
files and parametric OpenSCAD source. Print the battery
`shell.stl` and `lid.stl` for the merged design;
assembly/exploded STLs are for viewing only. The MagSafe ring only sticks the case to the phone; it does
not charge from the phone. One merged battery + USB-C basket per
case, shipping excluded (MagSafe A$25.01, plain A$21.48, MacBook
shell A$21.98): [`hardware/esp32/BOM.md`](hardware/esp32/BOM.md),
[`hardware/esp32/BOM-detailed.md`](hardware/esp32/BOM-detailed.md)
and direct product links in
[`hardware/esp32/PRODUCTS.md`](hardware/esp32/PRODUCTS.md).

#### Raspberry Pi

1. Install the relay service from
   [`hardware/raspberry-pi/relay/`](hardware/raspberry-pi/relay/README.md) (BlueZ Python,
   systemd unit, optional relay key).
2. Power the Pi (Zero 2 W: UPS HAT battery plus official micro-USB
   5.1 V/2.5 A supply; Pi 4/5: official USB-C supply).
3. Open PlaneChat in Bluefy, Chrome, or Edge.
4. Select **Settings → Bluetooth relay → Connect to relay**.
5. Choose the Pi relay from the device picker.

| Raspberry Pi case | Folder | Board |
| --- | --- | --- |
| Pi Zero MagSafe | [`hardware/raspberry-pi/cases/zero-magsafe/`](hardware/raspberry-pi/cases/zero-magsafe/README.md) | Pi Zero 2 W, 56 mm MagSafe ring pocket |
| Pi Zero plain | [`hardware/raspberry-pi/cases/zero-plain/`](hardware/raspberry-pi/cases/zero-plain/README.md) | Pi Zero 2 W, slim case |
| Pi PC/desktop | [`hardware/raspberry-pi/cases/pc/`](hardware/raspberry-pi/cases/pc/README.md) | Pi 4/5, fan mount, screw lid |

One basket per case, shipping excluded (Pi Zero MagSafe A$151.51,
Pi Zero plain A$147.98, Pi PC A$231.90 with Pi 4 4 GB / A$263.79
with Pi 5 4 GB; buy the Pi, microSD and UPS from an official AU
reseller, AliExpress only for accessories):
[`hardware/raspberry-pi/BOM.md`](hardware/raspberry-pi/BOM.md) and
direct product links in
[`hardware/raspberry-pi/PRODUCTS.md`](hardware/raspberry-pi/PRODUCTS.md).

## Development

### Repository structure

```text
apps/
  android/    Native Android application
  ios/        Native iOS application
  mac/        Native macOS application
  web/        Web application source, single-file build, and deploy drop
  windows/    Native Windows application
docs/         Protocol, Bluefy, AirDrop, security, building, and CI docs
hardware/     Optional ESP32/Pi relays and case family (see hardware/README.md)
shared/       Reference protocol implementations and test vectors
tests/        JavaScript, Python, and C++ tests
```

Generated files in `apps/web/deploy/` and
`apps/web/planechat.html` should not be edited directly. Edit the web
source in `apps/web/` and run the build command.

### Tests

Run JavaScript syntax checks:

```sh
npm run check
```

Run JavaScript and Python tests:

```sh
npm test
```

Run the C++ protocol test:

```sh
npm run test:cpp
```

Bluetooth behaviour is tested against a mock GATT peripheral using the
PlaneChat protocol. Physical phone-to-phone testing requires two devices
running the native applications.

### Continuous integration

CI templates are provided in [`docs/ci/`](docs/ci/README.md). They are
not active by default. To enable the GitHub Actions template:

```sh
mkdir -p .github/workflows
cp docs/ci/github-actions.yml.example .github/workflows/ci.yml
```

## Troubleshooting

### No nearby passengers appear

- Complete the first-open profile sheet — searching starts after it.
- Confirm Bluetooth is enabled on both devices.
- Keep PlaneChat open in the foreground.
- Grant Bluetooth scanning, advertising, and connection permissions.
- Move the devices closer together.
- Confirm that both devices are running PlaneChat.
- For the web version, confirm that a native app or ESP32 relay is
  nearby and advertising.

### The web version reports that Web Bluetooth is unavailable

- On iPhone or iPad, open the page in Bluefy rather than Safari.
- On desktop or Android, use Chrome or Edge.
- Serve the page over HTTPS or `localhost`.
- Confirm that Bluetooth is enabled.

### A private-mode message is rejected

- Confirm that the key is correct: new keys are exactly 10 letters
  and/or numbers with no symbols or spaces (case doesn't matter); a
  legacy 5-digit key only works if the recipient hasn't rotated yet.
- Ask whether the recipient has rotated the key — old keys and old
  share codes stop working after rotation.
- Wait for the cooldown to finish after repeated incorrect attempts.
- Enter the complete share code if the peer identifier does not match.

### Messages remain queued

- Keep PlaneChat in the foreground.
- Move within Bluetooth range of the recipient, a native relay app, or
  the ESP32 relay.
- Reconnect through the device picker if the browser does not restore
  the connection automatically.
- Confirm that the recipient's app is open.

### AirDrop does not appear

- Confirm Wi-Fi and Bluetooth are enabled.
- Keep both devices awake and nearby.
- Check the recipient's AirDrop receiving setting.
- Use the share-sheet method if the Shortcut method does not start.
- Confirm that the Shortcut is named exactly **PlaneChat AirDrop**.

### Data disappears after browser storage is cleared

Web chats, queued messages, identity information, and encryption keys are
stored in browser storage. Clearing site data deletes the encrypted data
and its key. PlaneChat has no server copy from which the data can be
restored.

## Limitations and security

PlaneChat is designed for nearby, casual communication. It is not a
replacement for a secure messaging application.

- Identity is self-asserted. A nearby user can claim another name or
  peer identifier. Avatar initials come from the claimed name and the
  circle colour other devices show is derived from the peer id; your
  chosen avatar colour is stored only on your own device.
- Nearby signal/distance is a rough Bluetooth RSSI estimate, not a
  measurement, and is unavailable for relayed or inbound peers.
- Messages are not end-to-end encrypted over Bluetooth.
- A relay can read messages that it forwards.
- Bluetooth metadata, including names, peer identifiers, timing, and
  message sizes, may be visible to nearby scanners.
- Private mode uses a 10-character letters-and-numbers key (legacy
  5-digit keys still work until rotated) and is a convenience gate,
  not strong authentication. Don't reuse an important password as
  your key.
- The web version is a Bluetooth central only and cannot advertise.
- iOS may suspend the web version when it is not in the foreground.
- Native applications must remain open for reliable discovery and
  relaying.
- Media handoff receipt cannot be confirmed by PlaneChat.
- The ESP32 firmware and MagSafe case are prototypes and have not been
  validated as a finished hardware product.

Local application data is encrypted at rest. The security model is
documented in [`docs/SECURITY.md`](docs/SECURITY.md).

## Documentation

- [Protocol](docs/PROTOCOL.md)
- [Building, testing, deploying, and CI](docs/BUILDING.md)
- [Bluefy instructions](docs/BLUEFY.md)
- [AirDrop Shortcut setup](docs/AIRDROP.md)
- [Security model](docs/SECURITY.md)
- [iOS application](apps/ios/README.md)
- [macOS application](apps/mac/README.md)
- [Android application](apps/android/README.md)
- [Windows application](apps/windows/README.md)
- [Linux application](apps/linux/README.md)
- [Web application](apps/web/README.md)
- [ESP32 relay](hardware/esp32/relay/README.md)
- [Hardware overview](hardware/README.md)
- [MagSafe ESP32 case](hardware/esp32/cases/magsafe/README.md)
- [ESP32 plain case](hardware/esp32/cases/plain/README.md)
- [Pi relay](hardware/raspberry-pi/relay/README.md)
- [Pi Zero MagSafe case](hardware/raspberry-pi/cases/zero-magsafe/README.md)
- [Pi Zero plain case](hardware/raspberry-pi/cases/zero-plain/README.md)
- [Pi PC case](hardware/raspberry-pi/cases/pc/README.md)
- [MacBook Pro 2020 shell](hardware/esp32/cases/macbook-pro-2020-shell/README.md)

## Licence

PlaneChat is licensed under the MIT Licence. See [`LICENSE`](LICENSE).
