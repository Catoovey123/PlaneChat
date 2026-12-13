

Labels: `[Raspberry Pi] [Pi 4/5] [Case] [PC]`

# PlaneChat Pi PC Case (Pi 4 / Pi 5 desktop)

Desktop/PC-style enclosure for a Raspberry Pi 4 or Pi 5 running the
PlaneChat Pi relay ([`../raspberry-pi/relay/`](../../relay/README.md)) as an always-on
home/school relay: roomy cavity, real airflow, screw-down lid, feet.
Native PlaneChat apps do not need this accessory.

![preview](preview.png)

## Dimensions / compatibility

- Board: Pi 4 / Pi 5, approx. 85 × 56 mm. Mounting bosses at the standard
  58 × 49 mm hole spacing (M2.5; note the columns are asymmetric — first
  column 3.5 mm from the microSD edge). Pi 3 / earlier boards have a
  different port layout and will not line up with the cutouts.
- Case: 104 × 74 × ~41 mm including feet and fan ring (body ~35 mm);
  cavity depth 30 mm — room for a tall heatsink, HAT, or NVMe base
  (Pi 5) under the lid. Check stacked height before printing.
- Ports (lower wall band): USB-A ×2 + Ethernet bank on the +X edge;
  USB-C power, HDMI and audio/spare slots on the front (−Y) edge; microSD
  access slot on the −X edge. Pi 4 vs Pi 5 differ (Pi 4: 3.5 mm audio,
  Pi 5: power button, RTC/PCIe connectors, relocated Ethernet LEDs) — the
  front slots are deliberately generous; verify `usb_c_x`, `hdmi_x`,
  `audio_x` in the .scad against your board, and use the front LED window /
  power-button pinhole positions as starting points only.
- Cooling: slatted vent lid, side vent band slots, and a 40 mm fan mount
  on the lid (ring + 4 bosses at 32 mm hole spacing, over the SoC area).
  A 40 × 40 × 10 mm 5 V fan screws on top; run it from GPIO 5 V/GND or a
  fan header (Pi 5). Passive-only is fine for relay duty.
- Antenna keep-out: the Wi-Fi/BLE PCB antenna is at the board corner
  opposite the USB/Ethernet bank; keep metal, heatsinks and cable bundles
  out of that corner zone (`antenna_keepout_l`) and do not foil-line the lid.
- Lid: snap lip for alignment plus 4 × M3 screws into corner posts.
  Underside feet pads take stick-on rubber feet.

Files: `shell.stl` + `lid.stl` to print; `assembly.stl` / `exploded.stl`
for viewing. Parametric source: [`planechat_pi_pc.scad`](planechat_pi_pc.scad);
`generate_stl.py` regenerates the STLs (overlapping closed solids; most
slicers union them — the fan aperture is cut in the .scad export, while the
STL lid is slatted under the fan ring).

## Printing

PETG preferred (PLA may soften near a hot SoC/fan exhaust); 0.2 mm layers,
3 walls, 20% gyroid, no supports (port/vent bands bridge as slots), brim
optional. Shell feet-down, lid top face down (fan ring up in use).
~90–120 g filament.

## Assembly

1. Screw the Pi onto the four bosses (M2.5), USB/Ethernet bank against the
   +X cutouts, front ports against the −Y slots; fit the microSD card.
2. Fit heatsink/HAT and route fan/power cables along the GPIO-side guide
   wall, clear of the antenna keep-out corner.
3. Mount the 40 mm fan on the lid ring (airflow into the case), snap the
   lid on and drive the 4 corner M3 screws — snug, not gorilla-tight.
4. Stick rubber feet on the underside pads, plug in USB-C power
   (Pi 4: 5 V/3 A; Pi 5: 5 V/5 A supply recommended), boot the relay and
   pick **PlaneChat Relay** in PlaneChat.

## Validation

```sh
python3 generate_stl.py && python3 generate_preview.py && python3 test_stl.py
```

## Limitations

Untested physical prototype: port alignment (especially Pi 4 vs Pi 5 front
edge), thermals and fan noise need physical testing. The relay can read
messages it forwards — see [`../../docs/SECURITY.md`](../../../../docs/SECURITY.md).
