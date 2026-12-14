# PlaneChat ESP32 Cases — Detailed Parts List, Wiring and Assembly (BOM)

> ESP32 section of the consolidated hardware lists:
> [`../BOM.md`](../BOM.md) · [hardware index](../README.md) ·
> direct product links and prices: [`PRODUCTS.md`](PRODUCTS.md)

One merged battery + USB-C design for all three cases (MagSafe,
plain, MacBook Pro 2020 shell) — there is no separate USB-only or
battery-only build, and no wireless-charging version. The MagSafe
case sticks to the phone with a magnetic ring; it does not charge
from the phone. Prices are AUD, checked 13 Dec 2026, parts-consumed,
**shipping excluded**; see [`PRODUCTS.md`](PRODUCTS.md) for every
part, price and direct link. **Required** = the build will not work
without it.

Common to all cases: native PlaneChat apps need none of this. This
hardware is only the optional ESP32 relay for web/Bluefy users, and
one relay serves everyone nearby.

ESP32 power draw (relay firmware, BLE advertising + a few
connections): roughly 60–120 mA average at 5 V (0.3–0.6 W), with
short transmit peaks of 300–500 mA. The battery, charger and boost
stage below are sized for those peaks.

---

## The merged battery + USB-C design

Print the battery shell/lid for your case:

| Case | Print | Basket total (shipping excluded) |
| --- | --- | --- |
| MagSafe | `shell.stl` + `lid.stl` (~27.5 mm thick) | **A$25.01** |
| Plain | `shell.stl` + `lid.stl` | **A$21.48** |
| MacBook Pro 2020 shell | `shell.stl` + `cover.stl` | **A$21.98** |

How power works:

- **Battery:** the internal LiPo feeds the MT3608 boost module
  (set to 5.0 V), through the power switch, into the ESP32 VIN/GND.
  Cable-free runtime ~6–8 h on the 1,000–1,100 mAh cell in the
  basket, ~12–16 h on a 2,000 mAh cell if it fits your case bay.
  Heavy use (many connections) shortens this; idle advertising
  lengthens it.
- **USB-C charging:** plug the USB-C cable into the TP4056 charger
  board to charge the cell. Align the board's USB-C port with the
  case cutout, or charge with the lid off.
- **USB-C flashing / bench power:** plug the cable into the ESP32's
  own USB-C port to flash firmware. Do this with the power switch
  **off**, so the boost output and USB 5 V never fight. Never
  connect USB power to the ESP32 while the switch is on unless your
  boards explicitly support load-sharing.

**Safety (read before building):**

- Use a **protected** LiPo cell and a TP4056 board **with
  protection** (Type-C + protection 2-in-1 variant) — never charge a
  bare cell without over-charge/over-discharge protection.
- Never puncture, bend, crush, or solder directly to a LiPo pouch.
  Use its pre-wired leads/JST connector, and check JST polarity with
  a multimeter before connecting (polarity varies by seller).
- Charge only with the specified USB input, on a non-flammable
  surface, and stop using the cell if it swells, gets hot, or is
  damaged. The TP4056's default 1 A charge rate is ~1C for a
  1,100 mAh cell; change the program resistor if you want it slower.
- Keep the cell away from the ESP32 antenna end and from sharp
  printed edges; pad it with foam tape so it cannot move or chafe.
- Follow airline rules for lithium batteries in cabin baggage; a DIY
  battery device may attract questions at security — be ready to
  explain and switch it off.

