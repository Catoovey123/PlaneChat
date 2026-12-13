# PlaneChat Hardware

Native PlaneChat apps need no extra hardware. Hardware relays are
optional infrastructure for web/Bluefy users (browsers cannot advertise
Bluetooth): **one** relay serves everyone nearby. In every app and the
web version, relay controls live behind **Settings → Bluetooth relay**
(status, Connect to relay, instructions).

There are two relay platforms. Pick one:

| | [ESP32](#esp32) | [Raspberry Pi](#raspberry-pi) |
| --- | --- | --- |
| Best for | Smallest, cheapest, battery/MagSafe cases | Home/desk relay, easier to update |
| Firmware | [`esp32-relay/`](esp32-relay/README.md) | [`pi-relay/`](pi-relay/README.md) |
| Parts list | [BOM.md#esp32](BOM.md#esp32) | [BOM.md#raspberry-pi](BOM.md#raspberry-pi) |
| Buying guide | [`magsafe-esp32/ALIEXPRESS.md`](magsafe-esp32/ALIEXPRESS.md) | [`pi-relay/ALIEXPRESS.md`](pi-relay/ALIEXPRESS.md) |
| Approx. total | A$20–65 depending on power version | A$70–120 (Zero 2 WH build) |

All cases are untested physical prototypes — measure your board/laptop
first. Each case folder has parametric OpenSCAD, STL files, a preview
image, print/assembly instructions and tests.

---

## ESP32

Firmware: [`esp32-relay/`](esp32-relay/README.md) — NimBLE sketch,
advertises as **PlaneChat Relay**, targeted notify, RAM
store-and-forward, nearby directory. Flash over USB, then power it
however the case version below specifies.

### ESP32 cases

| Case | Folder | Power versions | Parts |
| --- | --- | --- | --- |
| MagSafe | [`magsafe-esp32/`](magsafe-esp32/README.md) | USB · MagSafe/Qi-powered · battery | [BOM](magsafe-esp32/BOM.md) |
| Plain (non-MagSafe) | [`esp32-plain-case/`](esp32-plain-case/README.md) | USB · battery | [BOM](BOM.md#esp32) |
| MacBook Pro 2020 shell | [`macbook-pro-2020-shell/`](macbook-pro-2020-shell/README.md) | USB-C · battery (13″ lid-back, A2338/A2251/A2289) | [BOM](BOM.md#esp32) |

### ESP32 power versions

| Version | Power source | Runs stuck to phone | Runtime | Approx. total |
| --- | --- | --- | --- | --- |
| USB | USB-C cable, 5 V ≥1 A | Yes (cable attached) | Unlimited | A$20–45 |
| MagSafe/Qi-powered | MagSafe puck / Qi pad (not the phone) | No — runs on puck | Unlimited on puck | A$30–55 + puck |
| Battery | Internal LiPo 1,000–2,000 mAh | Yes, cable-free | ~6–16 h | A$35–65 |

Full per-version parts tables: [`magsafe-esp32/BOM.md`](magsafe-esp32/BOM.md)
and the consolidated [BOM.md](BOM.md#esp32).

### ESP32 buying notes

- AliExpress legitimacy check:
  [`magsafe-esp32/ALIEXPRESS.md`](magsafe-esp32/ALIEXPRESS.md).
  Electronics from established Choice stores are fine (e.g. ESP32
  DevKit, Stone's Store, ~US$6.40 — check Type-C/38-pin variant).
- Check the MagSafe ring is a real magnet array, not a steel plate.
- Verify Qi receiver modules are true Qi (5 W realistic).
- Buy LiPo cells locally in AU (shipping/capacity/protection risks).

---

## Raspberry Pi

Firmware: [`pi-relay/`](pi-relay/README.md) — BlueZ Python service,
systemd unit, optional relay key. Runs on Pi Zero 2 W (portable cases)
or Pi 4/5 (PC/desktop case).

### Raspberry Pi cases

| Case | Folder | Board | Notes |
| --- | --- | --- | --- |
| Pi Zero MagSafe | [`pi-zero-magsafe-case/`](pi-zero-magsafe-case/README.md) | Pi Zero 2 W | 56 mm MagSafe ring pocket |
| Pi Zero plain | [`pi-zero-plain-case/`](pi-zero-plain-case/README.md) | Pi Zero 2 W | Slim case |
| Pi PC/desktop | [`pi-pc-case/`](pi-pc-case/README.md) | Pi 4/5 | Fan mount, screw lid |

### Raspberry Pi parts (summary)

| Part | Spec | Approx. | Required |
| --- | --- | --- | --- |
| Raspberry Pi Zero 2 WH | With header, official AU reseller | A$32.75 | Yes |
| microSD card | 64 GB A2, AU retailer (not AliExpress) | A$15–25 | Yes |
| Power supply | Zero: micro-USB 5 V/2.5 A official PSU, AU plug | A$15–20 | Yes |
| Heatsink / case | Passive heatsink, or printed case above | A$5–15 | Recommended |
| Cables | Branded micro-USB power + OTG adapter (UGREEN/Baseus) | A$5–10 | Yes |
| MagSafe ring | Magnet-array ring (Baseus/Nillkin/ESR), MagSafe case only | A$5–10 | MagSafe case only |
| UPS HAT | Waveshare UPS HAT (C), graceful shutdown | A$30–45 | No |

Full tables, Pi 4/5 alternatives and legitimacy checks:
[BOM.md](BOM.md#raspberry-pi) and
[`pi-relay/ALIEXPRESS.md`](pi-relay/ALIEXPRESS.md). Buy the Pi and
microSD from an official AU reseller; AliExpress only for low-risk
accessories.
