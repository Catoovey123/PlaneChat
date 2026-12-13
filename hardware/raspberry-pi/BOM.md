# [Raspberry Pi] PlaneChat Raspberry Pi — Parts List (BOM)

Labels: `[Raspberry Pi]` `[Relay]` `[Pi Zero]` `[MagSafe]` `[Plain]` `[PC]`

Firmware: [`relay/`](relay/README.md) (BlueZ Python + systemd).

> Final cheapest-legit prices (13 Dec 2026, shipping excluded, FX US$1=A$1.53 +10% GST on AliExpress): Pi Zero MagSafe **A$118.01**, Pi Zero plain **A$112.48**, Pi PC Pi 4 4GB **A$246.73** / Pi 5 4GB **A$264.79**. Every part/seller/link: [`ALIEXPRESS.md`](ALIEXPRESS.md).
Cases: [`cases/zero-magsafe/`](cases/zero-magsafe/README.md),
[`cases/zero-plain/`](cases/zero-plain/README.md),
[`cases/pc/`](cases/pc/README.md).
Buying guide: [`raspberry-pi/ALIEXPRESS.md`](ALIEXPRESS.md) —
buy the Pi and microSD from an official AU reseller (AliExpress
boards are overpriced/clone-mixed); AliExpress only for accessories.

### Raspberry Pi — Zero 2 W build (MagSafe / plain cases)

**Total A$118.01 MagSafe / A$112.48 plain** (parts-consumed, shipping excluded; 64GB A2 microSD alone is A$55 in current AU listings).

| Part | Qty | Spec | Approx. | Required | Where used |
| --- | --- | --- | --- | --- | --- |
| Raspberry Pi Zero 2 WH | 1 | With GPIO header, official AU reseller (Pi Australia/Core Electronics) | A$32.75 | Yes | The relay itself |
| microSD card | 1 (+1 spare) | 64 GB A2, AU retailer — not AliExpress | A$15–25 | Yes | OS + relay service; spare imaged card recommended |
| Power supply | 1 | Official micro-USB 5 V/2.5 A, AU plug | A$15–20 | Yes | Powers Pi; weak supplies cause phantom faults |
| Case | 1 | Printed Pi Zero MagSafe or plain case, PETG | A$2–4 filament | Yes | [`cases/zero-magsafe/`](cases/zero-magsafe/README.md) / [`cases/zero-plain/`](cases/zero-plain/README.md) |
| Heatsink | 1 | Passive, Zero-sized | A$3–8 | Recommended | Thermal headroom in closed case |
| Cables/adapters | 1 set | Branded micro-USB power cable + micro-USB OTG adapter (UGREEN/Baseus); mini-HDMI for debug | A$5–15 | Yes | Power, USB peripherals, setup/debug |
| MagSafe ring | 1 | Magnet-array ring 56 mm (Baseus/Nillkin/ESR — not a steel plate) | A$5–10 | MagSafe case only | Case ring pocket; test hold/heat |
| UPS HAT | 1 | Waveshare UPS HAT (C) | A$30–45 | No | Graceful shutdown on power loss; check flight rules |

### Raspberry Pi — Pi 4/5 build (PC/desktop case)

Case: [`cases/pc/`](cases/pc/README.md) (fan mount, screw lid).
Only choose this if you already own the Pi or need the performance —
it is larger, hotter and hungrier than the Zero build.

| Part | Qty | Spec | Approx. | Required | Where used |
| --- | --- | --- | --- | --- | --- |
| Raspberry Pi 4 or 5 | 1 | 4 GB is plenty; official AU reseller | A$75–130 | Yes | The relay itself |
| microSD card | 1 (+1 spare) | 64 GB A2, AU retailer | A$15–25 | Yes | OS + relay service |
| Power supply | 1 | Pi 4: USB-C 5.1 V/3 A; Pi 5: USB-C 27 W 5.1 V/5 A official PSU | A$20–35 | Yes | Powers Pi |
| Case + cooling | 1 | Printed PC case; Pi 5 official Active Cooler, Pi 4 heatsinks/fan | A$5–25 | Yes | [`cases/pc/`](cases/pc/README.md) |
| Cable | 1 | Branded USB-C (UGREEN/Baseus), short and thick | A$5–10 | Yes | Power/peripherals |

### Raspberry Pi — which build?

| | Pi Zero 2 WH | Pi 4/5 |
| --- | --- | --- |
| Cases | Zero MagSafe, Zero plain | PC/desktop |
| Power | micro-USB 5 V/2.5 A | USB-C 3 A (Pi 4) / 27 W (Pi 5) |
| Best for | Portable relay, phone-back MagSafe case | Desk/home relay, already-owned Pi |
| Total (13 Dec 2026) | A$112.48–118.01 | A$246.73 (Pi 4) / A$264.79 (Pi 5) |

All hardware is untested physical prototypes: fit, magnet strength,
heat and runtime need bench testing before relying on them,
especially on a flight.
