# PlaneChat MacBook Pro 13" (2020) Lid-Back Shell

> **Simple design:** plain case, battery bay, board bay, USB power/charging hole(s) and one minimal battery switch slot only (essential to turn the battery off for a plane). No vents, lanyard, antenna bump, LED/reset holes or extra indents. MagSafe versions keep only the plain ring pocket. Solid lid — charge supervised, never in a bag.

Labels: `[ESP32] [Case] [MacBook] [USB-C] [Battery]`


A thin 3D-printed shell that mounts on the **back of the lid (top half)** of a
13-inch MacBook Pro (2020) and carries a PlaneChat ESP32 relay
(`../../relay/`). Nothing goes inside the laptop, over the screen, or
between screen and keyboard.

One single merged design (no separate power versions): `shell.stl` +
`cover.stl` with an ESP32 bay, a flat LiPo battery bay, a charger/boost
bay, USB-C cutouts for the ESP32 and for charging, a switch slot, and a
USB-C cable tray with guide posts and a strain-relief exit toward the
Mac's side ports. Run it from the battery, power/charge it over USB-C
from the MacBook or a power bank, or leave the battery bay empty and
run USB-C only — the same shell works either way.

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
  plain solid plate (no logo window/ribs)
  (`logo_window`, on by default — set `false` for a solid plate).
- Raised housing along the hinge-side third (256 × 64 mm), below the logo:
  ≈13.9 mm above the lid back at the wall, ≈15.7 mm with the cover.
- ESP32 bay: board ESP32-S3 DevKitC-1 N8R2/N16R8, 44-pin (22/side), 57.15 × 27.94 mm, pin rows 53.34 mm, 25.40 mm between rows, dual USB-C side by side at short end, soldered headers protruding below PCB into pin channels (9.5 mm clearance under PCB), antenna end pointing up
  toward the top edge, dual USB-C cutouts in the hinge-side wall, centres ±6.7 mm from board centre, header pins in side channels under centre bridge. Boards
  differ — measure length, width, header height, antenna and USB position.
