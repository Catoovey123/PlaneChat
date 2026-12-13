

Labels: `[ESP32] [Case] [Plain] [USB-C] [Battery]`

# PlaneChat ESP32 Plain Case (non-MagSafe)

Slim pocket case for one ESP32 relay board — the same relay as
[`../esp32/cases/magsafe/`](../magsafe/README.md) but without the MagSafe
ring, for a bag, desk, or lanyard instead of a phone back. Firmware:
[`../esp32/relay/`](../../relay/README.md). Native PlaneChat apps do not
need this accessory; it exists so web/Bluefy users get a BLE peripheral.

![preview](preview.png)

## Variants

| Variant | Files | Outer size | Power |
| --- | --- | --- | --- |
| USB variant | `shell_usb.stl` + `lid_usb.stl` | 44 × 72 × ~20 mm (incl. antenna bump; body ~15 mm) | USB-C / micro-USB cable |
| Battery variant | `shell_battery.stl` + `lid_battery.stl` | 44 × 72 × ~27 mm (body ~22 mm) | Internal LiPo ≤ 34 × 52 × 8 mm under a raised board shelf, TP4056/IP5306 charger bay, slide-switch slot |

`assembly_*.stl` and `exploded.stl` are for viewing only — do not print them
as functional parts. STLs are overlapping closed solids; most slicers union
them. For a clean CSG mesh, export from
[`planechat_esp32_plain.scad`](planechat_esp32_plain.scad)
(`part`, `variant` parameters) or regenerate with `generate_stl.py`.

## Compatibility / dimensions

- Board: typical ESP32 DevKit ≈ 55 × 28 mm, USB end down (−Y), PCB antenna
  at the top (+Y). Variants differ in length, connector, header height and
  antenna position — measure yours and adjust `board_w`, `board_l`,
  `cavity_depth`, `usb_w` in the .scad before printing.
- Cavity depth: 11 mm (USB) / 18 mm (battery). Snap-on slatted vent lid,
  slide rails, board stops, lanyard loop (+~11 mm on +X), LED window and
  boot/reset pinholes in the OpenSCAD model.
- Antenna keep-out: the top ~10 mm of the cavity (above the board stops)
  and the lid antenna bump/channel must stay free of metal, battery and
  wiring. In the battery variant the cell end stop sits below this zone.
  The bump can route an optional U.FL external-antenna pigtail.

## Printing

- PETG preferred (PLA for prototypes); 0.2 mm layers, 3 walls, 20% gyroid
  infill, no supports, brim optional.
- Shell: floor down. Lid: top face down. ~25–40 g filament.
- Battery variant: print a test shell first and check cell + charger fit
  before committing the cell.

## Assembly

1. Slide the ESP32 in on the rails, USB connector aligned with the bottom
   cutout, antenna toward the top keep-out.
2. Battery variant only: fit the protected LiPo in the bay (foam pad
   recommended), charger board in the bay at the USB end, switch in the
   right-wall slot; route wires through the channel, keeping them out of
   the antenna keep-out. Never use a bare/unprotected cell, and never
   charge a swollen or damaged cell — see the battery notes in
   [`../esp32/BOM-detailed.md`](../../BOM-detailed.md).
3. Snap the lid on (press evenly; the snap lip is a friction fit — a drop
   of glue or a wrap of tape if your printer runs loose).
4. Flash the relay firmware, power up, and pick **PlaneChat Relay** in
   PlaneChat. Follow airline/crew instructions on Bluetooth in flight.

## Validation

```sh
python3 generate_stl.py && python3 generate_preview.py && python3 test_stl.py
```

## Limitations

Untested physical prototype: board fit, snap strength and radio range need
physical testing. The relay can read messages it forwards — see
[`../../docs/SECURITY.md`](../../../../docs/SECURITY.md).
