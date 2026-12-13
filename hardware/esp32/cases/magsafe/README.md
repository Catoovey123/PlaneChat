# PlaneChat MagSafe ESP32 Case

Labels: `[ESP32] [Case] [MagSafe] [USB-C] [Qi] [Battery]`


The PlaneChat MagSafe ESP32 case is an optional 3D-printed accessory for
the web and Bluefy versions of PlaneChat. It holds one ESP32 relay board
and attaches to a MagSafe-compatible phone using a standard magnetic
ring.

Native PlaneChat applications communicate directly between devices and
do not require this accessory.

![PlaneChat MagSafe ESP32 case preview](preview.png)

## Purpose

A web page can connect to a Bluetooth Low Energy peripheral but cannot
advertise itself as one. The ESP32 in this case provides that peripheral
and relays PlaneChat messages between nearby web users.

One ESP32 relay can serve multiple nearby web users. Native PlaneChat
applications can also perform this relay function without additional
hardware.

## Versions and parts lists

Three versions, each with a full product/parts list (required parts,
quantities, specs, approximate cost, where each part is used) in
[`BOM.md`](../../BOM-detailed.md):

1. **Base (USB powered)** — `shell.stl` + `lid.stl`, ~20.5 mm thick,
   roughly A$20–45.
2. **MagSafe-powered** — `shell_magsafe_power.stl` +
   `lid_magsafe_power.stl`, ~24.5 mm. A Qi receiver coil in the case
   harvests power from a MagSafe puck/Qi pad. It is powered by the
   charger, not by the phone (iPhones do not reverse-charge
   accessories), and it does not charge the phone.
3. **Battery powered** — `shell_battery.stl` + `lid_battery.stl`,
   ~27.5 mm, internal LiPo with charger/boost board and switch,
   roughly 6–16 hours per charge depending on cell size. Read the
   battery safety notes in `BOM.md` before building.

## Files

| File | Purpose |
| --- | --- |
| [`BOM.md`](../../BOM-detailed.md) | Product/parts list for all three versions |
| [`shell.stl`](shell.stl) | Base case body; print this file |
| [`lid.stl`](lid.stl) | Base snap-on lid; print this file |
| [`shell_magsafe_power.stl`](shell_magsafe_power.stl) | MagSafe-powered shell (coil pocket, wiring channel, regulator bay, heat vents) |
| [`lid_magsafe_power.stl`](lid_magsafe_power.stl) | MagSafe-powered lid |
| [`shell_battery.stl`](shell_battery.stl) | Battery shell (battery bay, charger bay, switch slot) |
| [`lid_battery.stl`](lid_battery.stl) | Battery lid |
| [`assembly.stl`](assembly.stl) | Assembled base model for viewing only |
| [`assembly_magsafe_power.stl`](assembly_magsafe_power.stl) | Assembled MagSafe-powered model for viewing only |
| [`assembly_battery.stl`](assembly_battery.stl) | Assembled battery model for viewing only |
| [`exploded.stl`](exploded.stl) | Exploded model for viewing only |
| [`generate_preview.py`](generate_preview.py) | Preview render script |
| [`planechat_magsafe_esp32.scad`](planechat_magsafe_esp32.scad) | Parametric OpenSCAD source |
| [`generate_stl.py`](generate_stl.py) | STL generation script |
| [`test_stl.py`](test_stl.py) | STL validation script |
| [`preview.png`](preview.png) | Rendered preview |

Relay firmware is in [`../esp32/relay/`](../../relay/README.md).

The supplied STL files consist of overlapping closed solids. Most
slicers union these solids automatically. For a clean constructive solid
geometry mesh, export the model from OpenSCAD.

## Compatibility

### ESP32 board

The case is designed for a typical ESP32 DevKit measuring approximately
55 × 28 mm. Board variants differ in length, connector type, pin-header
height, and antenna position.

Before printing:

