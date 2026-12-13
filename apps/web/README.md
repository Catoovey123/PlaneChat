# PlaneChat web app

Canonical web source. `planechat.html` is the generated single-file
release (about 129 KB, about 38 KB gzipped (136 KB budget, raised
from 112 KB for the local QR share-code encoder + QoL UI), layout optimised for
iPhone 14 390x844 in Bluefy); `deploy/` is a Vercel-ready PWA
drop with no duplicate single file. Edit source here, run
`npm run build` at repo root.

- Bluefy (iOS) / Chrome/Edge: real Web Bluetooth central.
- Main UI is a pure Messages-style chat list + thread (search, swipe,
  grouped tailed bubbles, timestamps, Delivered, typing indicator,
  +/camera/mic/send composer, dark/light, SF type, iPhone 390x844).
  Pairing, Nearby (AirDrop-style), account/profile and privacy live
  behind the avatar/settings menu (compose opens it too). No sample peers.
- Settings (behind the avatar) has a **Bluetooth relay** section:
  connect to an ESP32/Raspberry Pi relay advertising as
  **PlaneChat Relay** (picker filtered to relays), see status and
  who is via the relay, with setup instructions. The relay is
  never listed as a person/chat; its directory people appear in
  Nearby. A nearby native app can relay with no hardware.
- Private mode: 10-character letters/numbers key gate (case doesn't matter; legacy 5-digit peer keys still accepted), share code with copy button + locally generated QR (byte-mode EC-M, no library/network; scan with a camera, paste the code), rotation.
- QoL: connection status pill, unread count badges, recent people
  with last-seen, search across names + message text (⌘K/Ctrl+K,
  Esc back, Enter sends), System/Light/Dark theme + haptics toggle
  in Settings (vibrate where supported; iOS/Bluefy has none),
  per-message retry for queued messages, empty states.
- Encrypted on-device storage + offline queue (AES-256-GCM).
- PWA manifest + service worker (Chrome/Android/desktop install;
  Bluefy/Safari limits in ../../docs/BLUEFY.md).

```sh
npm run serve   # from repo root, http://localhost:8000
npm run build
npm test
```
