# PlaneChat Magnetic-Ring ESP32 Case

> **Simple design:** plain case, battery bay, board bay, USB power/charging hole(s) and one minimal battery switch slot only (essential to turn the battery off for a plane). No vents, lanyard, antenna bump, LED/reset holes or extra indents. MagSafe versions keep only the plain ring pocket. Solid lid — charge supervised, never in a bag.

Labels: `[ESP32] [Case] [Magnetic ring] [USB-C] [Battery]`

An optional 3D-printed case for one PlaneChat ESP32 relay board (for the
web and Bluefy versions, which need a BLE peripheral). It attaches to a
MagSafe-compatible phone with a standard magnetic ring. **The ring is
for attachment only — there is no wireless charging.** Power and
charging are USB-C only.

One single merged design (no separate power versions): USB-C cutouts for
the ESP32 and for the charger board, a LiPo battery bay, a charger bay
and a slide-switch slot are all built into the one shell. Run it from
USB-C, from the internal battery, or charge the battery over USB-C.
Native PlaneChat apps communicate directly and do not need this
accessory.

![PlaneChat magnetic-ring ESP32 case preview](preview.png)

## Files

| File | Purpose |
| --- | --- |
| [`shell.stl`](shell.stl) | Case body with battery/charger bays — print this |
| [`lid.stl`](lid.stl) | plain solid lid — print this |
| [`assembly.stl`](assembly.stl) | Assembled model, viewing only |
| [`exploded.stl`](exploded.stl) | Exploded model, viewing only |
| [`planechat_magsafe_esp32.scad`](planechat_magsafe_esp32.scad) | Parametric OpenSCAD source (`part` parameter) |
| [`generate_stl.py`](generate_stl.py) | Regenerates the STLs without OpenSCAD |
| [`generate_preview.py`](generate_preview.py) | Regenerates `preview.png` |
| [`test_stl.py`](test_stl.py) | Validates STLs, sources and this README |
| [`preview.png`](preview.png) | Rendered preview |

Relay firmware is in [`../../relay/README.md`](../../relay/README.md).
The STLs are overlapping closed solids; most slicers union them
automatically. For a clean CSG mesh, export from OpenSCAD.

## BOM

| Qty | Part | Spec / notes |
| --- | --- | --- |
| 1 | ESP32 relay board | AliExpress item 1005013033169318 — select ESP32-S3 DevKitC-1 N8R2 or N16R8 option (ESP32-S3 DevKitC-1 N8R2/N16R8, 44-pin (22/side), 57.15 × 27.94 mm, pin rows 53.34 mm, 25.40 mm between rows, dual USB-C side by side at short end, soldered headers protruding below PCB into pin channels (9.5 mm clearance under PCB)) |
| 1 | Magnetic accessory ring | 56 mm OD / ≈46 mm ID / ≈1.2 mm thick, for attachment only |
| 1 | Protected LiPo cell | ≤30 × 62 × 8 mm, single cell, with protection circuit |
| 1 | Charger/boost board | TP4056 or IP5306 class, USB-C input, fits the 18 × 24 mm charger bay |
| 1 | Slide switch | Fits the 14 mm switch slot in the right wall |
| 1 | Foam pad | Under the cell in the battery bay |

Never use a bare/unprotected cell, and never charge a swollen or
damaged cell. If you do not fit a battery, leave the bay empty and
power the ESP32 from its USB-C cutout — the same shell works either way.

## Dimensions and compatibility

- Case body: 76 × 98 mm; ≈25.7 mm overall thickness including the
  magnetic-ring pad and solid lid (shell ≈23.5 mm, cavity
  depth 19.5 mm). Dual USB-C holes in bottom wall, centres ±6.7 mm.
- Board: ESP32-S3 DevKitC-1 N8R2/N16R8, 44-pin (22/side), 57.15 × 27.94 mm, pin rows 53.34 mm, 25.40 mm between rows, dual USB-C side by side at short end, soldered headers protruding below PCB into pin channels (9.5 mm clearance under PCB) (item 1005013033169318), USB end down (−Y), PCB
  antenna at the top (+Y) in the antenna keep-out. Boards differ in
  length, connector, header height and antenna position — measure
  yours and adjust `board_w`, `board_l`, `cavity_depth` in the
  OpenSCAD source before printing.
- Battery bay: cell ≤62 × 30 × 8 mm across the top, clear of board/antenna. Charger bay:
  18 × 24 mm at the bottom right, its USB-C aligning with the second
  bottom-edge cutout. Switch slot: 14 mm, right wall.
- Magnetic ring pocket (phone face): 56.6 × 45.4 mm, 1.5 mm deep,
  plain pocket only. Glue the ring in; attachment depends on ring/adhesive.
- Antenna: keep the top of the cavity free of metal/battery/wiring.

## Printing

- PETG preferred (PLA for prototypes); 0.2 mm layers, 3 walls, 20%
  gyroid infill, no supports, brim optional.
- Shell: phone-facing side down. Lid: top face down.
- Print `shell.stl` + `lid.stl` only — not `assembly.stl` or
  `exploded.stl`.

## Assembly

1. Test-fit the 56 mm ring in the pocket, glue it into the glue
   channels, press flat, and check alignment against the phone
2. Fit the protected LiPo on a foam pad in the battery bay, the
   charger board in the charger bay (USB-C at the bottom cutout),
   and the switch in the right-wall slot.
3. Wire cell → charger/protection → switch → ESP32 5 V/VIN (or 3.3 V
   via a proper regulator — follow your charger board's
   instructions). Insulate every joint; route wires through the
   channel, clear of the antenna keep-out.
4. Lower the ESP32-S3 onto the centre shelf, header pins hanging in the side pin channels, dual USB-C aligned with the two bottom cutouts, antenna toward the top. Do not force pins against the shelf. Route an external antenna cable
   through the lid channel if used.
5. Snap the lid on (press evenly; a drop of glue or tape wrap if
   your printer runs loose).
6. Flash the relay firmware, then power from USB-C or switch the
   battery on and pick **PlaneChat Relay** in PlaneChat. Follow
   airline and crew instructions on Bluetooth in flight.

## Validation

```sh
python3 generate_stl.py && python3 generate_preview.py && python3 test_stl.py
```

## Limitations

Untested physical prototype: board fit, magnetic attachment strength
and radio range need physical testing. Do not rely on it to retain a
phone or ESP32 in a drop. The relay can read messages it forwards —
see [`../../../../docs/SECURITY.md`](../../../../docs/SECURITY.md).
