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

## Not protected

- **5-digit key = convenience gate, not strong crypto.** 100,000
  possibilities. Captured salt+challenge+proof can be brute-forced
  offline (PBKDF2 slows, doesn't stop). It stops random nearby
  strangers, not a determined attacker in Bluetooth range.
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
- **Share codes contain the key.** Anyone with the code/QR can
  message you until you rotate. Share privately.

Bottom line: like talking across the cabin — fine for "swap seats?",
not for secrets.

## Future E2E (not implemented, not faked)

X25519 identity keys (peerId = hash of public key), hello carries
the key, chat gains an encrypted payload (ephemeral X25519 + HKDF +
AES-256-GCM) so relays route ciphertext, plus safety-number UX and
a protocol bump. Until then, the limits above stand.
