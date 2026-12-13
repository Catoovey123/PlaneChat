# [ESP32] PlaneChat ESP32 — Parts List (BOM)

Labels: `[ESP32]` `[Relay]` `[MagSafe]` `[Plain]` `[MacBook]` `[USB-C]` `[Qi]` `[Battery]`

Firmware: [`relay/`](relay/README.md). Cases:

> Final cheapest-legit prices (13 Dec 2026, shipping excluded, FX US$1=A$1.53 +10% GST on AliExpress): USB MagSafe **A$26.17**, USB plain **A$18.96**, MagSafe/Qi **A$42.04** (+A$67 puck +A$19 adapter if not owned), battery MagSafe **A$40.09**, battery plain **A$32.88**, MacBook shell USB **A$19.46** / battery **A$33.38**. Every part/seller/link: [`ALIEXPRESS.md`](ALIEXPRESS.md).
[`cases/magsafe/`](cases/magsafe/README.md),
[`cases/plain/`](cases/plain/README.md),
[`cases/macbook-pro-2020-shell/`](cases/macbook-pro-2020-shell/README.md).
Buying guide: [`esp32/ALIEXPRESS.md`](ALIEXPRESS.md).
Detailed per-version tables, wiring, assembly and safety:
[`esp32/BOM-detailed.md`](BOM-detailed.md).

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
`shell_usb.stl`. **Total A$26.17 MagSafe / A$18.96 plain / A$19.46 MacBook** (parts-consumed, shipping excluded; +A$19 charger if not owned).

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
5 W max. **Total A$42.04 plus puck** (+A$67 puck +A$19 adapter = A$128.04 all-in).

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
~12–16 h (2,000 mAh). **Total A$40.09 MagSafe / A$32.88 plain / A$33.38 MacBook** (shipping excluded). Read the LiPo
safety notes in [`esp32/BOM-detailed.md`](BOM-detailed.md) first:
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
