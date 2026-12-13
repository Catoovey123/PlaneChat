# PlaneChat security — honest version

PlaneChat is for nearby, casual, offline chat. Exactly what is and
isn't protected:

## Protected

- **At rest on your device:** chats, drafts, queue, identity, known
  peers, private-mode key/verifier and shared peer keys are
  AES-256-GCM encrypted with a per-device key (non-extractable in
  IndexedDB where possible). Only ciphertext hits localStorage. No
  WebCrypto → the app refuses to persist and says so.
- **No server/accounts/tracking:** the single-file app makes no
  external requests. The https host sees you fetched the page;
  messages never go to a server.
- **Corruption detection:** CRC-32 per frame, ACK/NACK/retry.
- **Private-mode key never sent:** PBKDF2 verifier + challenge
  proof (docs/PROTOCOL.md), rate-limit + 60 s cooldown, rotation.
  New keys are exactly 10 letters/numbers (`A-Za-z0-9`, no symbols
  or spaces), case-insensitive and normalised to uppercase;
  generated keys use `A-Z0-9`.

## Not protected

- **Private key = convenience gate, not strong crypto.** A random
  10-character key has 36^10 ≈ 3.7e15 canonical combinations (36,
  not 62 — keys are case-insensitive), but a human-chosen key can be
  predictable and captured salt+challenge+proof can be brute-forced
  offline (PBKDF2 slows, doesn't stop). It stops random nearby
  strangers, not a determined attacker in Bluetooth range, and it
  does not encrypt message text. Don't reuse an important password
  as your key. Legacy 5-digit keys (100,000 possibilities) still
  work until rotated — rotate to a 10-character key to upgrade;
  setting/rotating your own key requires the new format, while
  entering someone else's old 5-digit key or old share code is
  still accepted.
- **Identity self-asserted.** Hello/from name+peerId are claims.
  Anyone can impersonate a peerId, receive its stored relay mail,
  or inject messages as someone else (private mode raises the bar
  only if they don't know the key).
- **No end-to-end encryption over the air.** Text is plaintext on
  the radio unless BLE bonding/link encryption is negotiated
  (reference relay apps don't require it) and plaintext inside a
  relay + its store (RAM only; reboot drops it). Broadcast-notify
  stacks (BlueZ) let a modified client in range read relayed text;
  clients drop others' frames without ACKing, so routing is right
  but not private.
- **CRC-32 is error detection, not a MAC.** Metadata (names,
  peerIds, timing, sizes) is visible to BLE scanners nearby.
- **Share codes contain the key**
  (`PLANECHAT1:<peerId>:<10-char-key>`, key normalised to
  uppercase). Anyone with the code/QR can message you until you
  rotate. Share privately. Old share codes with a legacy 5-digit
  key remain usable until the owner rotates.

Bottom line: like talking across the cabin — fine for "swap seats?",
not for secrets.

## Future E2E (not implemented, not faked)

X25519 identity keys (peerId = hash of public key), hello carries
the key, chat gains an encrypted payload (ephemeral X25519 + HKDF +
AES-256-GCM) so relays route ciphertext, plus safety-number UX and
a protocol bump. Until then, the limits above stand.
