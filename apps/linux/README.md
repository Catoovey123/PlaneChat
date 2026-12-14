# PlaneChat for Linux

Native-ish Linux app for chatting with nearby passengers over
Bluetooth LE — no internet, no account. Like the other native apps
it is **peripheral + central at once** (advertises the PlaneChat
service and scans/connects out), so it talks directly to phones and
can relay for web/Bluefy users. No ESP32/Raspberry Pi required;
one hardware relay is optional (Settings → Bluetooth relay).

**Stack choice:** Python 3 standard library only — zero pip
dependencies. GUI is Tkinter (`python3-tk`, the toolkit that ships
with Python on every distro; GTK/PyGObject bindings are not present
on many minimal installs). Bluetooth is BlueZ over D-Bus
(`python3-dbus` + `python3-gi`), the same adapter pattern as the
Raspberry Pi relay. Protocol logic is shared, not reimplemented:
`shared/protocol.py` (`RelayCore`, private gate, framing) is reused
directly and bundled into the build.

Motion: eased (ease-out) wheel + middle/right-drag scrolling in the
chat list and thread, and a Liquid Glass-style eased fade-in on
sheets (Tk has no backdrop blur/spring physics). Quality of life: unread badge + bold unread rows, search with clear
button and a no-results state, persistent Bluetooth/relay status in
the sidebar, recent peers with last-seen in Nearby, Retry button for
queued messages, copy-share-code in onboarding/key dialogs, and
shortcuts (Ctrl+N Nearby, Ctrl+F search, Ctrl+, Settings, Ctrl+R
retry, Esc clears search).

## Run / build / install

```sh
# Bluetooth + GUI deps (Debian/Ubuntu names)
sudo apt install bluez python3-tk python3-dbus python3-gi

cd apps/linux
python3 -m planechat_linux            # GUI
python3 -m planechat_linux --status   # Bluetooth/storage check
python3 -m planechat_linux --self-test  # headless loopback checks

./build.sh        # dist/planechat-linux-<version>.pyz (single file)
                  # + source .tar.gz + SHA256SUMS; runs self-test
./install.sh      # ~/.local/bin/planechat + .desktop entry
make test         # unit tests (headless)
make gui-test     # + GUI construction under Xvfb
```

The `.pyz` is a zipapp: `./planechat-linux-0.1.0-beta.pyz` runs
anywhere Python 3.10+ does. It is not a compiled binary and is not
signed; a `.deb`/AppImage/Flatpak can wrap the same zipapp later.

## How it works

- **First-open onboarding (2 steps):** username + avatar colour +
  optional private mode, then pairing/Bluetooth. Private keys are
  exactly **10 letters/numbers** (`A-Za-z0-9`, case-insensitive,
  normalised to uppercase, no symbols/spaces) — type one or leave
  blank to generate; key + `PLANECHAT1:<peerId>:<key>` share code
  are shown once. No pairing code; nearby devices connect
  automatically. Profile is saved in encrypted storage, survives
  restart, and editing it in Settings re-hellos so nearby devices
  see the new name. Interrupted onboarding resumes at step 2.
- **Main UI is pure Messages:** chat list with search + thread with
  blue/grey bubbles, timestamps, Delivered / Held by relay, typing
  indicator. Pairing, account, privacy, Nearby and the relay live
  behind ⚙ Settings / ✎ Nearby.
- **Nearby (AirDrop-style):** people pop in with name and 🔒 if
  private; no code needed unless private, then their key/share code
  is asked for first (a peer's legacy 5-digit key is still accepted
  there). Discovered ESP32/Pi relays are labelled as relays, never
  listed as people; people behind a relay appear via its directory.
- **Settings → Bluetooth relay (ESP32 / Raspberry Pi):** status,
  Connect to relay, and a **Relay setup guide** — pick ESP32 or
  Raspberry Pi, then tick off choose → flash/install → power →
  connect (reuses Connect to relay) → test, with a progress bar.
  Optional: Skip/Close leaves with no warning and nothing is saved,
  so it never nags. Infrastructure for web/Bluefy users and
  store-and-forward; native apps need none.
- **Outbox:** messages with no route queue in encrypted storage and
  flush when a peer/relay appears. "Held by relay" explicitly means
  not delivered yet.
- **Encrypted storage:** ChaCha20-Poly1305 (RFC 8439, pure Python,
  vector-tested) over JSON state in
  `$XDG_DATA_HOME/planechat/state.enc`; the random 256-bit data key
  lives separately in `$XDG_CONFIG_HOME/planechat/state.key`, both
  `0600`. Copying the data folder alone does not decrypt it. Linux
  has no universal DPAPI/Keychain equivalent, so anyone who can read
  both files as your user can decrypt — Secret Service wrapping is a
  future option that does not change the state format.
- **Private mode:** PBKDF2 verifier + per-message SHA-256 proof per
  `docs/PROTOCOL.md`; only verifiers are stored, never keys. Wrong
  key → ACK 3 / auth-result, 5 failures → 60 s cooldown (host gate).
  Rotate/disable in Settings; rotation kills the old key.

## Honest limits

- **Not yet validated on physical Bluetooth hardware.** The BlueZ
  peripheral/central adapter follows the Pi relay's proven-in-code
  pattern and the protocol core is loopback-tested end to end
  (hello/directory, chat+ACK, private rejection/acceptance, relay
  routing between two centrals), but real adapter behaviour
  (advertising, MTU, notify broadcast spill, WriteValue device
  identification on BlueZ ≥ 5.43-ish) needs a two-device test.
- BlueZ notifications broadcast to every subscribed central;
  clients drop spill addressed to someone else. A broadcast ACK can
  settle another central's in-flight message on a messageId clash
  (same caveat as the Pi relay).
- BLE traffic is plaintext and identity is self-asserted. Private
  mode is a convenience gate, not encryption. CRC is error
  detection only.
- Photos/videos do not travel over BLE and Linux has no AirDrop;
  media handoff is not implemented in this version.
- Foreground only; no background service, notifications, or
  autostart yet. Follow airline/crew Bluetooth instructions.

## Layout

```
planechat_linux/
  app.py        Tkinter Messages UI, onboarding, Nearby, Settings
  core.py       PeripheralHost (RelayCore) + CentralSession
  ble_bluez.py  BlueZ D-Bus peripheral + central adapter
  model.py      profile/peers/chats/outbox, 10-char key rules
  store.py      encrypted XDG state (ChaCha20-Poly1305)
  crypto.py     RFC 8439 AEAD, pure Python
  selftest.py   headless loopback checks (--self-test)
tests/test_linux.py
build.sh / install.sh / Makefile / packaging/planechat.desktop
```
