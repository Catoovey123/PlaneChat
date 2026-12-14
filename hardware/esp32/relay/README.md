# PlaneChat ESP32 Relay

Labels: `[ESP32] [Relay] [Firmware]`


Optional Bluetooth relay so web/Bluefy users (who cannot advertise)
can message each other without a native PlaneChat app in range.
Native apps talk phone-to-phone and do not need this. A Raspberry
Pi can do the same job: [`../raspberry-pi/relay/`](../../raspberry-pi/relay/README.md).

The board advertises as **PlaneChat Relay** and routes between
connected centrals (web, iOS, Mac, Android, Windows):
hello/welcome + nearby directory, store-and-forward, ACK/NACK,
per-central targeted notifications. Protocol:
[`../../docs/PROTOCOL.md`](../../../docs/PROTOCOL.md) ("Hardware
relays"). All protocol logic is in `planechat_relay_core.h` (pure
C++, host-tested); the sketch is only NimBLE glue.

## Requirements

- ESP32-S3 DevKitC-1 N8R2/N16R8 development board (44-pin, dual USB-C), USB cable, USB power source
- Arduino IDE or Arduino CLI with the ESP32 Arduino core
- **NimBLE-Arduino 2.x** library (Arduino IDE → Library Manager →
  "NimBLE-Arduino"). The BLE library bundled with the ESP32 core
  (Bluedroid) cannot tell which central wrote a frame or notify a
  single central, so it cannot run a real relay.

A 3D-printed MagSafe case for the board is available in
[`../esp32/cases/magsafe/`](../../esp32/cases/magsafe/README.md).

## Installation

1. Install NimBLE-Arduino 2.x (above).
2. Open `planechat_esp32_relay.ino` in Arduino IDE (keep
   `planechat_relay_core.h` in the same folder), or compile with
   Arduino CLI.
3. Select **ESP32S3 Dev Module** (not ESP32 Dev Module) and the serial port on the UART USB-C port (the other USB-C is native USB/OTG). Set flash size to match your variant: N8R2 = 8 MB flash / 2 MB PSRAM, N16R8 = 16 MB flash / 8 MB PSRAM; enable PSRAM (OPI) if your build uses it.
4. Compile and upload via the UART USB-C port, then power the board over either USB-C port. Note: ESP32-S3 is BLE-only (no Bluetooth Classic), which is all PlaneChat relay needs.
5. Serial monitor (115200) shows `PlaneChat Relay up: esp32-relay-…`
   and connect/hello lines (metadata only, never message text).

## Operation

1. Power the ESP32; it advertises as **PlaneChat Relay**.
2. In PlaneChat: avatar → Settings → **Bluetooth relay** →
   **Connect to relay**, then pick **PlaneChat Relay** in the
   Bluetooth picker (native apps also connect automatically).
3. People connected to the relay appear in Nearby — tap a person,
   not the relay. "Stored at relay" means the relay is holding the
   message; it is not on their phone yet.

Follow airline and crew instructions on Bluetooth use in flight.

## Behaviour and honest limits

- Not validated on physical hardware yet. The relay core is
  host-tested (`tests/run.sh`); the NimBLE glue is not compiled
  here, so first upload may need small API fixes for your exact
  NimBLE-Arduino 2.x version.
- Bounded memory: up to 4 centrals (the NimBLE build may cap
  connections lower, often 3), envelopes up to 20 KiB (a 4000-char
  chat fits), 16 stored messages per person / 32 total, 1-hour
  store TTL. Stored mail is in RAM and vanishes on power loss;
  senders were told "stored at relay", never "delivered".
- Open relay: anyone in Bluetooth range may use it. This firmware
  has no private key of its own and cannot require one (the Pi relay
  can: a new 10-character letters-and-numbers key, with a legacy
  5-digit relay key still accepted until rotated). A private person
  behind the relay still needs their own key — a 10-character key,
  or their legacy 5-digit key until they rotate — and proofs are
  forwarded for them to verify.
- Relayed messages are plaintext inside the relay. See
  [`../../docs/SECURITY.md`](../../../docs/SECURITY.md).
- No user interface on the board; status lives in each app's
  Settings → Bluetooth relay section and on the serial monitor.

## Tests

```sh
hardware/esp32/relay/tests/run.sh
```
