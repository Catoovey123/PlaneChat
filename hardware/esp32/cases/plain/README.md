# PlaneChat ESP32 Plain Case (no magnetic ring)

> **Simple design:** plain case, battery bay, board bay, USB power/charging hole(s) and one minimal battery switch slot only (essential to turn the battery off for a plane). No vents, lanyard, antenna bump, LED/reset holes or extra indents. MagSafe versions keep only the plain ring pocket. Solid lid — charge supervised, never in a bag.

Labels: `[ESP32] [Case] [Plain] [USB-C] [Battery]`

Slim pocket case for one ESP32 relay board — the same relay as the
[magnetic-ring case](../magsafe/README.md) but without the ring, for a
bag or desk instead of a phone back. Firmware:
[`../../relay/README.md`](../../relay/README.md). Native PlaneChat
apps do not need this accessory; it exists so web/Bluefy users get a
BLE peripheral.

One single merged design (no separate power versions): a USB-C cutout,
a LiPo battery bay under a raised board shelf, a charger bay and a
slide-switch slot are all built into the one shell. Run it from USB-C,
from the internal battery, or charge the battery over USB-C.

![preview](preview.png)

## Files

| File | Purpose |
| --- | --- |
| [`shell.stl`](shell.stl) | Case body with battery/charger bays — print this |
| [`lid.stl`](lid.stl) | plain solid lid — print this |
| [`assembly.stl`](assembly.stl) | Assembled model, viewing only |
| [`exploded.stl`](exploded.stl) | Exploded model, viewing only |
| [`planechat_esp32_plain.scad`](planechat_esp32_plain.scad) | Parametric OpenSCAD source (`part` parameter) |
| [`generate_stl.py`](generate_stl.py) | Regenerates the STLs without OpenSCAD |
| [`generate_preview.py`](generate_preview.py) | Regenerates `preview.png` |
| [`test_stl.py`](test_stl.py) | Validates STLs, sources and this README |
| [`preview.png`](preview.png) | Rendered preview |

The STLs are overlapping closed solids; most slicers union them
automatically. For a clean CSG mesh, export from OpenSCAD.

## BOM

| Qty | Part | Spec / notes |
| --- | --- | --- |
| 1 | ESP32 relay board | AliExpress item 1005013033169318 (exact listing specs unverifiable from page/search 13 Dec 2026; sized for verified ESP32-DevKitC-32 Type-C 38-pin clone spec 52 x 28 mm, USB-C centred on short end — select Type-C option if offered, measure on arrival) |
| 1 | Protected LiPo cell | ≤34 × 52 × 8 mm, single cell, with protection circuit |
| 1 | Charger/boost board | TP4056 or IP5306 class, USB-C input, fits the 30 × 10 mm charger bay at the USB end |
| 1 | Slide switch | Fits the 12 mm switch slot in the right wall |
| 1 | Foam pad | Under the cell in the battery bay |

Never use a bare/unprotected cell, and never charge a swollen or
damaged cell. If you do not fit a battery, leave the bay empty and
power the ESP32 from its USB-C cutout — the same shell works either way.

## Dimensions and compatibility

- Case body: 44 × 72 mm; ≈27.2 mm overall including the lid antenna
  bump (shell ≈20 mm, cavity depth 18 mm).
- Board: ESP32-DevKitC-32 Type-C 38-pin ≈52 × 28 mm (item 1005013033169318, exact specs unverified) on the raised shelf, USB
  end down (−Y), PCB antenna at the top (+Y). Boards differ in
  length, connector, header height and antenna position — measure
  yours and adjust `board_w`, `board_l`, `cavity_depth`, `usb_w` in
  the OpenSCAD source before printing.
- Battery bay: cell ≤34 × 52 × 8 mm under the board shelf, end stop
  below the antenna zone. Charger bay: 30 × 10 mm at the USB end.
  Switch slot: 12 mm, right wall.  are in the OpenSCAD model.
- Antenna keep-out: the top ~10 mm of the cavity (above the board
  stops) and the solid lid/channel must stay free of metal,
  battery and wiring. The bump can route an optional U.FL
  external-antenna pigtail if your board has one.

## Printing

- PETG preferred (PLA for prototypes); 0.2 mm layers, 3 walls, 20%
  gyroid infill, no supports, brim optional.
- Shell: floor down. Lid: top face down.
- Print a test shell first and check cell + charger fit before
  committing the cell. Print `shell.stl` + `lid.stl` only.

## Assembly

1. Fit the protected LiPo on a foam pad in the battery bay, the
   charger board in the charger bay at the USB end, and the switch
   in the right-wall slot.
2. Wire cell → charger/protection → switch → ESP32 5 V/VIN (or 3.3 V
   via a proper regulator — follow your charger board's
   instructions). Insulate every joint; route wires through the
   channel, clear of the antenna keep-out.
3. Slide the ESP32 in on the shelf rails, USB connector aligned with
   the bottom cutout, antenna toward the top keep-out.
4. Snap the lid on (press evenly; a drop of glue or tape wrap if
   your printer runs loose).
5. Flash the relay firmware, then power from USB-C or switch the
   battery on and pick **PlaneChat Relay** in PlaneChat. Follow
   airline and crew instructions on Bluetooth in flight.

## Validation

```sh
python3 generate_stl.py && python3 generate_preview.py && python3 test_stl.py
```

## Limitations

Untested physical prototype: board fit, snap strength and radio range
need physical testing. The relay can read messages it forwards — see
[`../../../../docs/SECURITY.md`](../../../../docs/SECURITY.md).
