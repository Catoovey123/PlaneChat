# PlaneChat companion — Raspberry Pi (BlueZ)

```sh
sudo apt update && sudo apt install -y bluez python3-dbus python3-gi
# copy the whole companion/ folder to the Pi, then:
cd companion/raspberry-pi
python3 planechat_companion.py --name "PlaneChat Pi" --peer-id companion-pi-1
# private mode (5-digit gate): add --private-key 12345
```

Expect `advertising 'PlaneChat Pi' (…)`. Phone: PlaneChat over
https in Bluefy → **Find nearby companion** → pick it → chat.
Second phone joins the same Pi and appears via directory; messages
relay live or store until it connects. Console: type to broadcast,
`/to <peerId> <text>`, `/stats`, `/quit`. Keep `--peer-id` stable.

Boot: copy `companion/` to `/opt/planechat-companion/`, install
`planechat-companion.service` (edit paths), `systemctl enable --now`.

Troubleshooting: no adapter → `bluetoothctl show`, `rfkill list`;
registration denied → try sudo, check `journalctl -u bluetooth`,
maybe `Experimental = true` in `/etc/bluetooth/main.conf`; picker
empty → check advertising log, distance, Bluefy + https; slow
20-byte frames → BlueZ not reporting MTU (correct, slow); two-phone
attribution needs BlueZ passing `device` in WriteValue options —
upgrade BlueZ if relay misroutes.

Honest limits: not yet run on physical Pi hardware. BlueZ
notifications broadcast to all centrals (clients drop others'
frames; modified client can read). Identity self-asserted, text
plaintext on radio/in RAM store. See ../../docs/SECURITY.md.