- Battery bay: flat pouch up to ≈92 × 50 × 8 mm on a foam pad (roughly a
  4000–5000 mAh single-cell class pouch; check the actual cell's stated size).
- Charger bay: ≈52 × 30 mm (TP4056 / IP5306 class), charger USB-C cutout for
  charge-in and a switch slot in the hinge-side wall, plus a cable tray,
  guide posts and strain-relief exit for the USB-C cable to the Mac's ports.
- **Antenna keep-out:** the top 30 mm strip of the plate is plastic only —
  no board, battery, charger, magnets or metal tape there. The Mac's Wi-Fi/
  Bluetooth antennas live along the lid top edge, and the ESP32's PCB antenna
  end points toward that strip. Keep it that way if you move bays around;
  expect some range loss versus a free-standing relay either way, since the
  aluminium lid is right behind the board.

## Files

| File | Purpose |
| --- | --- |
| `shell.stl` | Lid-back plate + housing with battery/charger bays — print this |
| `cover.stl` | plain solid cover — print this |
| `assembly.stl` | Assembled, for viewing only |
| `exploded.stl` | Exploded, for viewing only |
| `planechat_macbook_pro_2020_shell.scad` | Parametric OpenSCAD source (`part`, `logo_window`, `use_clips`, `use_tape_pads`) |
| `generate_stl.py` | Regenerates all STLs without OpenSCAD |
| `generate_preview.py` | Regenerates `preview.png` |
| `test_stl.py` | Validates STL sizes/parameters |
| `preview.png` | Rendered preview + annotated layout |

The supplied STLs are overlapping closed solids; most slicers union them
automatically. For clean CSG (real screw pilot holes etc.), export from
OpenSCAD.

## BOM

| Qty | Part | Spec / notes |
| --- | --- | --- |
| 1 | ESP32 relay board | AliExpress item 1005013033169318 — select ESP32-S3 DevKitC-1 N8R2 or N16R8 option (ESP32-S3 DevKitC-1 N8R2/N16R8, 44-pin (22/side), 57.15 × 27.94 mm, pin rows 53.34 mm, 25.40 mm between rows, dual USB-C side by side at short end, soldered headers protruding below PCB into pin channels (9.5 mm clearance under PCB)) |
| 1 | Protected LiPo pouch cell | ≤92 × 50 × 8 mm, single cell, with protection circuit |
| 1 | Charger/boost board | TP4056 or IP5306 class, USB-C input, fits the ≈52 × 30 mm charger bay |
| 1 | Slide switch | Fits the 12 mm switch slot in the hinge-side wall |
| 1 | Foam pad | Under the cell in the battery bay |
| 6 | Removable tape pads | 30 × 18 mm, e.g. 3M Command / removable gel pads rated for the weight |
| — | PETG or ASA filament | Plate + housing + cover; keep it light (see weight budget) |

Never use a bare/unprotected cell, and never charge a swollen or
damaged cell. Leaving the battery bay empty and running USB-C only is
fine — it is the same shell either way.

## Printing

- **Bed size:** the plate is 292 × 200 mm — it needs a large-format printer
  (≈300 mm class bed) in one piece. On a smaller printer, split the plate in
  the slicer (cut across the middle, avoiding the housing)
  and glue/dovetail the halves, or print only the housing section as a
  smaller pod and tape-mount that. Don't scale the model down to fit — the
  bays and clips won't fit the laptop or the electronics.
- **Material:** PETG or ASA. PLA softens around 55–60 °C; a lid back in sun,
  a hot car, or next to a charging battery can get there, and a warped plate
  can press on the lid. Avoid PLA with a battery fitted.
- **Settings:** 0.2 mm layers, 3 walls, 10–15 % gyroid infill for the plate
  (it is mostly skin — keep it light), 4 walls for the cover. Print plate
  flat, outer face down for a smooth finish; cover slats up. No supports
  needed except possibly under clip hooks — print clips separately or trim
  them off (see mounting).
- **Weight budget:** weigh the print. A 1.4 mm skin this size is roughly
  70–110 g in PETG depending on infill; housing + cover add more, a
  5000 mAh pouch is ≈90 g. Aim for **under ~220 g total added** (less
  with the battery bay left empty). See hinge warning below.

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

1. Print `shell.stl` + `cover.stl`; test-fit the empty shell on the lid
   (inset, corners, clip closure) before fitting electronics.
2. ESP32: slide the board into the left bay rails, antenna end up (toward
   the keep-out strip), USB-C aligned with the hinge-side cutout. A strip of
   foam or a zip-tie through the rails stops rattling. Keep header pins from
   touching the plate — add insulating tape under the board if pins are bare.
3. Battery: foam pad in the battery bay, pouch cell flat on it
   (never bend, puncture, or squeeze a pouch cell; reject any swollen cell),
   charger board in the right bay, switch in its slot. Wire cell → charger/
   protection → switch → ESP32 5 V/VIN (or 3.3 V via a proper regulator —
   follow your charger board's instructions). Insulate every joint; route
   wires in the channels, clear of the cover.
4. USB-C cable: run a short USB-C cable from the ESP32 or charger cutout
   through the tray/guide posts to the strain-relief exit at the
   right-bottom corner, then to the MacBook's side port or a power bank
   for power/charging. Leave a service loop so opening/closing the lid
   doesn't yank the connector, and keep the cable out of the hinge pinch
   zone.
5. Fit the plain solid cover (snap lip).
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
- **Heat:** ESP32 + charger + a charging LiPo inside a plain plastic box
  against an aluminium lid. Charge supervised, not in a bag,
  not in direct sun; check temperatures by hand/IR for the first charges.
  Stop and disconnect if the cell or charger gets hot (>~45 °C surface),
  swells, smells, or the print softens/warps. Never charge unattended
  overnight. PETG/ASA only (see printing).
- **Battery / airline:** a DIY pouch cell + charger board is not a certified
  power bank. Airlines require spare lithium batteries in **cabin baggage
  only**, typically ≤100 Wh per battery without approval, terminals
  protected, and crew can refuse damaged/DIY packs; rules vary by airline
  and country — check yours before flying, and be ready to remove the cell.
  Since PlaneChat is for flights: the honest options are running this
  shell USB-C powered from the MacBook or a certified power bank in your
  cabin bag, with the DIY cell removed — don't assume a home-built LiPo
  pack will be accepted, and never put it in checked baggage. Switch the relay off / airplane-mode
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

## Untested

Untested physical prototype — measure and test-fit first.

## Regenerating

```sh
python3 generate_stl.py       # all STLs
python3 generate_preview.py   # preview.png
python3 test_stl.py           # validate
```

Firmware: `../../relay/`. Phone-sized alternative: [`../magsafe/`](../magsafe/README.md).
