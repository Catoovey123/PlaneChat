# PlaneChat companion — ESP32 (NimBLE)

```sh
cd companion/esp32
pio run -t upload
pio device monitor   # 115200; type to broadcast, /to <peerId> <text>, /stats
```

Arduino IDE: install NimBLE-Arduino (h2zero v2.x), open
`src/main.cpp` as a sketch with `src/planechat_protocol.h` beside
it, board ESP32 Dev Module. Edit `DEVICE_NAME` / `PEER_ID` /
`PRIVATE_KEY` (5 digits to enable private mode, `""` = off) /
`LED_PIN` at the top of `src/main.cpp` first. Keep `PEER_ID` stable.

Phone: PlaneChat over https in Bluefy → **Find nearby companion** →
pick the ESP32 → chat. Second phone relays live or store-and-
forwards (RAM, 32/peer, 1 h TTL, max 4 centrals). NimBLE gives
per-connection notify + MTU callbacks (frames grow 20 → MTU−3).

`./host_test.sh` compiles the protocol header on your computer and
checks shared vectors — no ESP32 needed. The sketch itself has
**not yet been flashed to hardware**. First-flash checklist: serial
shows `advertising 'PlaneChat ESP32'`; Bluefy picker lists it; log
shows hello + frame size; second phone appears in directory and
relays; walk-away queues and flushes; private key rejects/accepts.

Identity self-asserted, text plaintext on radio/in RAM. See
../../docs/SECURITY.md.
