# PlaneChat MacBook Pro 13" (2020) Lid-Back Shell

Labels: `[ESP32] [Case] [MacBook] [USB-C] [Battery]`


A thin 3D-printed shell that mounts on the **back of the lid (top half)** of a
13-inch MacBook Pro (2020) and carries a PlaneChat ESP32 relay
(`../esp32/relay/`). Nothing goes inside the laptop, over the screen, or
between screen and keyboard. Two versions:

1. **Battery** — `shell_battery.stl` + `cover_battery.stl`: ESP32 bay, flat
   LiPo battery bay, charger/boost bay, USB-C charge-in cutout, switch slot.
   Unsuffixed `shell.stl` / `cover.stl` / `assembly.stl` are this version.
2. **USB-C powered** — `shell_usb.stl` + `cover_usb.stl`: no battery; the
   ESP32 is powered over USB-C (from the MacBook or a power bank), with a
   cable tray, guide posts and strain-relief exit toward the Mac's side ports.
   Thinner and much lighter — **start with this one** unless you truly need
   untethered running.

![Preview](preview.png)

## Compatibility and dimensions — measure first

Apple's published size for all three 13-inch 2020 models is the same closed
footprint, which is what this design is based on:

| Model | Chip | Footprint (W × D × closed H) | Weight |
| --- | --- | --- | --- |
| A2338 | Apple M1 (late 2020) | 304.1 × 212.4 × 15.6 mm | 1.4 kg |
| A2251 | Intel, 4 Thunderbolt 3 ports | 304.1 × 212.4 × 15.6 mm | 1.4 kg |
| A2289 | Intel, 2 Thunderbolt 3 ports | 304.1 × 212.4 × 15.6 mm | 1.4 kg |

