
Labels: `[Raspberry Pi] [Pi Zero] [Case] [Plain] [USB] [Battery]`

# PlaneChat Pi Zero Plain Case (non-MagSafe, USB + battery)

> **Simple design:** plain case, battery bay, board bay, USB power/charging hole(s) and one minimal battery switch slot only (essential to turn the battery off for a plane). No vents, lanyard, antenna bump, LED/reset holes or extra indents. MagSafe versions keep only the plain ring pocket. Solid lid — charge supervised, never in a bag.

Pocket/desk case for a Raspberry Pi Zero 2 W running the PlaneChat Pi
relay ([`../../relay/`](../../relay/README.md)) — same board as
[`../zero-magsafe/`](../zero-magsafe/README.md) without the phone ring,
so better BLE range and half the width. Native PlaneChat apps do not
need this accessory.

**One merged design, no separate USB/battery variants:** a single
shell/lid with micro-USB PWR for mains power/charging **and** a
battery/UPS bay under the raised board, plus a slide-switch slot.
Leave the bay empty for USB-only use, or fit a cell + charge/boost
board for battery use — same print either way.

![preview](preview.png)

## Dimensions / compatibility

- Board: Pi Zero 2 W, 65 × 30 mm (Pi Zero / Zero W share the outline; the
- Board sits in the plain bay walls (no screw bosses).
  (9 mm shelf) at the standard 58 × 23 mm mounting-hole spacing
  (M2.5 self-tapping) raise the board over the battery bay.
- Case: 40 × 84 × ~30 mm including solid lid and foot pads (body
  ~24 mm); cavity depth 20 mm (battery bay + raised board + soldered
  GPIO header clearance).
- Battery/UPS bay (under board, clear of the antenna end): pouch cell
  ≤ 28 × 33 × 7 mm between the bay walls/end stops, charger/UPS pocket
  at the −Y end for a small charge+boost board ≤ 28 × 14 mm, divider
  stubs with a centre wiring gap, slide-switch slot (9 mm) in the −Y
  end wall with internal pocket rails. Measure your cell/board before
  printing; pad the cell with foam so it cannot move or chafe.
- Ports on the +X edge, in the raised port band: mini-HDMI, micro-USB
  OTG and micro-USB PWR cutouts; microSD slot in the bottom edge; LED
  window in the OpenSCAD model. Port Y positions (`hdmi_y`, `usb_otg_y`,
  `usb_pwr_y`) are approximate — verify against your board and plugs
  before printing.
- Antenna keep-out: PCB antenna at the top (+Y) end; keep the top
  ~12 mm of the cavity free of metal, battery and
  wiring (the bay end stop marks the edge).
  plain underside.

## Power (merged USB + battery)

- USB-only: power via micro-USB PWR (5 V, ≥1 A); bay stays empty.
- Battery: protected single-cell LiPo in the bay wired through a
  proper charge+boost/UPS board (5 V output rated ≥1 A, ideally with
  pass-through charging) and the slide switch in series with the
  battery output. Feed the Pi from the boost output (GPIO 5 V/GND or a
  short lead to the PWR port) — **never wire a bare LiPo straight to
  the 5 V rail**, and only charge via the charger board. If your board
  has no pass-through, switch the battery off while USB power is
  plugged in.
- Battery safety: use a protected cell, insulate terminals, keep the
  cell away from sharp edges, never use or charge a swollen or
  damaged cell, and do not leave charging unattended. Follow
  airline/crew rules for lithium batteries and Bluetooth in flight.

## BOM

| Qty | Part | Notes |
|---|---|---|
| 1 | Printed shell + lid | `shell.stl`, `lid.stl` |
| 1 | Raspberry Pi Zero 2 W + microSD | Relay image, see `../../relay/` |
| 0–1 | Protected LiPo pouch cell ≤ 28 × 33 × 7 mm | Battery use only; foam pad |
| 0–1 | Charge+boost/UPS board ≤ 28 × 14 mm | 5 V out ≥1 A; pass-through preferred |
| 0–1 | Small slide switch | Fits 9 mm end-wall slot; measure yours |

Files: `shell.stl` + `lid.stl` to print; `assembly.stl` /
`exploded.stl` for viewing. Parametric source:
[`planechat_pi_zero_plain.scad`](planechat_pi_zero_plain.scad);
`generate_stl.py` regenerates the STLs (overlapping closed solids).

## Printing

PETG preferred (PLA prototypes); 0.2 mm layers, 3 walls, 20% gyroid, no
supports, brim optional. Shell floor down (foot pads print as shallow
discs), lid top face down. ~35–45 g filament.

## Assembly

1. Battery use only: fit the protected cell in the bay (foam pad),
   charger board in the −Y pocket, switch in the end-wall slot; wire
   cell → charger → switch → 5 V output, keeping wiring out of the
   antenna keep-out. Test output voltage/polarity before connecting
   the Pi.
2. Sit the Pi Zero 2 W in the board bay, antenna end
   up, ports against the +X cutouts; insert the microSD card.
3. Snap the plain solid lid on; stick rubber feet on the underside pads if
   desk-mounting.
4. Power via micro-USB PWR (and/or switch the battery on), boot the
   relay, pick **PlaneChat Relay** in PlaneChat.

## Validation

```sh
python3 generate_stl.py && python3 generate_preview.py && python3 test_stl.py
```

## Limitations

Untested physical prototype: port alignment, snap fit, cell/charger
fit and range need physical testing. The relay can read messages it
forwards — see [`../../../../docs/SECURITY.md`](../../../../docs/SECURITY.md).
