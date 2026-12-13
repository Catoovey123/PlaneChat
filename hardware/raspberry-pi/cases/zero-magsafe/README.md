

Labels: `[Raspberry Pi] [Pi Zero] [Case] [MagSafe]`

# PlaneChat Pi Zero MagSafe Case

Phone-back case for a Raspberry Pi Zero 2 W running the PlaneChat Pi relay
([`../raspberry-pi/relay/`](../../relay/README.md)), attaching to a MagSafe phone with
a standard magnetic ring — the Pi equivalent of
[`../esp32/cases/magsafe/`](../../../esp32/cases/magsafe/README.md). Native PlaneChat apps do
not need this accessory.

![preview](preview.png)

## Dimensions / compatibility

- Board: Pi Zero 2 W, 65 × 30 mm (Pi Zero / Zero W share the outline; the
  original Zero has no Wi-Fi/BLE, so it cannot relay). Mounting bosses at
  the standard 58 × 23 mm hole spacing (M2.5 self-tapping screws).
- Case: 72 × 92 × ~22 mm including the MagSafe pad and lid antenna bump
  (body ~17 mm); cavity depth 13 mm (board + soldered GPIO header, or a
  low-profile HAT — measure yours).
- Board sits with its antenna end at the top (+Y) and ports on the +X edge:
  mini-HDMI, micro-USB OTG and micro-USB PWR cutouts in the lower wall band,
  microSD slot in the bottom edge. Port Y positions (`hdmi_y`, `usb_otg_y`,
  `usb_pwr_y` in the .scad) are approximate — check against your board and
  cable plugs before printing; fat micro-USB plugs may need the slots widened.
- MagSafe pocket on the phone face: recessed seat for a standard ring,
  56 mm OD / ~46 mm ID / ~1.2 mm thick (pocket 56.6 × 45.4 mm, 1.5 mm
  deep), 8 glue channels, 4 retention lips, 14 × 5 mm alignment-magnet
  slot below the ring. The print does not attach by itself — glue the ring in.
- Antenna keep-out: the board's PCB antenna is at the top end, deliberately
  offset away from the ring centre; keep the top ~12 mm of the cavity and
  the lid bump free of metal, magnets and wiring. The phone body and ring
  will still cost some BLE range versus the plain case.
- Power: USB cable into the PWR micro-USB port (5 V, ≥1 A recommended for
  Zero 2 W). No battery or Qi variant — see the ESP32 cases for those.

Files: `shell.stl` + `lid.stl` to print; `assembly.stl` / `exploded.stl`
for viewing. Parametric source:
[`planechat_pi_zero_magsafe.scad`](planechat_pi_zero_magsafe.scad);
`generate_stl.py` regenerates the STLs (overlapping closed solids; most
slicers union them).

## Printing

PETG preferred (PLA prototypes); 0.2 mm layers, 3 walls, 20% gyroid, no
supports, brim optional. Shell phone-face down, lid top face down.
~45–60 g filament.

## Assembly

1. Test-fit and glue the 56 mm ring (and alignment magnet) into the pocket;
   check alignment on the phone before the adhesive sets.
2. Screw the Pi Zero 2 W onto the four bosses (M2.5), antenna end up,
   ports against the +X cutouts; insert the microSD card.
3. Snap the vent lid on. Route nothing through the antenna keep-out.
4. Power via micro-USB PWR, boot the relay service, pick
   **PlaneChat Relay** in PlaneChat. Follow airline/crew Bluetooth rules.

## Validation

```sh
python3 generate_stl.py && python3 generate_preview.py && python3 test_stl.py
```

## Limitations

Untested physical prototype: port alignment, ring hold and radio range
(especially against a phone) need physical testing. Do not rely on it to
retain the Pi in a drop. The relay can read messages it forwards — see
[`../../docs/SECURITY.md`](../../../../docs/SECURITY.md).