1. Measure the board length, width, and maximum component height.
2. Confirm whether the board uses USB-C or micro-USB.
3. Confirm the location of the PCB antenna.
4. Adjust `board_w`, `board_l`, and `cavity_depth` in the OpenSCAD
   source if required.
5. Export new STL files after changing the dimensions.

### MagSafe ring

The phone-facing side contains a recessed pocket for a standard MagSafe
accessory ring:

- Ring outside diameter: 56 mm
- Ring inside diameter: approximately 46 mm
- Ring thickness: approximately 1.2 mm
- Pocket dimensions: 56.6 × 45.4 mm
- Pocket depth: 1.5 mm

The pocket includes eight radial glue channels and four retention lips.
A separate 14 × 5 mm slot is provided for an alignment magnet.

The printed case does not attach magnetically by itself. A magnetic ring
must be glued into the pocket. Attachment strength depends on the ring,
adhesive, phone case, and alignment.

## Dimensions

- Case body: 76 × 98 × approximately 20.5 mm, including the antenna
  housing
- Internal cavity depth: 10.5 mm
- Lanyard loop projection: approximately 11 mm
- Intended board size: approximately 55 × 28 mm

## Design features

- Slide rails for the ESP32 board
- USB-C connector cutout
- Snap-on lid
- Ventilation slots
- LED window and reset pinhole in the OpenSCAD model
- Lanyard loop
- Recessed MagSafe ring pocket
- Alignment-magnet slot
- Antenna keep-out area at the top of the board cavity
- Lid channel for an optional external 2.4 GHz antenna or U.FL pigtail

The board antenna should face the top of the case. Metal components and
the phone body can reduce Bluetooth range. The external antenna channel
is optional and should be used only with a board that provides a suitable
antenna connector.

## Printing instructions

Recommended settings:

- Material: PETG preferred; PLA may be used for prototypes
- Layer height: 0.2 mm
- Walls: 3
- Infill: 20% gyroid
- Supports: none
- Brim: optional if corners lift
- Shell orientation: phone-facing side down
- Lid orientation: top face down
- Estimated filament use: 45–60 g

Print `shell.stl` and `lid.stl`. Do not print `assembly.stl` or
`exploded.stl` as functional parts.

## Assembly instructions

1. Print the shell and lid.
2. Test-fit the 56 mm MagSafe ring in the recessed pocket.
3. Apply superglue or epoxy to the glue channels.
4. Press the ring flat into the pocket and allow the adhesive to cure.
5. Install an alignment magnet in the slot below the ring if required.
6. Check the position and orientation against the phone before the
   adhesive fully sets.
7. Slide the ESP32 board into the case on the rails.
8. Align the USB connector with the case cutout.
9. Orient the board antenna toward the top of the case.
10. Route an external antenna cable through the lid channel if one is
    being used.
11. Snap the lid into place.
12. Flash the relay firmware from
    [`../esp32/relay/`](../../relay/README.md).
13. Power the ESP32 through USB-C.

The base design does not include a battery. For battery power use the
battery version in [`BOM.md`](../../BOM-detailed.md), which includes a charger and
protection circuit; never add a bare cell without one.

## Operating instructions

1. Power the ESP32 relay.
2. Open PlaneChat in Bluefy, Chrome, or Edge.
3. Select **Find nearby PlaneChat app**.
4. Select **PlaneChat Relay** from the Bluetooth device picker.
5. Wait for the connection confirmation before sending messages.

Follow airline and crew instructions concerning Bluetooth use during a
flight.

## Validation

Run the STL checks from this directory:

```sh
python3 test_stl.py
```

## Limitations

- The case is an untested physical prototype.
- Board fit, MagSafe attachment strength, and radio range require
  physical testing.
- The accessory should not be relied upon to retain a phone or ESP32
  during a drop.
- The ESP32 and phone radios may interfere with each other.
- The relay can read messages that it forwards. See
  [`../../docs/SECURITY.md`](../../../../docs/SECURITY.md).
- Firmware limitations are documented in
  [`../esp32/relay/README.md`](../../relay/README.md).
