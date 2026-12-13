# PlaneChat Protocol v1

**This document is the contract.** Every native app
(`apps/ios`, `apps/mac`, `apps/android`, `apps/windows`,
`apps/linux` — primary,
phone-to-phone) and the web app (secondary) must
match it byte-for-byte. Reference codecs:
[`../shared/protocol.js`](../shared/protocol.js),
[`../shared/protocol.py`](../shared/protocol.py),
[`../shared/planechat_protocol.h`](../shared/planechat_protocol.h),
pinned by [`../shared/test_vectors.json`](../shared/test_vectors.json).
If code and this doc disagree, the doc + vectors win and the code is
fixed.

PlaneChat is offline chat for planes and anywhere without internet:
Bluetooth Low Energy only, no server, no accounts.

## Roles and the honest platform limit

- A **central** connects out to a peripheral. The web app
  (Bluefy on iOS, Chrome/Edge elsewhere) is central-only: Web
  Bluetooth cannot advertise, in any browser. iOS Safari has no Web
  Bluetooth at all.
- A **peripheral** advertises the PlaneChat service and accepts
  centrals: a native PlaneChat app, or optionally one hardware
  relay (ESP32 `hardware/esp32/relay/`, Raspberry Pi
  `hardware/raspberry-pi/relay/`) for web users. See "Hardware relays".
- **Native apps are primary**: peripheral + central at once, so
  two phones talk directly phone-to-phone where the OS allows.
- The web app is secondary: a web page connects out to a nearby
  native app, which may relay onward
  (`web page ─BLE─ native app ─BLE─ phone B`) with
  store-and-forward when B is away. Two web pages alone cannot
  message each other.
- Nearby discovery = the OS/browser device picker (service-filtered),
  previously granted devices where the browser exposes them, and the
  relay **directory** (below). A web page cannot scan silently.

## GATT layout

| Item | UUID | Properties |
|---|---|---|
| Service (advertise this) | `706c616e-6563-4841-5400-000000000001` | primary |
| Inbox (central → peripheral) | `706c616e-6563-4841-5400-000000000002` | write, write-without-response |
| Outbox (peripheral → central) | `706c616e-6563-4841-5400-000000000003` | notify |

## Frames

All integers big-endian. 12-byte header, payload chunk, 4-byte trailer:

| Bytes | Field |
|---|---|
| 0 | magic `0x50` (`'P'`) |
| 1 | version (high nibble, `1`) \| type (low nibble) |
| 2 | flags (bit 0 = relayed; other bits must be 0, ignore on receipt) |
| 3 | reserved, must be 0 |
| 4–7 | messageId uint32, non-zero, per-sender per-hop; retries reuse it |
| 8–9 | seq uint16, chunk index 0-based |
| 10–11 | total uint16, chunk count ≥ 1 |
| 12… | payload chunk (UTF-8 JSON envelope bytes, split anywhere) |
| last 4 | CRC-32 (IEEE, poly `0xEDB88320` reflected, init/xorout `0xFFFFFFFF`; `"123456789"` → `0xCBF43926`) over header+payload, big-endian |

A frame with bad magic/version/CRC is dropped whole with **no NACK**
(its header is untrusted). CRC is error detection only — not
authentication, not encryption.

Types:

| # | Name | Payload |
|---|---|---|
| 1 | `hello` | JSON envelope |
| 2 | `welcome` | JSON envelope (hello reply) |
| 3 | `chat` | JSON envelope |
| 4 | `ack` | 1 status byte |
| 5 | `nack` | missing seqs, uint16 each |
| 6 | `ping` | empty |
| 7 | `pong` | empty |
| 8 | `bye` | empty |
| 9 | `auth` | JSON envelope (private-mode proof) |
| 10 | `auth-result` | JSON envelope |
| 11 | `typing` | JSON envelope (typing indicator, no ACK) |

ACK status: `0` accepted/forwarded live, `1` malformed (do not
retry), `2` stored at relay (final peer has **not** acked — UI must
say so), `3` private-mode rejected (missing/wrong key proof, or
cooldown).

Rules:

- Start at **20-byte frames** (default ATT payload). Hello carries
  `maxFrame` = largest frame the hello sender can *receive* (ATT
  payload = MTU − 3; iOS typically 182). After hello, send up to
  `min(peer maxFrame, your ATT payload, 512)`. Re-hello if MTU
  changes. Receivers accept frames ≤ 1024 bytes, assembled envelopes
  ≤ 64 KiB, chat text ≤ 4000 chars.
- One envelope in flight per direction per connection
  (stop-and-wait). No ACK in ~4 s → retry whole envelope, same
  messageId, ≤ 3 retries. Receivers dedupe completed messageIds
  (remember ≥ 256) and re-ACK duplicates without redelivering.
- Final chunk arrived but some missing → NACK the missing seqs,
  batched to fit the negotiated frame (20-byte default = 2 seqs per
  NACK frame: 12 header + 4 CRC + 2/seq). Sender resends only those.
- A central receiving a relayed frame addressed to someone else
  (broadcast-notify stacks) drops it **without ACKing**.

## Envelopes (JSON)

