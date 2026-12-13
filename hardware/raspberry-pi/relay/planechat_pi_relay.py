#!/usr/bin/env python3
"""PlaneChat Raspberry Pi relay — BlueZ GATT peripheral.

Advertises "PlaneChat Relay", accepts centrals (web/Bluefy, native
apps) and routes PlaneChat frames between them: hello/welcome +
directory, store-and-forward, ACK/NACK, optional private key.
All protocol logic lives in shared/protocol.py RelayCore; this file
is only the BlueZ D-Bus adapter (org.bluez GattManager1 +
LEAdvertisingManager1, the pattern from BlueZ's example-gatt-server).

Honest limits (docs/PROTOCOL.md "Hardware relays"):
- BlueZ D-Bus notifications broadcast to every subscribed central;
  clients drop spill addressed to someone else. A broadcast ACK can
  settle another central's in-flight message on a messageId clash.
- WriteValue's "device" option identifies the writing central
  (BlueZ >= 5.43-ish). On older BlueZ all writes share one anonymous
  central and routing degrades; upgrade BlueZ.
- Chat text is plaintext inside the relay. No accounts, no server.
- Not validated on physical hardware yet.

Run (Raspberry Pi OS): see README.md in this folder.
  sudo apt install bluez python3-dbus python3-gi
  python3 planechat_pi_relay.py [--adapter hci0] [--name "PlaneChat Relay"]
Private relay key (optional): PLANECHAT_RELAY_KEY=A1B2C3D4E5 in the
environment — never on the command line (visible in ps). New keys
are exactly 10 letters/numbers (A-Za-z0-9, no symbols or spaces),
case-insensitive and normalised to uppercase. A legacy 5-digit key
is still accepted so an existing relay keeps working, with a
startup warning to rotate to a 10-character key.
"""

from __future__ import annotations

import argparse
import hashlib
import os
import re
import sys
import time

# Find shared/protocol.py: repo checkout (../../../shared), a copy
# next to this script (single-folder install), or $PLANECHAT_SHARED.
_here = os.path.dirname(os.path.abspath(__file__))
for _candidate in (os.environ.get("PLANECHAT_SHARED"),
                   os.path.join(_here, "..", "..", "..", "shared"),
                   os.path.join(_here, "..", "..", "shared"), _here):
    if _candidate and os.path.isfile(os.path.join(_candidate,
                                                  "protocol.py")):
        sys.path.insert(0, os.path.abspath(_candidate))
        break
import protocol as P  # noqa: E402  (shared/protocol.py)

APP_TAG = "planechat-pi-relay"
ANON_CENTRAL = "unknown-central"  # WriteValue without a device option

# New private keys: exactly 10 letters/numbers, case-insensitive,
# normalised to uppercase (canonical alphabet A-Z0-9). Legacy keys
# from older PlaneChat versions are 5 digits; an existing relay gate
# using one keeps working, but it should be rotated (see
# relay_key_from_env). No symbols or spaces in either format.
_NEW_KEY_RE = re.compile(r"[A-Za-z0-9]{10}")
_LEGACY_KEY_RE = re.compile(r"[0-9]{5}")


def is_legacy_relay_key(key) -> bool:
    """True for an old-style 5-digit key (accepted, rotate advised)."""
    return isinstance(key, str) and bool(_LEGACY_KEY_RE.fullmatch(key))


def normalize_relay_key(key) -> str:
    """Canonical form of a relay key, or raise ValueError.

    A new 10-character letters-and-numbers key is normalised to
    uppercase; a legacy 5-digit key is returned unchanged. Anything
    else (wrong length, symbols, spaces) is rejected.
    """
    if is_legacy_relay_key(key):
        return key
    if isinstance(key, str) and _NEW_KEY_RE.fullmatch(key):
        return key.upper()
    raise ValueError(
        "private key must be exactly 10 letters/numbers "
        "(A-Za-z0-9, no symbols or spaces); a legacy 5-digit key "
        "is still accepted but should be rotated")


