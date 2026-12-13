# PlaneChat Hardware

Native PlaneChat apps need no extra hardware. Hardware relays are
optional infrastructure for web/Bluefy users (browsers cannot advertise
Bluetooth): one ESP32 or Raspberry Pi relay serves everyone nearby.
In every app and the web version, relay controls live behind
**Settings → Bluetooth relay** (status, Connect to relay, instructions).

## Relay firmware

| Relay | Folder | Notes |
| --- | --- | --- |
| ESP32 | [`esp32-relay/`](esp32-relay/README.md) | NimBLE sketch, targeted notify, RAM store-and-forward |
| Raspberry Pi | [`pi-relay/`](pi-relay/README.md) | BlueZ Python service, systemd unit, optional relay key |

## Case family

| Case | Folder | For |
| --- | --- | --- |
| ESP32 MagSafe | [`magsafe-esp32/`](magsafe-esp32/README.md) | USB, MagSafe/Qi-powered and battery versions; [BOM](magsafe-esp32/BOM.md) |
| ESP32 plain | [`esp32-plain-case/`](esp32-plain-case/README.md) | Non-MagSafe, USB + battery variants |
| Pi Zero MagSafe | [`pi-zero-magsafe-case/`](pi-zero-magsafe-case/README.md) | Pi Zero 2 W, 56 mm MagSafe ring pocket |
| Pi Zero plain | [`pi-zero-plain-case/`](pi-zero-plain-case/README.md) | Pi Zero 2 W slim case |
| Pi PC/desktop | [`pi-pc-case/`](pi-pc-case/README.md) | Pi 4/5, fan mount, screw lid |
| MacBook Pro 2020 shell | [`macbook-pro-2020-shell/`](macbook-pro-2020-shell/README.md) | 13-inch lid-back shell, ESP32 battery + USB-C versions |

Each case folder has parametric OpenSCAD, STL files, a preview image,
print/assembly instructions and tests. All are untested physical
prototypes — measure your board/laptop first.

## Buying parts

- ESP32 parts, AliExpress legitimacy check:
  [`magsafe-esp32/ALIEXPRESS.md`](magsafe-esp32/ALIEXPRESS.md)
  (electronics from established Choice stores are fine; check the
  MagSafe ring is a real magnet array not a steel plate, verify Qi
  modules are true Qi, buy LiPo cells locally).
- Pi parts, AliExpress legitimacy check:
  [`pi-relay/ALIEXPRESS.md`](pi-relay/ALIEXPRESS.md)
  (buy the Pi and microSD from an official AU reseller; AliExpress
  only for low-risk accessories).