```json
{"kind":"hello","v":1,"peerId":"phone-8f3ka","name":"Caspar",
 "app":"planechat-web","maxFrame":182,
 "caps":["chat","ack","nack","crc32","private"],
 "private":{"required":true,"salt":"<32 hex>","challenge":"<32 hex>"}}
{"kind":"welcome","v":1,"peerId":"relay-phone-1","name":"Relay Phone",
 "app":"planechat-native","maxFrame":182,
 "caps":["chat","ack","nack","crc32","relay","private"],
 "directory":[{"peerId":"phone-8f3ka","name":"Caspar",
               "private":{"required":true,"salt":"<32 hex>",
                          "challenge":"<32 hex>"}}]}
{"kind":"chat","v":1,"id":"<unique end-to-end id>","text":"hello",
 "ts":1730000000000,
 "from":{"peerId":"phone-8f3ka","name":"Caspar"},
 "to":"phone-9xk2b","hops":1,"auth":"<64 hex proof, if required>"}
{"kind":"auth","v":1,"for":"relay-phone-1","from":"phone-8f3ka",
 "proof":"<64 hex>"}
{"kind":"auth-result","v":1,"ok":true,"reason":null,"retryAfterMs":null}
{"kind":"typing","v":1,"ts":1730000000000,
 "from":{"peerId":"phone-8f3ka","name":"Caspar"},
 "to":"phone-9xk2b","typing":true,"auth":"<64 hex proof, if required>"}
```

 - `typing` (native apps): fire-and-forget, never queued, relayed
  or ACKed; receivers expire it after ~6 s and drop stale/future
  timestamps (older than 60 s). Older peers drop the unknown frame
  type whole, so it is safe to send to anyone. To a private peer it
  carries the usual proof with chatId `typing:<ts/30000>` (30 s
  window, receiver accepts current + previous window); receivers
  verify it **without** counting failures toward the private-mode
  cooldown, so typing noise cannot lock out real messages.
- Central sends `hello` on connect; peripheral replies `welcome`.
  Peripheral may `hello` first; central replies `welcome`.
  Duplicate hellos are re-answered. No hello → proceed unidentified
  at 20-byte frames, labelled as such.
- `peerId`: 4–64 chars of `[A-Za-z0-9._-]`, stable per device (keys
  chat history + stored routing). `name` ≤ 64 chars, self-asserted.
- `directory` (welcome/hello from a relay): other centrals currently
  connected, for nearby discovery + private salt/challenge lookup.
  It is a snapshot, not a subscription; re-hello to refresh. Salt
  and challenge are public by design.
- `chat.to` absent or the peripheral's own id = for the peripheral;
  `"*"` = every other connected central; otherwise relay/store for
  that peerId. `from`/`to`/`hops` omitted for plain direct chat.
- Relays increment `hops`, drop > 4, preserve end-to-end `id` and
  `auth`, dedupe `(from.peerId, id)`. Store-and-forward bounds
  (reference): 100/peer, 1-hour TTL, oldest dropped past
  cap, counted in stats — never silent.
- Caps: `chat ack nack crc32 relay private directory typing`.
  Unknown caps are ignored.

## Private mode: 10-character key gate

"Someone needs your key to message you." The receiver's hello
carries `private:{required,salt,challenge}` and cap `private`.

- Key format (new keys): exactly 10 characters, letters and numbers
  only (`A-Za-z0-9`), no symbols or spaces. Keys are
  case-insensitive and are normalised to uppercase before any
  verifier/proof derivation, so the canonical key alphabet is
  `A-Z0-9` (36 symbols). Generated keys are drawn from `A-Z0-9`.
  Setting or rotating your own key requires this format (a relay's
  already-configured legacy key is the one exception — see
  "Hardware relays" below).
- Legacy compatibility: older versions used 5-digit keys. An existing
  legacy gate keeps working, and entering a peer's or relay's old
  5-digit key — bare or inside an old share code — is still accepted
  for proving access. Legacy keys cannot be newly set; rotating
  upgrades a legacy gate to a 10-character key.
- Verifier: `PBKDF2-HMAC-SHA256(canonicalKey, saltBytes, 60000
  iterations, 32 bytes)` hex, where `canonicalKey` is the key
  normalised to uppercase (legacy 5-digit keys are unchanged by
  normalisation). The receiver stores only the verifier.
- Proof: `SHA256("planechat-private-v1:" + verifier + ":" +
  challenge + ":" + context)` hex. The key itself is never sent.
- Contexts: AUTH handshake `"<targetPeerId>:<senderPeerId>"`;
  per-message `"<targetPeerId>:<senderPeerId>:<chatId>"` in
  `chat.auth` (relay-friendly: relay forwards, receiver verifies).
- Wrong/missing proof → drop + ACK `3` (or `auth-result ok:false`).
  Rate limit: 5 failures → 60 s cooldown during which even correct
  proofs are rejected (`reason:"cooldown"`, `retryAfterMs`).
- Rotation: new 10-character key + new salt + new challenge,
  re-hello; old proofs and prior AUTH stop working immediately.
  Rotation is how a legacy 5-digit gate is upgraded.
