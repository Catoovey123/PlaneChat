# PlaneChat in Bluefy (iPhone/iPad)

iOS Safari has **no Web Bluetooth** (Chrome/Firefox on iOS are
Safari underneath). **Bluefy** is a browser with Web Bluetooth and
is how PlaneChat runs on iPhone/iPad. Desktop/Android: Chrome/Edge.

Opened without Bluefy (Safari/no Web Bluetooth), PlaneChat shows a
Liquid Glass popup: **Get Bluefy — App Store**, **Copy PlaneChat
link** to paste into Bluefy, or **Continue anyway** (demo/queue;
dismissed for 7 days).

## Requirements

- **https** (or localhost on desktop): Web Bluetooth + WebCrypto
  need a secure context. Host `apps/web/planechat.html`, the
  `apps/web/` folder, or deploy `apps/web/deploy/` (Vercel-ready).
  The single file makes no external requests on load (the App Store
  button is the only external link, tapped by you).
- A **native PlaneChat app** in range acting as peripheral
  (phone-to-phone native is primary; web/Bluefy is secondary).
  Two phones running only the web app cannot see each other — a
  web page cannot advertise. Optional: one ESP32 relay (hardware/) can be the peripheral instead of a native app.
- Bluetooth on, page in the **foreground** while chatting.

## Steps

1. Install **Bluefy** from the App Store.
2. The other person opens the native PlaneChat app nearby
   (it advertises the PlaneChat service).
3. Open the https URL in Bluefy; allow Bluetooth when iOS asks.
4. Tap **Find nearby PlaneChat app**, pick their app in the picker.
5. Wait for "Connected to …" (hello/welcome), then chat. Other
   phones connected to that app appear under Nearby via its
   directory — tap **Chat** to message them through the relay.
6. Private peer? Paste their share code (or bare key) under
   Private mode and Save — a new 10-character letters-and-numbers
   key (case doesn't matter), or their legacy 5-digit key / old
   share code if they haven't rotated yet. Want privacy yourself?
   Turn Private mode on, set or generate a 10-character key (no
   symbols or spaces; don't reuse an important password), and share
   your code.

## Queue, reconnect, PWA honesty

Out of range / backgrounded / their app closed: messages queue
**encrypted on-device** and flush on reconnect (auto, or
**Reconnect**). "Delivered" = peer acked;
"Stored at relay" = relay has it, their phone hasn't acked yet.
A screen wake lock is requested while connected where supported.

Bluefy may not expose previously granted devices, so there may be
no picker-free reconnect — pair again through the picker. PWA
install/service-worker support in Bluefy is limited/unreliable;
don't count on it. Chrome/Android/desktop can install PlaneChat as
a PWA with an offline shell. Safari can install PWAs but has no
Web Bluetooth, so PlaneChat can't chat there.

## Photos & videos (AirDrop)

Tap **＋** (or the camera / share icon) in the composer, choose a photo/video, then
**AirDrop via Shortcut** (runs your “PlaneChat AirDrop”
Shortcut) or **Share sheet (AirDrop)** with the exact file.
One-time Shortcut setup and honest limits (Bluefy may block
`shortcuts://` links; no receipt confirmation):
[AIRDROP.md](AIRDROP.md).

## Troubleshooting

- **No Web Bluetooth message** — Safari, or not https. Bluefy + https.
- **Their app not in picker** — native app open in foreground?
  Within a few metres? A BLE scanner should see service
  `706c616e-6563-4841-5400-000000000001`.
- **Slow / 20-byte frames** — MTU didn't negotiate up (some BlueZ
  setups). Correct but slow for long messages; log shows frame size.
- **Drops when switching apps** — expected on iOS. Queue is safe.
- **Private key rejected** — check the key: exactly 10 letters
  and/or numbers, no symbols or spaces (case doesn't matter), or
  their legacy 5-digit key if they haven't rotated. After 5 wrong
  tries there's a 60-second cooldown. Ask them if they rotated —
  old keys and old share codes stop working after rotation.
- **Data gone after clearing site data** — encrypted state + key
  live in browser storage; clearing wipes both. No server copy.