| # | Part | Qty | Spec | Price | Required | Where used |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | ESP32 DevKit board | 1 | ESP32-S3 DevKitC-1 N8R2/N16R8, 44-pin (22/side), 57.15 × 27.94 mm, pin rows 53.34 mm, 25.40 mm between rows, dual USB-C side by side at short end, soldered headers protruding below PCB into pin channels (9.5 mm clearance under PCB) (item 1005013033169318, select N8R2/N16R8 variant) | A$10.77 | Yes | The relay itself; powered via VIN/5 V pin from the boost stage |
| 2 | LiPo battery | 1 | 3.7 V, ~1,100 mAh in basket (1,000–2,000 mAh if it fits the bay), protected, JST-PH lead. Buy locally in AU | A$8.65 | Yes | Battery bay, foam-padded |
| 3 | TP4056 charger + protection board | 1 | USB-C in, **Type-C + protection (2-in-1)** variant, 1 A | A$0.56 | Yes | Charger bay; charges the cell. TP4056 alone outputs battery voltage — do not wire it straight to VIN/3V3 without the boost stage |
| 4 | MT3608 boost module | 1 | Adjustable boost; set output to **5.0 V** before connecting the ESP32 | A$1.40 | Yes | TP4056 OUT to switch to ESP32 VIN |
| 5 | Power switch | 1 | SPDT slide switch, SS-12D00 style; check current rating against relay peaks | A$0.10 consumed | Yes | Switch slot in case wall; between boost output and ESP32 VIN |
| 7 | JST-PH 2.0 pigtail | 1 | 2-pin, matching battery lead | A$1.01 | Recommended | Disconnectable battery connection to charger board |
| 8 | Hookup wire | ~20 cm | 26–28 AWG silicone, red/black | A$0.50 consumed | Yes | Battery to charger to boost to switch to ESP32 wiring channel |
| 11 | Filament (PETG) | ~65 g | 1.75 mm PETG preferred, PLA prototypes only | A$0.85 consumed | Yes | Printed shell + lid/cover |
| 12 | MagSafe accessory ring | 1 | 56 mm OD / ~46 mm ID; cheap rings are steel plate, not a magnet array — glue/shim and test hold | A$3.53 | MagSafe case only | Phone-face pocket; attaches case to phone |
| 15 | Screws M2 | 1 set | Cover screws | A$0.50 consumed | MacBook shell, optional but in basket | Cover retention; snap lip works without them |
| 16 | USB-C wall charger | 1 | 5 V, ≥1 A (20 W PD in PRODUCTS.md) | A$19.00 | Only if not owned | Charging power source; not in basket totals |
| 18 | External 2.4 GHz antenna + U.FL pigtail | 1 | Only for boards with U.FL/IPEX connector | A$1.96 | No | Lid antenna channel; improves range. Not in basket totals |

Wiring order: **LiPo → TP4056 (B+/B-) → TP4056 OUT+/OUT- → MT3608
in → MT3608 out (5.0 V) → switch → ESP32 VIN/GND**. Set the MT3608
output to 5.0 V with a multimeter before first connecting the
ESP32, and check polarity twice before first switch-on. Never feed
more than 5.5 V into VIN or more than 3.6 V into the 3V3 pin.

**Basket totals (parts-consumed, shipping excluded): MagSafe
A$25.01, plain A$21.48, MacBook Pro 2020 shell A$21.98** (+A$19
charger if not owned). Buying every pack/spool/tube from scratch
adds roughly A$20–25.

### Assembly

1. Flash firmware over USB first (switch off / battery not yet
   connected); test the relay before sealing the case.
2. MagSafe case only: glue the ring into the phone-face pocket,
   the glue cure.
3. Foam-pad the battery bay, seat the cell, route its lead through
   the wiring channel. No sharp edges against the pouch.
4. Mount the TP4056 and MT3608 boards in the charger/boost bay and
   the switch in the wall slot.
5. Wire LiPo → TP4056 → MT3608 → switch → VIN/GND. Check polarity
   twice; check 5.0 V at VIN with a multimeter if you have one.
6. Snap the lid/cover on, charge fully via the TP4056 USB-C port,
   switch on, and confirm **PlaneChat Relay** advertises and
   nothing gets warm while charging or running.

---

All three cases are untested physical prototypes: board fit, magnet
strength, heat and runtime need bench testing before relying on
them, especially on a flight.

> **Plane-allowed:** cabin-allowed build — battery ~3.7-4.07 Wh (well under 100 Wh), spare/loose batteries carry-on only never checked, installed relay off in cabin, do not charge/use as power bank on board, Bluetooth off for takeoff/landing or as crew direct. Full per-part notes in the PRODUCTS file for this build.
