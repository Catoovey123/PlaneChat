# PlaneChat ESP32 relay (optional, for web/Bluefy)

One ESP32 = one relay for everyone nearby. Native apps don't need it.
Web pages (Bluefy/Chrome) are BLE central-only, so they connect to
this peripheral; it forwards PlaneChat frames between connected
centrals (opaque passthrough, plaintext — see ../../docs/SECURITY.md).

Flash `planechat_esp32_relay.ino` with Arduino IDE / arduino-cli,
board "ESP32 Dev Module", using the ESP32 Arduino core's built-in
BLE library. Advertises as **PlaneChat Relay** with the PlaneChat
service UUID. Power via USB-C. Case: [`../magsafe-esp32/`](../magsafe-esp32/README.md).

Honest limits: untested on hardware; no store-and-forward, directory,
or private-key enforcement in firmware v1 (receivers still enforce
their 5-digit gate); max connections limited by ESP32 BLE stack
(~3–9). Follow crew instructions on Bluetooth use in flight.
