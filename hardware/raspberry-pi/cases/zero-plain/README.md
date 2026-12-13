

Labels: `[Raspberry Pi] [Pi Zero] [Case] [Plain]`

# PlaneChat Pi Zero Plain Case (non-MagSafe)

Slim pocket/desk case for a Raspberry Pi Zero 2 W running the PlaneChat Pi
relay ([`../raspberry-pi/relay/`](../../relay/README.md)) — same board as
[`../raspberry-pi/cases/zero-magsafe/`](../zero-magsafe/README.md) without the
phone ring, so better BLE range and half the width. Native PlaneChat apps
do not need this accessory.

![preview](preview.png)

## Dimensions / compatibility

- Board: Pi Zero 2 W, 65 × 30 mm (Pi Zero / Zero W share the outline; the
  original Zero has no Wi-Fi/BLE, so it cannot relay). Bosses at the
  standard 58 × 23 mm mounting-hole spacing (M2.5 self-tapping).
- Case: 40 × 74 × ~21 mm including lid antenna bump and foot pads (body
  ~16 mm); cavity depth 12 mm (board + soldered GPIO header; a tall HAT
  needs `cavity_depth` raised in the .scad).
- Ports on the +X edge: mini-HDMI, micro-USB OTG and micro-USB PWR cutouts
  in the lower wall band; microSD slot in the bottom edge; LED window in
  the OpenSCAD model. Port Y positions (`hdmi_y`, `usb_otg_y`, `usb_pwr_y`)
  are approximate — verify against your board and plugs before printing.
- Antenna keep-out: PCB antenna at the top (+Y) end; keep the top ~12 mm
  of the cavity and the lid bump free of metal and wiring.
- Snap-on slatted vent lid, board guide rails, lanyard loop, underside
  pads for stick-on rubber feet. Power via micro-USB PWR (5 V, ≥1 A).

Files: `shell.stl` + `lid.stl` to print; `assembly.stl` / `exploded.stl`
for viewing. Parametric source:
[`planechat_pi_zero_plain.scad`](planechat_pi_zero_plain.scad);
`generate_stl.py` regenerates the STLs (overlapping closed solids).

## Printing

PETG preferred (PLA prototypes); 0.2 mm layers, 3 walls, 20% gyroid, no
supports, brim optional. Shell floor down (foot pads print as shallow
discs), lid top face down. ~25–35 g filament.

## Assembly

1. Screw the Pi Zero 2 W onto the four bosses (M2.5), antenna end up,
   ports against the +X cutouts; insert the microSD card.
2. Snap the vent lid on; keep wiring out of the antenna keep-out.
3. Stick rubber feet on the underside pads if desk-mounting.
4. Power via micro-USB PWR, boot the relay, pick **PlaneChat Relay** in
   PlaneChat. Follow airline/crew Bluetooth rules in flight.

## Validation

```sh
python3 generate_stl.py && python3 generate_preview.py && python3 test_stl.py
```

## Limitations

Untested physical prototype: port alignment, snap fit and range need
physical testing. The relay can read messages it forwards — see
[`../../docs/SECURITY.md`](../../../../docs/SECURITY.md).
