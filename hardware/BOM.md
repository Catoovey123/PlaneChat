# PlaneChat Hardware — Parts Lists (BOM)

Consolidated parts lists for both relay platforms. Prices are
approximate Australian dollars, single-unit hobby quantities, Dec 2026;
they vary a lot and must be rechecked live before buying.
**Required** = that build will not work without it.

Native PlaneChat apps need none of this. One relay (ESP32 **or** Pi)
serves everyone nearby.

- [ESP32](#esp32) — MagSafe / plain / MacBook cases; USB, Qi, battery
- [Raspberry Pi](#raspberry-pi) — Zero MagSafe / plain, PC case, relay

---

## ESP32

Firmware: [`esp32-relay/`](esp32-relay/README.md). Cases:
[`magsafe-esp32/`](magsafe-esp32/README.md),
[`esp32-plain-case/`](esp32-plain-case/README.md),
[`macbook-pro-2020-shell/`](macbook-pro-2020-shell/README.md).
Buying guide: [`magsafe-esp32/ALIEXPRESS.md`](magsafe-esp32/ALIEXPRESS.md).
Detailed per-version tables, wiring, assembly and safety:
[`magsafe-esp32/BOM.md`](magsafe-esp32/BOM.md).

ESP32 relay power draw: roughly 60–120 mA average at 5 V (0.3–0.6 W),
transmit peaks 300–500 mA. Every power option below is sized for that.

### ESP32 — common parts (all cases, all power versions)

| Part | Qty | Spec | Approx. | Required | Where used |
| --- | --- | --- | --- | --- | --- |
| ESP32 DevKit board | 1 | ~55 × 28 mm, USB-C preferred, PCB antenna at one end | A$8–15 | Yes | The relay itself |
| USB-C cable | 1 | Data-capable (flashing + power) | A$3–8 | Yes | Flashing firmware; USB power version |
| Filament (PETG) | 25–65 g | 1.75 mm PETG preferred, PLA prototypes only | A$2–4 | Yes | Printed shell + lid |
| Superglue or epoxy | 1 | Small tube | A$2–5 | MagSafe cases | Bonds MagSafe ring into pocket |
| External 2.4 GHz antenna + U.FL pigtail | 1 | Only for boards with U.FL/IPEX | A$3–6 | No | Lid antenna channel; improves range |

### ESP32 — USB power version

Cases: MagSafe `shell.stl`, plain `shell_usb.stl`, MacBook
`shell_usb.stl`. **Total roughly A$20–45.**

| Part | Qty | Spec | Approx. | Required | Where used |
| --- | --- | --- | --- | --- | --- |
| Common parts (above) | — | ESP32, cable, filament | A$13–27 | Yes | — |
| USB power source | 1 | 5 V, ≥1 A (charger, power bank, laptop) | A$0–15 | Yes | Powers ESP32 via case USB-C cutout |
| MagSafe accessory ring | 1 | 56 mm OD / ~46 mm ID / ~1.2 mm | A$2–5 | MagSafe case only | Phone-face pocket; attaches case to phone |
| Alignment magnet | 1 | ~14 × 5 × 1.5 mm neodymium | A$1–2 | No | Stops case rotating on phone |

### ESP32 — MagSafe/Qi-powered version

Case: MagSafe `shell_magsafe_power.stl` only. Powered **by the
charger puck/pad, not by the phone** (iPhones do not reverse-charge
accessories); does not charge the phone; generic Qi modules deliver
5 W max. **Total roughly A$30–55 plus puck.**

| Part | Qty | Spec | Approx. | Required | Where used |
| --- | --- | --- | --- | --- | --- |
| Common parts (above) | — | ESP32, cable (setup), filament (PETG required) | A$13–27 | Yes | — |
| Qi wireless receiver module | 1 | 5 V/1 A out, coil ≤48 mm, ferrite backing, pre-wired leads | A$4–9 | Yes | Coil pocket; puck field → 5 V to ESP32 VIN |
| MagSafe ring + alignment magnet | 1 + 1 | 56 mm ring; 14 × 5 mm magnet optional | A$3–7 | Yes / No | Aligns case and coil on puck |
| MagSafe puck or Qi pad | 1 | MagSafe 15 W or Qi ≥5 W, PSU ≥20 W for full speed | A$15–65 | Yes | The actual power source |
| Hookup wire | ~20 cm | 26–28 AWG silicone red/black | A$1 | Yes | Receiver 5 V → ESP32 VIN/GND |
| 470 µF capacitor + SS14 diode | 1 + 1 | ≥10 V low-ESR; 1 A Schottky | A$1 | Recommended | Rides transmit peaks; stops USB/Qi fighting |
| Kapton tape | 1 roll | 10–20 mm | A$2–4 | Recommended | Insulates coil/regulator joints |

### ESP32 — battery power version

Cases: MagSafe `shell_battery.stl`, plain `shell_battery.stl`,
MacBook `shell_battery.stl`. Runtime ~6–8 h (1,000 mAh) to
~12–16 h (2,000 mAh). **Total roughly A$35–65.** Read the LiPo
safety notes in [`magsafe-esp32/BOM.md`](magsafe-esp32/BOM.md) first:
protected cell only, never puncture/solder a pouch, airline rules.

| Part | Qty | Spec | Approx. | Required | Where used |
| --- | --- | --- | --- | --- | --- |
| Common parts (above) | — | ESP32, cable, filament | A$13–27 | Yes | — |
| LiPo battery | 1 | 3.7 V, 1,000–2,000 mAh, protected, JST-PH; fits case bay (check size per case) | A$8–18 | Yes | Battery bay, foam-padded. Buy locally in AU |
| Charger + boost board | 1 | IP5306 (USB-C in, 5 V/2 A out) **or** TP4056 + MT3608 boost at 5.0 V | A$3–7 | Yes | Charges cell, supplies 5 V to ESP32 VIN |
| Power switch | 1 | SPDT slide, ≥1 A (SS-12D00 style) | A$0.50–2 | Yes | Between boost output and ESP32 VIN |
| JST-PH pigtail, hookup wire, foam tape | 1 set | 2-pin JST-PH 2.0; 26–28 AWG; 1–2 mm foam | A$2–4 | Yes | Battery connection, wiring, cell padding |
| MagSafe ring + alignment magnet | 1 + 1 | 56 mm ring; magnet optional | A$3–7 | MagSafe case only | Phone-face pocket |
| Fuel gauge (MAX17048) | 1 | I2C LiPo gauge | A$5–9 | No | Accurate % readout |
| Kapton tape | 1 roll | 10–20 mm | A$2–4 | Recommended | Insulates joints/cell terminals |

### ESP32 — which power version?

| | USB | MagSafe/Qi-powered | Battery |
| --- | --- | --- | --- |
| Power source | USB cable | MagSafe puck / Qi pad | Internal LiPo |
| Runs stuck to phone | Yes (cable) | **No** — on puck | Yes, cable-free |
| Runtime | Unlimited | Unlimited on puck | ~6–16 h |
| Cases | MagSafe, plain, MacBook | MagSafe only | MagSafe, plain, MacBook |
| Difficulty | Easy | Medium (soldering, heat) | Medium (soldering, battery safety) |

---

## Raspberry Pi

Firmware: [`pi-relay/`](pi-relay/README.md) (BlueZ Python + systemd).
Cases: [`pi-zero-magsafe-case/`](pi-zero-magsafe-case/README.md),
[`pi-zero-plain-case/`](pi-zero-plain-case/README.md),
[`pi-pc-case/`](pi-pc-case/README.md).
Buying guide: [`pi-relay/ALIEXPRESS.md`](pi-relay/ALIEXPRESS.md) —
buy the Pi and microSD from an official AU reseller (AliExpress
boards are overpriced/clone-mixed); AliExpress only for accessories.

### Raspberry Pi — Zero 2 W build (MagSafe / plain cases)

**Total roughly A$70–120.**

| Part | Qty | Spec | Approx. | Required | Where used |
| --- | --- | --- | --- | --- | --- |
| Raspberry Pi Zero 2 WH | 1 | With GPIO header, official AU reseller (Pi Australia/Core Electronics) | A$32.75 | Yes | The relay itself |
| microSD card | 1 (+1 spare) | 64 GB A2, AU retailer — not AliExpress | A$15–25 | Yes | OS + relay service; spare imaged card recommended |
| Power supply | 1 | Official micro-USB 5 V/2.5 A, AU plug | A$15–20 | Yes | Powers Pi; weak supplies cause phantom faults |
| Case | 1 | Printed Pi Zero MagSafe or plain case, PETG | A$2–4 filament | Yes | [`pi-zero-magsafe-case/`](pi-zero-magsafe-case/README.md) / [`pi-zero-plain-case/`](pi-zero-plain-case/README.md) |
| Heatsink | 1 | Passive, Zero-sized | A$3–8 | Recommended | Thermal headroom in closed case |
| Cables/adapters | 1 set | Branded micro-USB power cable + micro-USB OTG adapter (UGREEN/Baseus); mini-HDMI for debug | A$5–15 | Yes | Power, USB peripherals, setup/debug |
| MagSafe ring | 1 | Magnet-array ring 56 mm (Baseus/Nillkin/ESR — not a steel plate) | A$5–10 | MagSafe case only | Case ring pocket; test hold/heat |
| UPS HAT | 1 | Waveshare UPS HAT (C) | A$30–45 | No | Graceful shutdown on power loss; check flight rules |

### Raspberry Pi — Pi 4/5 build (PC/desktop case)

Case: [`pi-pc-case/`](pi-pc-case/README.md) (fan mount, screw lid).
Only choose this if you already own the Pi or need the performance —
it is larger, hotter and hungrier than the Zero build.

| Part | Qty | Spec | Approx. | Required | Where used |
| --- | --- | --- | --- | --- | --- |
| Raspberry Pi 4 or 5 | 1 | 4 GB is plenty; official AU reseller | A$75–130 | Yes | The relay itself |
| microSD card | 1 (+1 spare) | 64 GB A2, AU retailer | A$15–25 | Yes | OS + relay service |
| Power supply | 1 | Pi 4: USB-C 5.1 V/3 A; Pi 5: USB-C 27 W 5.1 V/5 A official PSU | A$20–35 | Yes | Powers Pi |
| Case + cooling | 1 | Printed PC case; Pi 5 official Active Cooler, Pi 4 heatsinks/fan | A$5–25 | Yes | [`pi-pc-case/`](pi-pc-case/README.md) |
| Cable | 1 | Branded USB-C (UGREEN/Baseus), short and thick | A$5–10 | Yes | Power/peripherals |

### Raspberry Pi — which build?

| | Pi Zero 2 WH | Pi 4/5 |
| --- | --- | --- |
| Cases | Zero MagSafe, Zero plain | PC/desktop |
| Power | micro-USB 5 V/2.5 A | USB-C 3 A (Pi 4) / 27 W (Pi 5) |
| Best for | Portable relay, phone-back MagSafe case | Desk/home relay, already-owned Pi |
| Approx. total | A$70–120 | A$120–220 |

All hardware is untested physical prototypes: fit, magnet strength,
heat and runtime need bench testing before relying on them,
especially on a flight.
