# PlaneChat iOS — unsigned IPA + SideStore install

Native SwiftUI app (not a web wrapper): CoreBluetooth central **and**
peripheral at once, so two iPhones with PlaneChat message each other
directly over BLE. No ESP32, no Raspberry Pi, no server. A phone with
only the web version still cannot join (Web Bluetooth cannot advertise).

## Get the IPA
GitHub Actions workflow `.github/workflows/ios-ipa.yml` builds on a
macOS runner: XcodeGen → `xcodebuild CODE_SIGNING_ALLOWED=NO` →
packages `Payload/PlaneChat.app` as `PlaneChat.ipa` and uploads it as
the `PlaneChat-unsigned-ipa` artifact. Run it from the Actions tab
(workflow_dispatch) or push a change under `apps/ios/`.

Local Mac build: `./scripts/build.sh` (needs Xcode + XcodeGen).

## Install with SideStore
1. Download `PlaneChat.ipa` from the Actions artifact to the iPhone.
2. Open SideStore → My Apps → + → pick the IPA. SideStore signs it
   with your Apple ID.
3. Trust the developer profile if iOS asks (Settings → General →
   VPN & Device Management).
4. Open PlaneChat, allow Bluetooth, set name / optional private key
   (exactly 10 letters/numbers). Repeat on the second iPhone.
5. Both apps open and in range → they find each other in Nearby.

## Honest limits
- Both phones need the native app; web-only peers can't advertise.
- Free Apple ID signing expires after 7 days — refresh in SideStore
  (needs its VPN/Wi-Fi refresh setup). Paid developer account: 1 year.
- iOS restricts background Bluetooth advertising/scanning; keep the
  app open for reliable discovery. Background modes
  `bluetooth-central` + `bluetooth-peripheral` are declared, but a
  locked/killed app may disappear from Nearby.
- Chat text is plaintext on the radio; the 10-char key is a
  convenience gate, not strong crypto (see docs/SECURITY.md).
- **Not yet compiled**: written on Linux, no Xcode here. First CI run
  may surface small Swift compile errors to fix.
