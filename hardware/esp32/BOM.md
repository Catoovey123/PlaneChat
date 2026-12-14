# [ESP32] PlaneChat ESP32 — Parts List (BOM)

Labels: `[ESP32]` `[Relay]` `[MagSafe]` `[Plain]` `[MacBook]` `[USB-C]` `[Battery]`

Firmware: [`relay/`](relay/README.md). Cases:
[`cases/magsafe/`](cases/magsafe/README.md),
[`cases/plain/`](cases/plain/README.md),
[`cases/macbook-pro-2020-shell/`](cases/macbook-pro-2020-shell/README.md).
Direct product links and prices: [`PRODUCTS.md`](PRODUCTS.md).
Detailed wiring, assembly and safety: [`BOM-detailed.md`](BOM-detailed.md).

One merged battery + USB-C design for every case — there is no
separate USB-only or battery-only build. Print shell.stl + lid.stl for your case; the relay runs cable-free from the internal
LiPo, charges over USB-C through the TP4056 board, and flashes over
the ESP32's own USB-C port with the power switch off. The MagSafe
case sticks to the phone with a magnetic ring; it does not charge
from the phone.

> Basket totals (13 Dec 2026, parts-consumed, **shipping excluded**):
> MagSafe case **A$25.01**, plain case **A$21.48**, MacBook Pro 2020
> shell **A$21.98**. Add A$19 for a USB-C wall charger if you don't
> own one. Every part, price and direct link: [`PRODUCTS.md`](PRODUCTS.md).

ESP32 relay power draw: roughly 60–120 mA average at 5 V (0.3–0.6 W),
transmit peaks 300–500 mA. Runtime ~6–8 h on the 1,000–1,100 mAh
cell in the basket; a 2,000 mAh cell (if it fits your case bay)
roughly doubles that. Read the LiPo safety notes in
[`BOM-detailed.md`](BOM-detailed.md) first: protected cell only,
never puncture or solder a pouch, airline rules.

### ESP32 — merged battery + USB-C basket (all cases)

| Part | Qty | Spec | Price | Cases |
| --- | --- | --- | --- | --- |
| ESP32 DevKit board | 1 | ESP32-S3 DevKitC-1 N8R2/N16R8, 44-pin (22/side), 57.15 × 27.94 mm, pin rows 53.34 mm, 25.40 mm between rows, dual USB-C side by side at short end, soldered headers protruding below PCB into pin channels (9.5 mm clearance under PCB) | A$10.77 | All |
| LiPo battery | 1 | 3.7 V, ~1,100 mAh, protected, JST-PH; check size vs case bay. Buy locally in AU | A$8.65 | All |
| TP4056 charger + protection board | 1 | USB-C in, **Type-C + protection (2-in-1)** variant | A$0.56 | All |
| MT3608 boost module | 1 | Adjustable boost, set to 5.0 V before connecting the ESP32 | A$1.40 | All |
| Power switch | 1 | SPDT slide (SS-12D00 style), check current rating | A$0.10 consumed | All |
| Filament (PETG) | ~65 g | 1.75 mm PETG preferred, PLA prototypes only | A$0.85 consumed | All |
| Screws M2 | 1 set | Cover screws; snap lip works without them | A$0.50 consumed | MacBook only |

Optional, not in the totals: USB-C wall charger A$19.00, MAX17048
external antenna + U.FL pigtail A$1.96 (only for
boards with U.FL/IPEX) — see [`PRODUCTS.md`](PRODUCTS.md).

### ESP32 — basket total per case

| Case | Print | Total (shipping excluded) |
| --- | --- | --- |
| MagSafe | `shell.stl` + `lid.stl` | **A$25.01** |
| Plain | `shell.stl` + `lid.stl` | **A$21.48** |
| MacBook Pro 2020 shell | `shell.stl` + `cover.stl` | **A$21.98** |

Totals are parts-consumed cost; buying every pack/spool/tube from
scratch adds roughly A$20–25. All hardware is untested physical
prototypes: fit, magnet strength, heat and runtime need bench
testing before relying on them, especially on a flight.

> **Plane-allowed:** cabin-allowed build — battery ~3.7-4.07 Wh (well under 100 Wh), spare/loose batteries carry-on only never checked, installed relay off in cabin, do not charge/use as power bank on board, Bluetooth off for takeoff/landing or as crew direct. Full per-part notes in the PRODUCTS file for this build.
