# PlaneChat shared protocol

Spec: [../docs/PROTOCOL.md](../docs/PROTOCOL.md) — the contract.

| File | What |
|---|---|
| `protocol.js` | Reference JS codec + private gate (copy in `apps/web/js/protocol.js`, must stay identical) |
| `protocol.py` | Reference Python codec + `RelayCore` (copy in `companion/protocol.py`, identical) |
| `planechat_protocol.h` | Pure C++ codec + private cooldown logic (copy in `companion/esp32/src/`, identical) |
| `test_vectors.json` | CRC-32, frame, and private-mode vectors all suites must pass |

Native apps (`apps/ios|mac|android|windows`) implement the same
spec in their own languages and should test against
`test_vectors.json`. Change protocol = update PROTOCOL.md, vectors,
and every implementation together.
