# [Raspberry Pi] PlaneChat Raspberry Pi — Parts List (BOM)

Labels: `[Raspberry Pi]` `[Relay]` `[Pi Zero]` `[MagSafe]` `[Plain]` `[PC]`

Firmware: [`relay/`](relay/README.md) (BlueZ Python + systemd).
Cases: [`cases/zero-magsafe/`](cases/zero-magsafe/README.md),
[`cases/zero-plain/`](cases/zero-plain/README.md),
[`cases/pc/`](cases/pc/README.md).
Direct product links and prices: [`PRODUCTS.md`](PRODUCTS.md) —
buy the Pi, microSD and UPS from an official AU reseller
(AliExpress boards are overpriced/clone-mixed and AliExpress
microSD cards have documented false capacities); AliExpress only
for low-risk accessories.

One merged battery + USB design for the portable Pi Zero build:
the basket includes both the UPS HAT battery and the official USB
power supply, so the relay runs from USB power, rides through
power loss on the UPS, and shuts down gracefully. The Pi PC case
is a desk build on USB power only (no battery/UPS in its basket).
The MagSafe case sticks to the phone with a magnetic ring; it does
not charge from the phone.

> Basket totals (13 Dec 2026, parts-consumed, **shipping
> excluded**): Pi Zero MagSafe **A$151.51**, Pi Zero plain
> **A$147.98**, Pi PC with Pi 4 4 GB **A$231.90** (Pi 5 4 GB
> variant **A$263.79**). Every part, price and direct link:
> [`PRODUCTS.md`](PRODUCTS.md).

### Raspberry Pi — Zero 2 WH build (MagSafe / plain cases, battery + USB)

**Total A$151.51 MagSafe / A$147.98 plain** (parts-consumed,
shipping excluded; the 64 GB A2 microSD alone is A$55 in current AU
listings, and a spare imaged card is +A$55).

| Part | Qty | Spec | Price | Required | Where used |
| --- | --- | --- | --- | --- | --- |
| Raspberry Pi Zero 2 WH | 1 | With GPIO header pre-soldered, official AU reseller | A$34.85 | Yes | The relay itself; header needed for UPS HAT pogo pins |
| microSD card | 1 (+1 spare) | 64 GB A2, AU retailer — not AliExpress | A$55.00 | Yes | OS + relay service; spare imaged card recommended |
| UPS HAT with battery | 1 | Waveshare UPS HAT for Pi Zero, 1,000 mAh class, I2C; confirm battery included | A$39.65 | Yes | Battery for the merged design; graceful shutdown on power loss. Road transport only, check flight rules |
| Power supply (USB) | 1 | Official micro-USB 5.1 V/2.5 A, AU plug, cable attached | A$13.79 | Yes | USB power/charging; weak supplies cause phantom faults |
| Heatsink | 1 | Passive, Zero-sized; check height vs lid and UPS stack | A$4.19 | Recommended | Thermal headroom in closed case |
| Cables/adapters kit | 1 set | 3-in-1 kit: header + micro-USB OTG adapter + mini-HDMI adapter | A$3.50 | Yes | USB peripherals, setup/debug |
| Screws M2.5 | 1 set | Board screws, self-tapping into printed bosses | A$0.50 consumed | Yes | Board retention |

Fit warning: the printed Zero cases were not designed around a UPS
HAT stack, so UPS fit inside the case (lid height, pogo-pin
contact, heat) is untested — bench-test before relying on it, and
expect to run the HAT under the board or with the lid spaced if it
does not close.

### Raspberry Pi — Pi 4/5 build (PC/desktop case, USB power)

Case: [`cases/pc/`](cases/pc/README.md) (plain solid lid).
Only choose this if you already own the Pi or need the performance
— it is larger, hotter and hungrier than the Zero build. **Total
A$231.90 with Pi 4 4 GB / A$263.79 with Pi 5 4 GB**
(parts-consumed, shipping excluded).

| Part | Qty | Spec | Price | Required | Where used |
| --- | --- | --- | --- | --- | --- |
| Raspberry Pi 4 Model B 4 GB (or Pi 5 4 GB variant) | 1 | Official AU reseller | A$162.20 (Pi 5: A$178.42) | Yes | The relay itself |
| microSD card | 1 (+1 spare) | 64 GB A2, AU retailer | A$55.00 | Yes | OS + relay service |
| Power supply (USB) | 1 | Pi 4: official USB-C 5.1 V/3 A; Pi 5: official USB-C 27 W 5.1 V/5 A; cable attached | A$11.90 (Pi 5: A$21.07) | Yes | Powers Pi; no separate USB-C cable needed |
| Cooling | 1 | Pi 4: large heatsink (passive, no fan mount); Pi 5: official Active Cooler | A$2.30 (Pi 5: A$8.80) | Yes | Thermal headroom in closed case |
| Screws M2.5 + M3 | 1 set | Board + lid screws | A$0.50 consumed | Yes | Board and lid retention |

### Raspberry Pi — which build?

| | Pi Zero 2 WH | Pi 4/5 PC |
| --- | --- | --- |
| Cases | Zero MagSafe, Zero plain | PC/desktop |
| Power | Battery (UPS HAT) + official micro-USB supply | Official USB-C supply |
| Best for | Portable relay, phone-back MagSafe case | Desk/home relay, already-owned Pi |
| Total (13 Dec 2026, shipping excluded) | A$147.98-151.51 | A$231.90 (Pi 4) / A$263.79 (Pi 5) |

All hardware is untested physical prototypes: fit, magnet
strength, heat and runtime need bench testing before relying on
them, especially on a flight.

> **Plane-allowed:** cabin-allowed build — battery ~3.7-4.07 Wh (well under 100 Wh), spare/loose batteries carry-on only never checked, installed relay off in cabin, do not charge/use as power bank on board, Bluetooth off for takeoff/landing or as crew direct. Full per-part notes in the PRODUCTS file for this build.
