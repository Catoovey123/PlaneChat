# PlaneChat companion — relay peripheral

The web app is a BLE central only (it cannot advertise), so two
phones chat through a companion:

```
phone A (Bluefy/Chrome) ──BLE──┐
                               ├─ companion (peripheral + relay)
phone B (Bluefy/Chrome) ──BLE──┘
```

Phone↔companion chat works directly too (console/serial). If B is
away, the companion store-and-forwards; A gets ACK 2 ("stored at
relay" — not end-to-end delivery), B gets it on next hello.
Nearby phones appear in each other's directory via welcome.

| Folder | What | Status |
|---|---|---|
| `protocol.py` | Codec + RelayCore (hello/directory/routing/store/private gate), no deps. Identical to `shared/protocol.py`. | Unit-tested (`tests/`, fake centrals) |
| `raspberry-pi/` | BlueZ GATT peripheral + systemd unit | Code-complete, **not yet run on Pi hardware** |
| `esp32/` | NimBLE sketch + host-tested C++ header | Header host-tested; sketch **not yet flashed** |
| `test_vectors.json` | Copy of shared vectors | — |

Private mode: Pi `--private-key 12345`, ESP32 `PRIVATE_KEY` in
`src/main.cpp`. 5-digit convenience gate, not strong crypto.
Security: [../docs/SECURITY.md](../docs/SECURITY.md).
Protocol: [../docs/PROTOCOL.md](../docs/PROTOCOL.md).

```sh
python3 -m unittest discover -s companion/tests -v
companion/esp32/host_test.sh
```
