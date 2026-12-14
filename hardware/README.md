# PlaneChat Hardware

Optional Bluetooth relays. Native PlaneChat apps need none of this; one
relay serves everyone nearby, mainly for web/Bluefy users.

Each build is one merged battery + USB design with one basket total
per case (parts-consumed, shipping excluded). The MagSafe cases
stick to the phone with a magnetic ring; they do not charge from
the phone.

## [ESP32]

Labels: `[ESP32]` `[Relay]` `[MagSafe]` `[Plain]` `[MacBook]` `[Battery]` `[USB-C]`

Folder: [`esp32/`](esp32/README.md) — relay firmware, MagSafe/plain/
MacBook Pro 2020 cases, [`BOM`](esp32/BOM.md) (MagSafe A$25.01,
plain A$21.48, MacBook A$21.98), [`products`](esp32/PRODUCTS.md).

## [Raspberry Pi]

Labels: `[Raspberry Pi]` `[Relay]` `[Pi Zero]` `[Pi 4/5]` `[MagSafe]` `[Plain]` `[PC]`

Folder: [`raspberry-pi/`](raspberry-pi/README.md) — relay, Pi Zero
MagSafe/plain cases, Pi PC case, [`BOM`](raspberry-pi/BOM.md)
(Pi Zero MagSafe A$151.51, Pi Zero plain A$147.98, Pi PC Pi 4
A$231.90 / Pi 5 A$263.79), [`products`](raspberry-pi/PRODUCTS.md).

All hardware is untested physical prototypes: fit, magnet strength,
heat and runtime need bench testing before relying on them.
