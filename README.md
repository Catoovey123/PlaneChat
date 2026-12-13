# PlaneChat

Offline Bluetooth chat for planes and anywhere without internet.
No server, no accounts, no extra hardware needed. Native apps chat
phone-to-phone over BLE (peripheral + central at once), queue
encrypted when out of range, flush on reconnect.

- **Native apps (primary)** — [`apps/ios`](apps/ios/README.md),
  [`apps/mac`](apps/mac/README.md),
  [`apps/android`](apps/android/README.md),
  [`apps/windows`](apps/windows/README.md): each advertises and
  scans at the same time, so two phones/computers talk directly.
  A native app can also relay for a web page (below).
- **Web app (secondary)** — [`apps/web/planechat.html`](apps/web/planechat.html)
  is the whole app in one file (no external requests). Host it over
  https and open in **Bluefy** on iPhone/iPad or Chrome/Edge on
  desktop/Android. Source in [`apps/web/`](apps/web/README.md);
  [`web/`](web/) is a synced mirror. PWA + Vercel deploy drop
  included.
- **Protocol** — [`docs/PROTOCOL.md`](docs/PROTOCOL.md) is the
  contract every implementation (native apps in `apps/`, web)
  must match. Reference codecs in [`shared/`](shared/README.md).
  Optional: one ESP32 relay in a MagSafe case ([`hardware/`](hardware/magsafe-esp32/README.md)) can serve web/Bluefy users; native apps need no hardware.

## Honest limits first

- A web page is a BLE **central only**: it connects out, it cannot
  advertise. Two phones running only the web app cannot see each
  other — the web page connects to a nearby **native PlaneChat
  app** (peripheral), which can relay to other nearby devices.
  Native-to-native is direct phone-to-phone where the OS allows.
- iOS Safari has **no Web Bluetooth**. On iPhone/iPad use Bluefy
  ([docs/BLUEFY.md](docs/BLUEFY.md)).
- Keep the page in the foreground; iOS suspends background pages.
  Queued messages are encrypted on-device and flush on reconnect.
- Identity is self-asserted; messages are not end-to-end encrypted
  over the air; a relay sees plaintext. Private mode (below) is a
  gate, not encryption. [docs/SECURITY.md](docs/SECURITY.md).

## Private mode

Turn on **Private mode** and people need your **5-digit key** to
message you. Share the code (`PLANECHAT1:<peerId>:<key>` — also the
exact text a QR code should encode), rotate the key any time, wrong
keys are rate-limited with a cooldown. The key is never sent:
senders prove knowledge via PBKDF2 + challenge proof
([protocol](docs/PROTOCOL.md#private-mode-5-digit-key-gate)).

Honest limit: 5 digits is a convenience gate against random nearby
strangers, not strong crypto.

## Photos & videos: AirDrop handoff

Tap **＋**, choose a photo/video: on iPhone/iPad/Mac PlaneChat
runs your **“PlaneChat AirDrop” Shortcut**
(`shortcuts://run-shortcut?name=PlaneChat%20AirDrop`) or opens
the share sheet with the exact file for AirDrop; Android/Windows
use Nearby Share / share sheet (not AirDrop, labelled as such).
An in-chat placeholder notes the handoff — PlaneChat can't
confirm receipt. One-time Shortcut setup:
[docs/AIRDROP.md](docs/AIRDROP.md).

## Nearby discovery

Tap **Find nearby PlaneChat app** and pick from the browser's
service-filtered device list. Once connected to a relay, other
phones connected to it appear via its directory. Previously paired
devices get a reconnect shortcut where the browser supports it
(Chrome does; Bluefy may not). A web page cannot scan silently —
discovery always goes through the picker.

## Quick start

1. Both people open the native PlaneChat app nearby — they
   discover each other and chat phone-to-phone. Wi-Fi/data can
   be off (Bluetooth on, app in foreground).
2. Web instead? Host `apps/web/planechat.html` over https (or
   deploy `apps/web/deploy/` to Vercel), open in Bluefy/Chrome,
   tap **Find nearby PlaneChat app** and pick the other person's
   native app. "Stored at relay" means their phone hasn't acked
   yet — the receipt says so honestly.

```sh
npm run build          # single file + deploy drop + web/ mirror
npm run serve          # local dev at http://localhost:8000
npm test               # JS + Python
npm run test:cpp       # C++ codec host test
```

## Layout

```
apps/ios|mac|android|windows/   native apps (primary, phone-to-phone)
apps/web/     web app source + planechat.html + deploy/ (secondary)
web/          synced mirror of apps/web
shared/       protocol codecs (JS/Python/C++) + test vectors
docs/         PROTOCOL · BLUEFY · AIRDROP · SECURITY · BUILDING · ci/
hardware/     optional ESP32 relay + MagSafe case (web/Bluefy option)
tests/        JS + Python + C++ tests
```

## MagSafe ESP32 case (optional, for web/Bluefy)

One ESP32 in a 3D-printed MagSafe case can relay for web/Bluefy users;
native apps need no hardware. Dedicated recessed pocket for a standard
**56 mm MagSafe ring** (glue channels, retention lips, alignment slot),
antenna housing in the lid.

- Print: [`hardware/magsafe-esp32/shell.stl`](hardware/magsafe-esp32/shell.stl)
  + [`lid.stl`](hardware/magsafe-esp32/lid.stl)
- Source/instructions: [`hardware/magsafe-esp32/`](hardware/magsafe-esp32/README.md)
  (OpenSCAD parametric, print settings, assembly)
- Firmware: [`hardware/esp32-relay/`](hardware/esp32-relay/README.md)

## Licence

MIT — [LICENSE](LICENSE), copyright (c) 2026 Caspar.