def relay_key_from_env(environ=None, log=print):
    """PLANECHAT_RELAY_KEY from the environment, canonicalised.

    Returns None when unset/empty (open relay). A legacy 5-digit key
    still works but logs a warning to rotate; the key itself is
    never logged. An invalid key exits with a clear message.
    """
    env = os.environ if environ is None else environ
    raw = env.get("PLANECHAT_RELAY_KEY") or None
    if raw is None:
        return None
    try:
        key = normalize_relay_key(raw)
    except ValueError as exc:
        raise SystemExit(f"PLANECHAT_RELAY_KEY: {exc}") from exc
    if is_legacy_relay_key(key):
        log("WARNING: PLANECHAT_RELAY_KEY is a legacy 5-digit key. "
            "It still works, but rotate it to a new 10-character "
            "letters-and-numbers key (A-Za-z0-9) when you can.")
    return key


def default_peer_id() -> str:
    """Stable per-Pi peerId from machine-id (hash only, never raw)."""
    seed = ""
    for path in ("/etc/machine-id", "/var/lib/dbus/machine-id"):
        try:
            with open(path, encoding="utf-8") as fh:
                seed = fh.read().strip()
            if seed:
                break
        except OSError:
            continue
    if not seed:
        seed = os.uname().nodename if hasattr(os, "uname") else "pi"
    suffix = hashlib.sha256(seed.encode()).hexdigest()[:6]
    return f"pi-relay-{suffix}"


class PiRelay:
    """RelayCore wiring, transport-agnostic and unit-testable.

    notify(frame_bytes) broadcasts one outbox frame to subscribed
    centrals (BlueZ D-Bus cannot target one central). conn_id is the
    BlueZ device object path, or ANON_CENTRAL on old BlueZ.
    """

    def __init__(self, notify, *, peer_id=None, name=P.RELAY_DEVICE_NAME,
                 private_key=None, log=print, now=time.monotonic):
        self._notify = notify
        self._log = log
        if private_key is not None:
            # Canonicalise (uppercase new keys; legacy 5-digit keys
            # pass through) so proofs entered in any case verify.
            private_key = normalize_relay_key(private_key)
        self.core = P.RelayCore(
            peer_id=peer_id or default_peer_id(), name=name,
            app=APP_TAG, private_key=private_key,
            send_frame=lambda _conn_id, frame: self._emit(frame),
            on_local_message=lambda _msg: log(
                "chat addressed to the relay itself dropped (nobody "
                "reads it); message a person in Nearby instead"),
            log=log, now=now)
        self._subscribed = set()

    def _emit(self, frame: bytes):
        # Broadcast: every subscribed central sees it; clients drop
        # frames addressed to someone else without ACKing.
        self._notify(bytes(frame))

    # BlueZ adapter events -------------------------------------------
    def central_subscribed(self, conn_id, mtu=None):
        self._subscribed.add(conn_id)
        self.core.connect(conn_id, att_payload=self._att(mtu))

    def central_unsubscribed(self, conn_id):
        self._subscribed.discard(conn_id)

    def central_disconnected(self, conn_id):
        self._subscribed.discard(conn_id)
        self.core.disconnect(conn_id)

    def write_inbox(self, conn_id, value: bytes, mtu=None):
        if conn_id not in self.core.centrals:
            self.core.connect(conn_id, att_payload=self._att(mtu))
        elif mtu:
            self.core.update_att_payload(conn_id, self._att(mtu))
        self.core.receive(conn_id, bytes(value))

    def tick(self):
        self.core.tick()

    @staticmethod
    def _att(mtu) -> int:
        # ATT payload = MTU - 3; unknown MTU means the 20-byte floor.
        try:
            return max(P.MIN_FRAME_BYTES, int(mtu) - 3)
        except (TypeError, ValueError):
            return P.MIN_FRAME_BYTES

    def status_line(self) -> str:
        centrals = [c for c in self.core.centrals.values() if c.peer_id]
        stored = sum(len(q) for q in self.core.stored.values())
        return (f"{self.core.name} ({self.core.peer_id}): "
                f"{len(centrals)} people connected, {stored} stored, "
                f"stats {self.core.stats}")


# ---- BlueZ D-Bus adapter (imports deferred: tests need no dbus) ----

