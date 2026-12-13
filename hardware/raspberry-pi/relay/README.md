# PlaneChat Raspberry Pi Relay

Labels: `[Raspberry Pi] [Relay] [Firmware]`


Optional Bluetooth relay so web/Bluefy users (who cannot advertise)
can message each other without a native PlaneChat app in range.
Native apps talk phone-to-phone and do not need this.

The Pi advertises as **PlaneChat Relay**, accepts PlaneChat centrals
(web, iOS, Mac, Android, Windows) and routes between them:
hello/welcome + nearby directory, store-and-forward (100/person,
1-hour TTL), ACK/NACK. Protocol: [`../../docs/PROTOCOL.md`](../../../docs/PROTOCOL.md)
("Hardware relays"). All protocol logic is the shared
`shared/protocol.py` `RelayCore`; this folder is the BlueZ adapter.

## Requirements

- Raspberry Pi with Bluetooth LE (Pi 3/4/5, Zero 2 W, …), Raspberry
  Pi OS (Bookworm or later), USB power
- BlueZ + Python D-Bus bindings (below)

## Install and run

From a checkout of this repo on the Pi:

```sh
sudo apt update
sudo apt install bluez python3-dbus python3-gi
python3 hardware/raspberry-pi/relay/planechat_pi_relay.py
```

Single-folder install (no checkout): copy `planechat_pi_relay.py`
and `shared/protocol.py` into one folder on the Pi and run the
script there — it finds `protocol.py` next to itself.

Then in PlaneChat: avatar → Settings → **Bluetooth relay** →
**Connect to relay**, and pick **PlaneChat Relay**. People connected
to the relay appear in Nearby; tap a person, not the relay.

Options: `--adapter hci0` (default), `--name` (keep the default
`PlaneChat Relay` — app pickers filter on that exact name).

### Private relay (optional)

Require the 5-digit key to use the relay at all:

```sh
PLANECHAT_RELAY_KEY=12345 python3 hardware/raspberry-pi/relay/planechat_pi_relay.py
```

Share the key face-to-face. This gates the relay only; a private
person behind the relay still needs their own key. 5 digits is a
convenience gate, not strong crypto (see `../../docs/SECURITY.md`).

### Run at boot (systemd)

Edit paths/user in `planechat-pi-relay.service`, then:

```sh
sudo cp hardware/raspberry-pi/relay/planechat-pi-relay.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now planechat-pi-relay
journalctl -u planechat-pi-relay -f
```

## Behaviour and honest limits

- Not validated on physical hardware yet.
- BlueZ's D-Bus GATT server broadcasts notifications to all
  subscribed centrals (it cannot target one). Clients drop frames
  addressed to someone else; a broadcast ACK can rarely settle
  another person's in-flight message early on a messageId clash —
  the message is still routed/stored. The ESP32 relay notifies each
  central individually.
- Needs a BlueZ whose `WriteValue` passes the writing device
  (BlueZ ≥ 5.43-ish; current Raspberry Pi OS is fine). Older BlueZ
  degrades to one anonymous central.
- Chat text is plaintext inside the relay, like any relay. Stored
  messages live in RAM only and vanish on reboot/power loss;
  senders were told "stored at relay", never "delivered".
- Simultaneous connections are limited by the Pi's Bluetooth stack.
- Follow airline and crew instructions on Bluetooth use in flight.

## Tests

No Bluetooth or D-Bus needed (fake centrals drive the real
`RelayCore`):

```sh
python3 -m unittest discover -s hardware/raspberry-pi/relay -p 'test_*.py' -v
```
