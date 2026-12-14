
Labels: `[Raspberry Pi] [Pi 4/5] [Case] [PC] [USB-C] [Battery]`

# PlaneChat Pi PC Case (Pi 4 / Pi 5 desktop, USB-C + battery/UPS bay)

Desktop/PC-style enclosure for a Raspberry Pi 4 or Pi 5 running the
PlaneChat Pi relay ([`../../relay/`](../../relay/README.md)) as an
always-on home/school relay: roomy cavity, real airflow, screw-down
lid, feet. Native PlaneChat apps do not need this accessory.

**One merged design, no separate mains/battery variants:** USB-C mains
power **and** an optional battery/UPS bay under the raised board, with
a slide-switch slot in the −X wall. The bay is feasible without
breaking Pi 4/5 fit — board footprint, hole spacing and port positions
are unchanged; the board simply sits on a 12 mm shelf and the cavity
is deepened to suit. Leave the bay empty for mains-only use.

![preview](preview.png)

## Dimensions / compatibility

- Board: Pi 4 / Pi 5, approx. 85 × 56 mm. Tall bosses (12 mm shelf) at
  the standard 58 × 49 mm hole spacing (M2.5; note the columns are
  asymmetric — first column 3.5 mm from the microSD edge) raise the
  board over the battery bay. Pi 3 / earlier boards have a different
  port layout and will not line up with the cutouts.
- Case: 104 × 74 × ~49 mm including feet and fan ring (body ~43 mm);
  cavity depth 38 mm — battery bay + raised board + room for a tall
  heatsink, HAT, or NVMe base (Pi 5) under the lid. Check stacked
  height before printing.
- Battery/UPS bay (under board): pouch cell ≤ 58 × 48 × 9 mm between
  the bay walls/end stops, charger/UPS pocket at the −X end
  (≤ 48 × 12 mm) with divider stubs and a wiring gap, slide-switch
  slot (8 mm) in the −X wall with internal pocket rails, GPIO-side
  cable guide wall. Alternatively fit a UPS HAT in the cavity above
  the board instead of a bay cell — check total stack height either
  way, and pad any cell with foam so it cannot move or chafe.
- Ports (raised port band): USB-A ×2 + Ethernet bank on the +X edge;
  USB-C power, HDMI and audio/spare slots on the front (−Y) edge;
  microSD access slot on the −X edge. Pi 4 vs Pi 5 differ (Pi 4:
  3.5 mm audio, Pi 5: power button, RTC/PCIe connectors, relocated
  Ethernet LEDs) — the front slots are deliberately generous; verify
  `usb_c_x`, `hdmi_x`, `audio_x` in the .scad against your board, and
  use the front LED window / power-button pinhole positions as
  starting points only.
- Cooling: slatted vent lid, side vent band slots, and a 40 mm fan
  mount on the lid (ring + 4 bosses at 32 mm hole spacing, over the
  SoC area). A 40 × 40 × 10 mm 5 V fan screws on top; run it from GPIO
  5 V/GND or a fan header (Pi 5). Passive-only is fine for relay duty.
- Antenna keep-out: the Wi-Fi/BLE PCB antenna is at the board corner
  opposite the USB/Ethernet bank; keep metal, heatsinks, battery,
  charger board and cable bundles out of that corner zone
  (`antenna_keepout_l`) as far as the bay allows, and do not foil-line
  the lid.
- Lid: snap lip for alignment plus 4 × M3 screws into corner posts.
  Underside feet pads take stick-on rubber feet.

## Power (merged USB-C mains + battery/UPS)

- Mains (primary): USB-C power — Pi 4: 5 V/3 A; Pi 5: 5 V/5 A supply
  recommended. Bay stays empty.
- Battery/UPS (optional): protected cell(s) in the bay wired through a
  proper UPS/charge+boost board and the slide switch in series with
  the battery output. **Current rating is the catch:** the UPS output
  must genuinely deliver 5 V/3 A for a Pi 4, and a Pi 5 wants 5 A —
  most small UPS boards cannot do that, so treat Pi 5 as mains-only
  unless your UPS is rated for it, and expect short runtime / possible
  undervoltage warnings on battery either way. **Never wire a bare
  LiPo straight to the 5 V rail**, and only charge via the UPS/charger
  board; if it has no pass-through, switch the battery off while USB-C
  mains is plugged in.
- Battery safety: use protected cells, insulate terminals, keep cells
  away from screws/boss edges and heatsinks, never use or charge a
  swollen or damaged cell, and do not leave charging unattended.

## BOM

| Qty | Part | Notes |
|---|---|---|
| 1 | Printed shell + lid | `shell.stl`, `lid.stl` |
| 1 | Raspberry Pi 4 or Pi 5 + microSD | Relay image, see `../../relay/` |
| 4 | M2.5 self-tapping screws | Board to tall bosses |
| 4 | M3 screws | Lid corner posts |
| 1 | USB-C 5 V supply | Pi 4: 3 A; Pi 5: 5 A recommended |
| 0–1 | 40 × 40 × 10 mm 5 V fan + screws | Lid fan mount, 32 mm spacing |
| 0–1 | Protected LiPo pouch cell ≤ 58 × 48 × 9 mm | Battery use only; foam pad |
| 0–1 | UPS/charge+boost board ≤ 48 × 12 mm (or UPS HAT) | Must meet Pi current rating above |
| 0–1 | Small slide switch | Fits 8 mm −X wall slot; measure yours |
| 0–4 | Stick-on rubber feet | Underside pads |

Files: `shell.stl` + `lid.stl` to print; `assembly.stl` /
`exploded.stl` for viewing. Parametric source:
[`planechat_pi_pc.scad`](planechat_pi_pc.scad); `generate_stl.py`
regenerates the STLs (overlapping closed solids; most slicers union
them — the fan aperture is cut in the .scad export, while the STL lid
is slatted under the fan ring).

## Printing

PETG preferred (PLA may soften near a hot SoC/fan exhaust); 0.2 mm
layers, 3 walls, 20% gyroid, no supports (port/vent/switch bands
bridge as slots), brim optional. Shell feet-down, lid top face down
(fan ring up in use). ~100–130 g filament.

## Assembly

1. Battery use only: fit the protected cell in the bay (foam pad),
   UPS/charger board in the −X pocket (or UPS HAT above the board),
   switch in the −X wall slot; wire cell → UPS → switch → 5 V output,
   clear of the antenna keep-out corner. Test output
   voltage/polarity/current rating before connecting the Pi.
2. Screw the Pi onto the four tall bosses (M2.5), USB/Ethernet bank
   against the +X cutouts, front ports against the −Y slots; fit the
   microSD card.
3. Fit heatsink/HAT and route fan/power cables along the GPIO-side
   guide wall, clear of the antenna keep-out corner.
4. Mount the 40 mm fan on the lid ring (airflow into the case), snap
   the lid on and drive the 4 corner M3 screws — snug, not
   gorilla-tight.
5. Stick rubber feet on the underside pads, plug in USB-C power
   (and/or switch the battery on), boot the relay and pick
   **PlaneChat Relay** in PlaneChat.

## Validation

```sh
python3 generate_stl.py && python3 generate_preview.py && python3 test_stl.py
```

## Limitations

Untested physical prototype: port alignment (especially Pi 4 vs Pi 5
front edge), thermals, cell/UPS fit and battery runtime need physical
testing. The relay can read messages it forwards — see
[`../../../../docs/SECURITY.md`](../../../../docs/SECURITY.md).
