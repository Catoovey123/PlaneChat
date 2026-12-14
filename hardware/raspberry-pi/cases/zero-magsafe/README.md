
Labels: `[Raspberry Pi] [Pi Zero] [Case] [MagSafe] [USB] [Battery]`

# PlaneChat Pi Zero MagSafe Case (USB + battery, magnetic mount only)

Phone-back case for a Raspberry Pi Zero 2 W running the PlaneChat Pi relay
([`../../relay/`](../../relay/README.md)), attaching to a MagSafe phone with
a standard magnetic ring — the Pi equivalent of
[`../../../esp32/cases/magsafe/`](../../../esp32/cases/magsafe/README.md).
Native PlaneChat apps do not need this accessory.

**One merged design, no separate USB/battery variants:** a single
shell/lid with micro-USB PWR for mains power/charging **and** a
battery/UPS bay under the raised board, plus a slide-switch slot.
Leave the bay empty for USB-only use, or fit a cell + charge/boost
board for battery use — same print either way.

**The MagSafe ring is a magnetic mount only.** There is no Qi coil and
no wireless charging in this case: the ring (and alignment magnet)
just hold the case on the phone. Power is always wired — micro-USB
PWR and/or the internal battery. Do not put a Qi receiver coil in the
ring pocket; it would sit against the battery bay and phone with no
thermal or alignment provision.

![preview](preview.png)

## Dimensions / compatibility

- Board: Pi Zero 2 W, 65 × 30 mm (Pi Zero / Zero W share the outline; the
  original Zero has no Wi-Fi/BLE, so it cannot relay). Tall bosses
  (9 mm shelf) at the standard 58 × 23 mm hole spacing (M2.5
  self-tapping screws) raise the board over the battery bay.
- Case: 72 × 92 × ~31 mm including the MagSafe pad and lid antenna bump
  (body ~24 mm); cavity depth 20 mm (battery bay + raised board +
  soldered GPIO header clearance).
- Battery/UPS bay (under board, clear of the antenna end): pouch cell
  ≤ 28 × 33 × 7 mm between the bay walls/end stops, charger/UPS pocket
  at the −Y end for a small charge+boost board ≤ 28 × 14 mm, divider
  stubs with a centre wiring gap, slide-switch slot (9 mm) in the −Y
  end wall with internal pocket rails. Measure your cell/board before
  printing; pad the cell with foam so it cannot move or chafe. The
  wide shell leaves spare floor space beside the bay for cable slack.
- Board sits with its antenna end at the top (+Y) and ports on the +X
  edge, in the raised port band: mini-HDMI, micro-USB OTG and
  micro-USB PWR cutouts, microSD slot in the bottom edge. Port Y
  positions (`hdmi_y`, `usb_otg_y`, `usb_pwr_y` in the .scad) are
  approximate — check against your board and cable plugs before
  printing; fat micro-USB plugs may need the slots widened.
- MagSafe pocket on the phone face (magnetic mount only, no Qi):
  recessed seat for a standard ring, 56 mm OD / ~46 mm ID / ~1.2 mm
  thick (pocket 56.6 × 45.4 mm, 1.5 mm deep), 8 glue channels,
  4 retention lips, 14 × 5 mm alignment-magnet slot below the ring.
  The print does not attach by itself — glue the ring in.
- Antenna keep-out: the board's PCB antenna is at the top end,
  deliberately offset away from the ring centre; keep the top ~12 mm
  of the cavity and the lid bump free of metal, magnets, battery and
  wiring (the bay end stop marks the edge). The phone body and ring
  will still cost some BLE range versus the plain case.

## Power (merged USB + battery)

- USB-only: USB cable into the PWR micro-USB port (5 V, ≥1 A
  recommended for Zero 2 W); bay stays empty.
- Battery: protected single-cell LiPo in the bay wired through a
  proper charge+boost/UPS board (5 V output rated ≥1 A, ideally with
  pass-through charging) and the slide switch in series with the
  battery output. Feed the Pi from the boost output (GPIO 5 V/GND or a
  short lead to the PWR port) — **never wire a bare LiPo straight to
  the 5 V rail**, and only charge via the charger board (wired USB,
  never wirelessly — there is no Qi charging). If your board has no
  pass-through, switch the battery off while USB power is plugged in.
- Battery safety: use a protected cell, insulate terminals, keep the
  cell away from screws/boss edges, never use or charge a swollen or
  damaged cell, and do not leave charging unattended. A cell against a
  phone back also adds heat — check temperatures in use. Follow
  airline/crew rules for lithium batteries and Bluetooth in flight.

## BOM

| Qty | Part | Notes |
|---|---|---|
| 1 | Printed shell + lid | `shell.stl`, `lid.stl` |
| 1 | Raspberry Pi Zero 2 W + microSD | Relay image, see `../../relay/` |
| 1 | MagSafe ring 56/46 mm + alignment magnet | Magnetic mount only — no Qi coil |
| 4 | M2.5 self-tapping screws | Board to tall bosses |
| 1 | Micro-USB 5 V supply/cable (≥1 A) | Mains power / charging |
| 0–1 | Protected LiPo pouch cell ≤ 28 × 33 × 7 mm | Battery use only; foam pad |
| 0–1 | Charge+boost/UPS board ≤ 28 × 14 mm | 5 V out ≥1 A; pass-through preferred |
| 0–1 | Small slide switch | Fits 9 mm end-wall slot; measure yours |

Files: `shell.stl` + `lid.stl` to print; `assembly.stl` /
`exploded.stl` for viewing. Parametric source:
[`planechat_pi_zero_magsafe.scad`](planechat_pi_zero_magsafe.scad);
`generate_stl.py` regenerates the STLs (overlapping closed solids; most
slicers union them).

## Printing

PETG preferred (PLA prototypes); 0.2 mm layers, 3 walls, 20% gyroid, no
supports, brim optional. Shell phone-face down, lid top face down.
~50–65 g filament.

## Assembly

1. Test-fit and glue the 56 mm ring (and alignment magnet) into the
   pocket; check alignment on the phone before the adhesive sets.
2. Battery use only: fit the protected cell in the bay (foam pad),
   charger board in the −Y pocket, switch in the end-wall slot; wire
   cell → charger → switch → 5 V output, keeping wiring out of the
   antenna keep-out. Test output voltage/polarity before connecting
   the Pi.
3. Screw the Pi Zero 2 W onto the four tall bosses (M2.5), antenna end
   up, ports against the +X cutouts; insert the microSD card.
4. Snap the vent lid on. Route nothing through the antenna keep-out.
5. Power via micro-USB PWR (and/or switch the battery on), boot the
   relay service, pick **PlaneChat Relay** in PlaneChat.

## Validation

```sh
python3 generate_stl.py && python3 generate_preview.py && python3 test_stl.py
```

## Limitations

Untested physical prototype: port alignment, ring hold, cell/charger
fit and radio range (especially against a phone) need physical
testing. Do not rely on it to retain the Pi in a drop. The relay can
read messages it forwards — see
[`../../../../docs/SECURITY.md`](../../../../docs/SECURITY.md).