Sources: Apple Support tech specs for the
[M1 model](https://support.apple.com/en-us/111893),
[2020 two-port Intel model](https://support.apple.com/en-us/111981) and
[2020 four-port Intel model](https://support.apple.com/en-us/111339)
(each lists 30.41 × 21.24 × 1.56 cm). The model number is printed in small
text on the underside of the machine.

**Not compatible:** 14"/16" MacBook Pro (2021+, bigger lid), MacBook Air
(tapered lid), 15"/16" 2019 Pro. Earlier 13" Pro (2016–2019, A1706/A1708/
A1989/A2159) share roughly this footprint, but that is unverified here —
measure and treat as a new fit check.

> ⚠️ **Measure first.** 304.1 × 212.4 mm is the whole closed machine, not a
> CAD drawing of the lid back. Apple does not publish the lid-back flat area,
> edge roll, corner radius (assumed ≈12 mm here) or exact logo position
> (assumed centred, window radius 27 mm). Before a full print: measure your
> lid width/depth and corner radius, check the logo centre, and print a
> 20 mm test strip / corner piece to check clip and inset fit. Adjust
> `lid_w`, `lid_d`, `corner_r`, `inset`, `logo_x/y/r` in the OpenSCAD source
> (or the constants in `generate_stl.py`) and regenerate.

### Design dimensions

- Plate: 292.1 × 200.4 mm (6 mm inset from each lid edge), 1.4 mm skin with
  perimeter frame and stiffening ribs; optional circular Apple-logo window
  (`logo_window`, on by default — set `false` for a solid plate).
- Raised housing along the hinge-side third (256 × 64 mm), below the logo:
  battery version ≈13.9 mm above the lid back at the wall, ≈15.7 mm with
  cover; USB-C version ≈10.9 / 12.7 mm.
- ESP32 bay: board ≈55 × 28 mm (typical DevKit), antenna end pointing up
  toward the top edge, USB-C cutout in the hinge-side wall. Board variants
  differ — measure length, width, header height, antenna and USB position.
- Battery bay: flat pouch up to ≈92 × 50 × 8 mm on a foam pad (roughly a
  4000–5000 mAh single-cell class pouch; check the actual cell's stated size).
- Charger bay: ≈52 × 30 mm (TP4056 / IP5306 class), second USB-C cutout for
  charge-in and a switch slot in the hinge-side wall (battery version).
- **Antenna keep-out:** the top 30 mm strip of the plate is plastic only —
  no board, battery, charger, magnets or metal tape there. The Mac's Wi-Fi/
  Bluetooth antennas live along the lid top edge, and the ESP32's PCB antenna
  end points toward that strip. Keep it that way if you move bays around;
  expect some range loss versus a free-standing relay either way, since the
  aluminium lid is right behind the board.

## Files

| File | Purpose |
| --- | --- |
| `shell_battery.stl` / `cover_battery.stl` | Battery version — print these |
| `shell_usb.stl` / `cover_usb.stl` | USB-C powered version — print these |
| `shell.stl` / `cover.stl` | Same as battery version |
| `assembly_*.stl`, `assembly.stl` | Assembled, for viewing only |
| `exploded.stl` | Exploded battery version, for viewing only |
| `planechat_macbook_pro_2020_shell.scad` | Parametric OpenSCAD source (`part`, `variant`, `logo_window`, `use_clips`, `use_tape_pads`) |
| `generate_stl.py` | Regenerates all STLs without OpenSCAD |
| `generate_preview.py` | Regenerates `preview.png` |
| `test_stl.py` | Validates STL sizes/parameters |
| `preview.png` | Rendered preview + annotated layout |

The supplied STLs are overlapping closed solids; most slicers union them
automatically. For clean CSG (real screw pilot holes etc.), export from
OpenSCAD.

## Printing

- **Bed size:** the plate is 292 × 200 mm — it needs a large-format printer
  (≈300 mm class bed) in one piece. On a smaller printer, split the plate in
  the slicer (cut across the middle, avoiding the housing and logo window)
  and glue/dovetail the halves, or print only the housing section as a
  smaller pod and tape-mount that. Don't scale the model down to fit — the
  bays and clips won't fit the laptop or the electronics.
- **Material:** PETG or ASA. PLA softens around 55–60 °C; a lid back in sun,
  a hot car, or next to a charging battery can get there, and a warped plate
  can press on the lid. Avoid PLA for the battery version.
- **Settings:** 0.2 mm layers, 3 walls, 10–15 % gyroid infill for the plate
  (it is mostly skin — keep it light), 4 walls for the cover. Print plate
  flat, outer face down for a smooth finish; cover slats up. No supports
  needed except possibly under clip hooks — print clips separately or trim
  them off (see mounting).
- **Weight budget:** weigh the print. A 1.4 mm skin this size is roughly
  70–110 g in PETG depending on infill; housing + cover add more, a
  5000 mAh pouch is ≈90 g. Aim for **under ~220 g total added** (USB-C
  version can be ~120 g). See hinge warning below.

## Mounting — no damage

Primary mount is **removable tape pads**, clips are optional locators:

- Six underside frames (30 × 18 mm) take removable pads (e.g. 3M Command
  strips or removable gel pads rated for the weight). Clean the lid with
  isopropyl alcohol first, test a pad in a corner for finish compatibility,
  and follow the pad maker's removal method (pull-tab stretch release —
  never pry against the lid or screen). Heat softens most adhesives: check
  pads after hot days / charging, and don't trust tape alone over a drop.
- **Edge clips** (top + sides, never the hinge edge) hook ~4.5 mm past the
  lid-back plane. ⚠️ They can stop the lid closing fully, foul the screen
  bezel, or interfere with lid-closed sleep. Test closure gently with the
  shell empty; if the lid doesn't close flush on its own, trim the clips off
  (`use_clips = false`) and use tape only. Never force the lid shut, and
  remove the shell before putting the laptop in a tight sleeve/bag.
- No screws into the laptop, no permanent glue, no magnets against the lid
  (sleep sensors and the SSD don't need the excitement).

## Assembly

1. Print shell + cover for your version; test-fit the empty shell on the lid
   (inset, corners, logo window, clip closure) before fitting electronics.
2. ESP32: slide the board into the left bay rails, antenna end up (toward
   the keep-out strip), USB-C aligned with the hinge-side cutout. A strip of
   foam or a zip-tie through the rails stops rattling. Keep header pins from
   touching the plate — add insulating tape under the board if pins are bare.
3. Battery version: foam pad in the battery bay, pouch cell flat on it
   (never bend, puncture, or squeeze a pouch cell; reject any swollen cell),
   charger board in the right bay, switch in its slot. Wire cell → charger/
   protection → switch → ESP32 5 V/VIN (or 3.3 V via a proper regulator —
   follow your charger board's instructions). Insulate every joint; route
   wires in the channels, clear of the cover slats and screw bosses.
4. USB-C version: run a short USB-C cable from the ESP32 cutout through the
   tray/guide posts to the strain-relief exit at the right-bottom corner,
   then to the MacBook's side port or a power bank. Leave a service loop so
   opening/closing the lid doesn't yank the connector, and keep the cable
   out of the hinge pinch zone.
5. Fit the vented cover (snap lip + optional M2 screws into the bosses).
   Vents in the cover and housing wall must stay unobstructed.
6. Tape-pad mount as above, then re-check: lid opens/closes, sleep/wake,
   Wi-Fi/Bluetooth range, ESP32 BLE range, and temperatures after 30 min.

## Safety

- **Lid weight / hinge:** you are hanging 120–220 g on a display hinge
  designed for the bare lid. The screen may creep/drift at some angles,
  especially past vertical, and hinge wear increases. Keep total added
  weight as low as possible, don't carry the laptop by the screen, don't
  leave it open at extreme angles with the shell fitted, and remove the
  shell for transport. If the lid won't hold position, take weight off —
  don't tighten anything inside the laptop.
- **Heat:** ESP32 + charger + a charging LiPo inside a vented plastic box
  against an aluminium lid. Charge with the cover vents clear, not in a bag,
  not in direct sun; check temperatures by hand/IR for the first charges.
  Stop and disconnect if the cell or charger gets hot (>~45 °C surface),
  swells, smells, or the print softens/warps. Never charge unattended
  overnight. PETG/ASA only (see printing).
- **Battery / airline:** a DIY pouch cell + charger board is not a certified
  power bank. Airlines require spare lithium batteries in **cabin baggage
  only**, typically ≤100 Wh per battery without approval, terminals
  protected, and crew can refuse damaged/DIY packs; rules vary by airline
  and country — check yours before flying, and be ready to remove the cell.
  Since PlaneChat is for flights: the honest options are the USB-C version
  powered from the MacBook/power bank, or a certified power bank in your
  cabin bag — don't assume a home-built LiPo pack will be accepted, and
  never put it in checked baggage. Switch the relay off / airplane-mode
  rules apply to any transmitting device in flight: follow crew instructions
  and the airline's device policy.
- **Electrical:** use a protected cell and a charger board with
  over-charge/over-discharge protection; fuse or current-limit if you can;
  no loose bare wires against the aluminium lid; disconnect the battery
  before soldering or rework.
- **Laptop:** this is an unofficial accessory. It can affect Wi-Fi/Bluetooth
  range (aluminium lid + electronics), lid closure/sleep (clips), and
  finishes (tape). If anything presses, rubs, or stops the lid closing
  flush, remove it.

## Regenerating

```sh
python3 generate_stl.py       # all STLs
python3 generate_preview.py   # preview.png
python3 test_stl.py           # validate
```

Firmware: `../esp32/relay/`. Phone-sized alternative: `../esp32/cases/magsafe/`.
