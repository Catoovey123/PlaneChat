# PlaneChat ESP32 Relay

The PlaneChat ESP32 relay is optional firmware for web and Bluefy users.
It provides a Bluetooth Low Energy peripheral that web browsers can
connect to and forwards PlaneChat frames between connected clients.

Native PlaneChat applications communicate directly between devices and
do not require this relay.

## Purpose

A web page can act as a Bluetooth central but cannot advertise as a
Bluetooth peripheral. Two devices running only the web version therefore
cannot discover each other directly.

One ESP32 relay can serve multiple nearby web users. A nearby native
PlaneChat application can perform the same relay function without
additional hardware.

## Requirements

- ESP32 development board
- USB cable
- Arduino IDE or Arduino CLI
- ESP32 Arduino core
- USB power source

A 3D-printed MagSafe case for the board is available in
[`../magsafe-esp32/`](../magsafe-esp32/README.md).

## Installation

1. Open `planechat_esp32_relay.ino` in Arduino IDE, or compile it with
   Arduino CLI.
2. Select the appropriate ESP32 board definition, such as
   **ESP32 Dev Module**.
3. Select the board's serial port.
4. Compile and upload the firmware.
5. Power the board through USB-C.

The firmware uses the BLE library included with the ESP32 Arduino core.

## Operation

1. Power the ESP32.
2. Confirm that it advertises as **PlaneChat Relay**.
3. Open PlaneChat in Bluefy, Chrome, or Edge.
4. Select **Find nearby PlaneChat app**.
5. Select **PlaneChat Relay** from the Bluetooth device picker.
6. Wait for the connection confirmation before sending messages.

Follow airline and crew instructions concerning Bluetooth use during a
flight.

## Behaviour

- Advertises the PlaneChat BLE service
- Accepts connections from web Bluetooth clients
- Forwards PlaneChat frames between connected clients
- Treats message frames as opaque data during forwarding
- Does not provide a user interface

## Limitations

- The firmware has not been validated on physical hardware.
- Store-and-forward delivery is not implemented in firmware version 1.
- A relay directory is not implemented in firmware version 1.
- Private-key enforcement is performed by recipient devices, not by the
  relay.
- The maximum number of simultaneous connections depends on the ESP32
  BLE stack and is typically limited.
- Relayed messages are plaintext inside the relay. See
  [`../../docs/SECURITY.md`](../../docs/SECURITY.md).
