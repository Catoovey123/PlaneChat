
Labels: `[Raspberry Pi] [Pi 4/5] [Case] [PC] [USB-C] [Battery]`

# PlaneChat Pi PC Case (Pi 4 / Pi 5 desktop, USB-C + battery/UPS bay)

> **Simple design:** plain case, battery bay, board bay, USB power/charging hole(s) and one minimal battery switch slot only (essential to turn the battery off for a plane). No vents, lanyard, antenna bump, LED/reset holes or extra indents. MagSafe versions keep only the plain ring pocket. Solid lid — charge supervised, never in a bag.

Desktop/PC-style enclosure for a Raspberry Pi 4 or Pi 5 running the
PlaneChat Pi relay ([`../../relay/`](../../relay/README.md)) as an
always-on home/school relay: roomy cavity, real airflow, screw-down
lid. Native PlaneChat apps do not need this accessory.

**One merged design, no separate mains/battery variants:** USB-C mains
power **and** an optional battery/UPS bay under the raised board, with
a slide-switch slot in the −X wall. The bay is feasible without
breaking Pi 4/5 fit — board footprint, hole spacing and port positions
are unchanged; the board simply sits on a 12 mm shelf and the cavity
is deepened to suit. Leave the bay empty for mains-only use.

![preview](preview.png)

## Dimensions / compatibility

- Board sits in the plain bay walls (no screw bosses).
  the standard 58 × 49 mm hole spacing (M2.5; note the columns are
  asymmetric — first column 3.5 mm from the microSD edge) raise the
  board over the battery bay. Pi 3 / earlier boards have a different
  port layout and will not line up with the cutouts.
- Case: 104 × 74 × ~49 mm plain body ~43 mm;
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
- Ports: only the USB-C power/charging hole. Open the lid for other ports.
- Cooling: passive only, plain solid lid (no vents/fan mount). Keep charge supervised.
  5 V/GND or a fan header (Pi 5). Passive-only is fine for relay duty.
- Antenna keep-out: the Wi-Fi/BLE PCB antenna is at the board corner
  opposite the USB/Ethernet bank; keep metal, heatsinks, battery,
  charger board and cable bundles out of that corner zone
  (`antenna_keepout_l`) as far as the bay allows, and do not foil-line
  the lid.
- Lid: plain solid, snap lip only.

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
  away from sharp edges and heatsinks, never use or charge a
  swollen or damaged cell, and do not leave charging unattended.

## BOM

| Qty | Part | Notes |
|---|---|---|
| 1 | Printed shell + lid | `shell.stl`, `lid.stl` |
| 1 | Raspberry Pi 4 or Pi 5 + microSD | Relay image, see `../../relay/` |
| 1 | USB-C 5 V supply | Pi 4: 3 A; Pi 5: 5 A recommended |
| 0–1 | Protected LiPo pouch cell ≤ 58 × 48 × 9 mm | Battery use only; foam pad |
| 0–1 | UPS/charge+boost board ≤ 48 × 12 mm (or UPS HAT) | Must meet Pi current rating above |
| 0–1 | Small slide switch | Fits 8 mm −X wall slot; measure yours |

Files: `shell.stl` + `lid.stl` to print; `assembly.stl` /
`exploded.stl` for viewing. Parametric source:
[`planechat_pi_pc.scad`](planechat_pi_pc.scad); `generate_stl.py`
regenerates the STLs (overlapping closed solids; most slicers union
them — the fan aperture is cut in the .scad export, while the STL lid
is slatted under the fan ring).

## Printing

PETG preferred (PLA may soften near a hot SoC/fan exhaust); 0.2 mm
layers, 3 walls, 20% gyroid, no supports (port/switch bands
bridge as slots), brim optional. Shell flat-side down, lid top face down
(fan ring up in use). ~100–130 g filament.

## Assembly

1. Battery use only: fit the protected cell in the bay (foam pad),
   UPS/charger board in the −X pocket (or UPS HAT above the board),
   switch in the −X wall slot; wire cell → UPS → switch → 5 V output,
   clear of the antenna keep-out corner. Test output
   voltage/polarity/current rating before connecting the Pi.
2. Sit the Pi in the board bay
   against the +X cutouts, front ports against the −Y slots; fit the
   microSD card.
3. Fit heatsink/HAT and route fan/power cables along the GPIO-side
   guide wall, clear of the antenna keep-out corner.
4. Mount the 40 mm fan on the lid ring (airflow into the case), snap
   the lid on —
   gorilla-tight.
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
