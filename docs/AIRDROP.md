# Photos & videos: AirDrop Shortcut handoff

Bluetooth chat is for text. A photo or video would take forever
over BLE, so PlaneChat hands media to the operating system:

| Where | Tap ＋, choose photo/video, then |
| --- | --- |
| iPhone / iPad / Mac (web in Bluefy/Chrome, native apps) | **AirDrop via Shortcut** — runs your “PlaneChat AirDrop” Shortcut — or **Share sheet (AirDrop)** with the exact file |
| Android | **Nearby Share / share sheet** — not AirDrop, labelled as such |
| Windows | **Windows share / Nearby sharing** — not AirDrop, labelled as such |

Either way PlaneChat adds an in-chat placeholder such as
“Photo handed off via AirDrop Shortcut: IMG_1234.jpg (2.1 MB) —
PlaneChat can't confirm receipt; check they got it.”
It never says “delivered”: PlaneChat has no way to know whether
the other person accepted the AirDrop/share. The file itself is
never stored in PlaneChat.

## One-time setup: create the “PlaneChat AirDrop” Shortcut

Do this once on iPhone/iPad (it syncs to Mac via iCloud if
Shortcuts sync is on; otherwise repeat on the Mac).

1. Open **Shortcuts** → **＋** (new shortcut).
2. Tap the name at the top → **Rename** → exactly
   `PlaneChat AirDrop` (PlaneChat looks for this name).
3. Add actions, in this order:
   - **Select Photos** (turn **Select Multiple** on if you like).
     This is how the Shortcut gets the file: a `shortcuts://`
     link can start a Shortcut but **cannot carry the photo/video
     itself**, so the Shortcut picks it.
   - **Share** — when it runs, the share sheet opens; tap
     **AirDrop**, then the other person's device.
     (On newer iOS there may be a direct AirDrop action; either
     is fine.)
4. Optional, nicer: in the Shortcut's settings (ⓘ), turn on
   **Show in Share Sheet** and accept **Images** and **Media**.
   Then “PlaneChat AirDrop” also appears in Photos' share sheet.
5. Done. Back in PlaneChat: ＋ → choose photo/video →
   **AirDrop via Shortcut** → pick the same photo/video in the
   Shortcut → AirDrop → their device.

### Alternative Shortcut that receives files

If you prefer, make the Shortcut receive input instead:
settings (ⓘ) → **Show in Share Sheet**, accept Images/Media,
first action **Share** using **Shortcut Input**. Then share the
photo from Photos/Files and choose “PlaneChat AirDrop”. The
PlaneChat button still just launches it by name
(`shortcuts://run-shortcut?name=PlaneChat%20AirDrop&input=text&text=…`,
text describes the file; it is not the file).

## Honest limits

- **Bluefy may block `shortcuts://` links.** If tapping
  “AirDrop via Shortcut” in Bluefy does nothing, use
  **Share sheet (AirDrop)** in PlaneChat (same file, AirDrop is
  in the sheet), or run the Shortcut from the Shortcuts app /
  Home Screen. This depends on Bluefy, not PlaneChat.
- AirDrop needs Wi-Fi and Bluetooth **on** (no internet needed),
  both devices awake and nearby, and the receiver set to receive
  from Contacts Only / Everyone for 10 Minutes as appropriate.
  On a plane, AirDrop works in flight mode with Wi-Fi/Bluetooth
  re-enabled — check the airline's rules first.
- Android Nearby Share and Windows Nearby sharing only reach
  devices that support them; neither talks to AirDrop.
- No receipt, ever: ask them “did it arrive?” in chat.