BLUEZ = "org.bluez"
ADAPTER_IFACE = "org.bluez.Adapter1"
GATT_MANAGER_IFACE = "org.bluez.GattManager1"
LE_ADV_MANAGER_IFACE = "org.bluez.LEAdvertisingManager1"
GATT_SERVICE_IFACE = "org.bluez.GattService1"
GATT_CHRC_IFACE = "org.bluez.GattCharacteristic1"
LE_ADV_IFACE = "org.bluez.LEAdvertisement1"
PROPS_IFACE = "org.freedesktop.DBus.Properties"
OBJECT_MANAGER_IFACE = "org.freedesktop.DBus.ObjectManager"
APP_PATH = "/com/caspar/planechat"
SERVICE_PATH = APP_PATH + "/service0"
INBOX_PATH = SERVICE_PATH + "/char0"
OUTBOX_PATH = SERVICE_PATH + "/char1"
ADV_PATH = APP_PATH + "/advertisement0"


def run_bluez(adapter_name="hci0", name=P.RELAY_DEVICE_NAME,
              private_key=None, log=print):
    try:
        import dbus
        import dbus.mainloop.glib
        import dbus.service
        from gi.repository import GLib
    except ImportError as exc:
        raise SystemExit(
            f"missing BlueZ Python deps ({exc.name}). On Raspberry Pi "
            "OS: sudo apt install bluez python3-dbus python3-gi") from exc

    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    adapter_path = f"/org/bluez/{adapter_name}"
    try:
        adapter = bus.get_object(BLUEZ, adapter_path)
        adapter_props = dbus.Interface(adapter, PROPS_IFACE)
        adapter_props.Set(ADAPTER_IFACE, "Powered", dbus.Boolean(True))
        # Alias is what shows as the advertised local name fallback.
        adapter_props.Set(ADAPTER_IFACE, "Alias", dbus.String(name))
    except dbus.DBusException as exc:
        raise SystemExit(
            f"Bluetooth adapter {adapter_path} unavailable: {exc}. "
            "Check `bluetoothctl show` and that bluetoothd is running."
        ) from exc

    relay_holder = {}

    class Application(dbus.service.Object):
        @dbus.service.method(OBJECT_MANAGER_IFACE,
                             out_signature="a{oa{sa{sv}}}")
        def GetManagedObjects(self):
            return {
                SERVICE_PATH: {GATT_SERVICE_IFACE: {
                    "UUID": P.SERVICE_UUID, "Primary": True,
                    "Characteristics": dbus.Array(
                        [dbus.ObjectPath(INBOX_PATH),
                         dbus.ObjectPath(OUTBOX_PATH)], signature="o")}},
                INBOX_PATH: {GATT_CHRC_IFACE: {
                    "UUID": P.INBOX_UUID, "Service": dbus.ObjectPath(
                        SERVICE_PATH),
                    "Flags": dbus.Array(
                        ["write", "write-without-response"],
                        signature="s")}},
                OUTBOX_PATH: {GATT_CHRC_IFACE: {
                    "UUID": P.OUTBOX_UUID, "Service": dbus.ObjectPath(
                        SERVICE_PATH),
                    "Flags": dbus.Array(["notify"], signature="s")}},
            }

    class Inbox(dbus.service.Object):
        @dbus.service.method(GATT_CHRC_IFACE, in_signature="aya{sv}")
        def WriteValue(self, value, options):
            conn_id = str(options.get("device", ANON_CENTRAL))
            relay_holder["relay"].write_inbox(
                conn_id, bytes(value), mtu=options.get("mtu"))

        @dbus.service.method(PROPS_IFACE, in_signature="s",
                             out_signature="a{sv}")
        def GetAll(self, _interface):
            return {"UUID": P.INBOX_UUID,
                    "Service": dbus.ObjectPath(SERVICE_PATH),
                    "Flags": dbus.Array(
                        ["write", "write-without-response"],
                        signature="s")}

    class Outbox(dbus.service.Object):
        def __init__(self, bus_, path):
            super().__init__(bus_, path)
            self.notifying = False

        @dbus.service.method(GATT_CHRC_IFACE, in_signature="a{sv}")
        def StartNotify(self, options):
            self.notifying = True
            conn_id = str(options.get("device", ANON_CENTRAL))
            relay_holder["relay"].central_subscribed(
                conn_id, mtu=options.get("mtu"))

        @dbus.service.method(GATT_CHRC_IFACE)
        def StopNotify(self):
            self.notifying = False

        @dbus.service.method(PROPS_IFACE, in_signature="s",
                             out_signature="a{sv}")
        def GetAll(self, _interface):
            return {"UUID": P.OUTBOX_UUID,
                    "Service": dbus.ObjectPath(SERVICE_PATH),
                    "Flags": dbus.Array(["notify"], signature="s"),
                    "Notifying": dbus.Boolean(self.notifying)}

        @dbus.service.signal(PROPS_IFACE, signature="sa{sv}as")
        def PropertiesChanged(self, interface, changed, invalidated):
            pass

        def notify_frame(self, frame: bytes):
            if self.notifying:
                self.PropertiesChanged(
                    GATT_CHRC_IFACE,
                    {"Value": dbus.Array(frame, signature="y")}, [])

    class Advertisement(dbus.service.Object):
        @dbus.service.method(PROPS_IFACE, in_signature="s",
                             out_signature="a{sv}")
        def GetAll(self, _interface):
            return {"Type": "peripheral",
                    "ServiceUUIDs": dbus.Array([P.SERVICE_UUID],
                                               signature="s"),
                    "LocalName": dbus.String(name),
                    "Includes": dbus.Array(["tx-power"], signature="s")}

        @dbus.service.method(LE_ADV_IFACE)
        def Release(self):
            log("advertisement released by BlueZ")

    app = Application(bus, APP_PATH)
    inbox = Inbox(bus, INBOX_PATH)
    outbox = Outbox(bus, OUTBOX_PATH)
    advertisement = Advertisement(bus, ADV_PATH)
    _ = (app, inbox, advertisement)  # keep refs for the main loop

    relay = PiRelay(outbox.notify_frame, name=name,
                    private_key=private_key, log=log)
    relay_holder["relay"] = relay

    # Watch device disconnects so directory/store stay honest.
    def on_props_changed(interface, changed, _invalidated, path=None):
        if interface == "org.bluez.Device1" and \
                changed.get("Connected") is False and path:
            relay.central_disconnected(str(path))

    bus.add_signal_receiver(
        on_props_changed, dbus_interface=PROPS_IFACE,
        signal_name="PropertiesChanged", path_keyword="path")

    def on_registered(what):
        return lambda: log(f"{what} registered; advertising as "
                           f"{name!r} ({relay.core.peer_id})")

    def on_register_error(what):
        return lambda exc: log(f"failed to register {what}: {exc}")

    gatt_manager = dbus.Interface(adapter, GATT_MANAGER_IFACE)
    gatt_manager.RegisterApplication(
        APP_PATH, {}, reply_handler=on_registered("GATT application"),
        error_handler=on_register_error("GATT application"))
    adv_manager = dbus.Interface(adapter, LE_ADV_MANAGER_IFACE)
    adv_manager.RegisterAdvertisement(
        ADV_PATH, {}, reply_handler=on_registered("advertisement"),
        error_handler=on_register_error("advertisement"))

    def every_second():
        relay.tick()
        return True

    GLib.timeout_add_seconds(1, every_second)
    log("PlaneChat Pi relay starting — Ctrl-C to stop. "
        "Follow airline/crew Bluetooth instructions.")
    try:
        GLib.MainLoop().run()
    except KeyboardInterrupt:
        log(relay.status_line())


def main(argv=None):
    parser = argparse.ArgumentParser(
        description="PlaneChat Raspberry Pi Bluetooth relay")
    parser.add_argument("--adapter", default="hci0",
                        help="BlueZ adapter (default hci0)")
    parser.add_argument("--name", default=P.RELAY_DEVICE_NAME,
                        help='advertised name (default "PlaneChat Relay"; '
                             "clients filter on this exact name)")
    args = parser.parse_args(argv)
    # New 10-char key normalised to uppercase; legacy 5-digit key
    # accepted with a rotate warning; anything else exits clearly.
    key = relay_key_from_env()
    run_bluez(adapter_name=args.adapter, name=args.name,
              private_key=key)


if __name__ == "__main__":
    main()
