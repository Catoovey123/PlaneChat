# PlaneChat in Bluefy (iPhone/iPad)

iOS Safari has **no Web Bluetooth** (Chrome/Firefox on iOS are
Safari underneath). **Bluefy** is a browser with Web Bluetooth and
is how PlaneChat runs on iPhone/iPad. Desktop/Android: Chrome/Edge.

## Requirements

- **https** (or localhost on desktop): Web Bluetooth + WebCrypto
  need a secure context. Host `apps/web/planechat.html`, the
  `apps/web/` folder, or deploy `apps/web/deploy/` (Vercel-ready).
  The single file makes no external requests.
- A **companion peripheral** in range ([companion/](../companion/README.md))
  or a native PlaneChat app acting as peripheral. Two phones running
  the web app cannot see each other — a web page cannot advertise.
- Bluetooth on, page in the **foreground** while chatting.

## Steps

1. Install **Bluefy** from the App Store.
2. Turn on the companion (Pi logs `advertising 'PlaneChat Pi' …`,
   ESP32 prints it on serial).
3. Open the https URL in Bluefy; allow Bluetooth when iOS asks.
4. Tap **Find nearby companion**, pick the companion in the picker.
5. Wait for "Connected to …" (hello/welcome), then chat. Other
   phones on the same companion appear under Nearby via its
   directory — tap **Chat** to message them through the relay.
6. Private peer? Paste their share code (or 5-digit key) under
   Private mode and Save. Want privacy yourself? Turn Private mode
   on and share your code.

## Queue, reconnect, PWA honesty

Out of range / backgrounded / companion off: messages queue
**encrypted on-device** and flush on reconnect (auto, or
**Reconnect**). "Delivered (Bluetooth ack)" = peer acked;
"Stored at relay" = relay has it, their phone hasn't acked yet.
A screen wake lock is requested while connected where supported.

Bluefy may not expose previously granted devices, so there may be
no picker-free reconnect — pair again through the picker. PWA
install/service-worker support in Bluefy is limited/unreliable;
don't count on it. Chrome/Android/desktop can install PlaneChat as
a PWA with an offline shell. Safari can install PWAs but has no
Web Bluetooth, so PlaneChat can't chat there.

## Troubleshooting

- **No Web Bluetooth message** — Safari, or not https. Bluefy + https.
- **Companion not in picker** — powered/advertising? Within a few
  metres? A BLE scanner should see service
  `706c616e-6563-4841-5400-000000000001`.
- **Slow / 20-byte frames** — MTU didn't negotiate up (some BlueZ
  setups). Correct but slow for long messages; log shows frame size.
- **Drops when switching apps** — expected on iOS. Queue is safe.
- **Private key rejected** — check the 5 digits; after 5 wrong
  tries there's a 60-second cooldown. Ask them if they rotated.
- **Data gone after clearing site data** — encrypted state + key
  live in browser storage; clearing wipes both. No server copy.