- Share code (exact text a QR code encodes):
  `PLANECHAT1:<peerId>:<10-char-key>`, with the key normalised to
  uppercase. A bare key is also accepted by UIs when the peer is
  already selected — a new 10-character key (any case) or, for
  legacy compatibility, an old 5-digit key. Old share codes
  containing a legacy 5-digit key are likewise still accepted when
  entered, until the owner rotates.
- Relay behaviour: a private relay requires AUTH (or valid
  per-message proof) before accepting/routing/stored-flush. A relay
  cannot verify proofs addressed to a private phone behind it (no
  verifier) — it forwards `auth` and the phone verifies; it may
  reject early with ACK `3` if `auth` is absent for a known-private
  destination.

**Honest limit:** a random 10-character key has 36^10 ≈ 3.7e15
canonical combinations (36, not 62, because keys are
case-insensitive). That is a far bigger search space than a legacy
5-digit key's 100,000, but this is still a convenience gate against
random nearby strangers, **not strong crypto**: a human-chosen key
can be predictable, captured salt+challenge+proof can be
brute-forced offline (PBKDF2 only slows it), identity remains
self-asserted, and chat text is plaintext on the radio and inside a
relay. Don't reuse an important password as a key. See
[SECURITY.md](SECURITY.md).

## Hardware relays (ESP32 / Raspberry Pi)

Optional infrastructure so web/Bluefy users (central-only) can reach
each other without a native app in range. A native app relaying is
still the no-extra-hardware path; hardware changes nothing about
the wire format above.

- **Identity:** both advertise local name `PlaneChat Relay` (pickers
  filter on service UUID + that name) and hello/welcome with
  `name:"PlaneChat Relay"`, caps including `relay` + `directory`,
  `app:"planechat-esp32-relay"` / `"planechat-pi-relay"`, and
  `peerId:"esp32-relay-<suffix>"` / `"pi-relay-<suffix>"` (stable
  per device: ESP32 MAC suffix, Pi machine-id hash).
- **Not a person:** clients must not list a hardware relay in
  Nearby/conversations or offer to message it. People connected to
  it appear via its `directory`; chat to them is addressed to their
  peerId and routed/stored by the relay as usual. Chat addressed to
  the relay's own peerId is dropped locally by the relay (ACK `0`,
  nobody reads it) — UIs simply never offer it.
- **Behaviour parity:** hello/welcome + directory, routing with
  hops/dedupe, store-and-forward, ACK `0/1/2/3`, NACK resend,
  ping/pong, private-destination early ACK `3` when `auth` is
  absent. Typing frames are dropped whole (never relayed, stored
  or ACKed). When a central joins/leaves, the relay pushes a fresh
  `hello` (new directory snapshot) to the other identified centrals;
  clients answer `welcome` as usual.
- **Bounds:** Pi uses the reference bounds (100 stored/peer, 1-hour
  TTL, 64 KiB envelopes). ESP32 is bounded-memory: ≤ 4 centrals,
  envelopes ≤ 20 KiB (a 4000-char chat still fits), ≤ 16 stored per
  peer / 32 total, 1-hour TTL; drops past cap are counted in stats
  and the sender was already told ACK `2` (stored, not delivered),
  never ACK `0`. `maxFrame` in its hello is the per-connection ATT
  payload (MTU − 3, clamped 20–512); it re-hellos when MTU changes.
- **Private relay:** the Pi relay can require a key itself (AUTH /
  per-message proof, same gate rules) — set a new 10-character
  letters-and-numbers key; a legacy 5-digit relay key is still
  accepted so an existing relay keeps working, with a warning to
  rotate. The ESP32 relay has no key of its own and is open (anyone
  in range may use it). Either way a private *person* behind the
  relay still verifies their own proofs; the relay cannot.
- **Notify targeting:** ESP32 (NimBLE) notifies each central
  individually. The Pi relay uses the BlueZ D-Bus GATT server,
  whose notifications broadcast to all subscribed centrals, so
  clients on a hardware-relay link must drop chat/auth addressed to
  someone else **without ACKing or re-relaying it** (broadcast
  spill), skip their own peerId in `directory`, and ignore `auth`
  whose `for` is not them. A broadcast relay must allocate outbound
  messageIds from one global space (not per central), or frames for
  different centrals collide in every reassembler. Residual Pi limit: a broadcast ACK can
  settle another central's in-flight message if both chose the
  same messageId at the same moment — the message itself is still
  routed/stored, but that sender's receipt may say Delivered early.
- Chat text is plaintext inside the relay, like any relay. Follow
  airline/crew instructions on Bluetooth use.

## Security summary

Identity self-asserted; chat text plaintext on the radio and inside
a relay unless BLE bonding/link encryption is negotiated (reference
relay apps don't require it); at-rest storage on each device is
encrypted (web: AES-256-GCM, per-device key). Full version:
[SECURITY.md](SECURITY.md).

## Versioning

Frame version is the high nibble (currently 1); envelope `v` is
independent (currently 1). Breaking wire changes bump both, update
this doc + vectors, and every implementation in the same change.
