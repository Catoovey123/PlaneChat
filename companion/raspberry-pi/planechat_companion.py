#!/usr/bin/env python3
"""PlaneChat companion for Raspberry Pi (BlueZ GATT peripheral).

Advertises the PlaneChat service, accepts centrals (Bluefy/Chrome
phones), relays phone <-> Pi <-> phone with store-and-forward, and
offers a console chat. All protocol logic is in ../protocol.py
(unit-tested); this file is only the BlueZ D-Bus adapter.

Honest limits: not yet run on physical Pi hardware by the authors.
BlueZ notifications broadcast to all subscribed centrals — clients
drop frames addressed elsewhere without ACKing, so routing is
correct but a modified client in range can read relayed text.
Identity is self-asserted; text is plaintext on the radio and in
the relay store (RAM only). Private mode is a 5-digit convenience
gate, not strong crypto. See ../../docs/SECURITY.md.
"""

import argparse
import pathlib
import sys
import threading

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))
import protocol as P  # noqa: E402

try:
    import dbus
    import dbus.mainloop.glib
    import dbus.service
    from gi.repository import GLib
except ImportError as exc:  # pragma: no cover - Pi only
    sys.exit(f"Missing BlueZ Python deps ({exc}). Install: "
             "sudo apt install -y bluez python3-dbus python3-gi")

BLUEZ = "org.bluez"
ADAPTER_IFACE = "org.bluez.Adapter1"
GATT_MANAGER_IFACE = "org.bluez.GattManager1"
LE_ADVERTISING_MANAGER_IFACE = "org.bluez.LEAdvertisingManager1"
GATT_SERVICE_IFACE = "org.bluez.GattService1"
GATT_CHRC_IFACE = "org.bluez.GattCharacteristic1"
LE_ADVERTISEMENT_IFACE = "org.bluez.LEAdvertisement1"
DBUS_OM_IFACE = "org.freedesktop.DBus.ObjectManager"
DBUS_PROP_IFACE = "org.freedesktop.DBus.Properties"
APP_PATH = "/org/planechat/companion"
SERVICE_PATH = APP_PATH + "/service0"
INBOX_PATH = SERVICE_PATH + "/inbox"
OUTBOX_PATH = SERVICE_PATH + "/outbox"
ADVERT_PATH = APP_PATH + "/advertisement0"

core = None
outbox_char = None
main_loop = None


def log(line):
    print(f"[planechat] {line}", flush=True)


def send_frame(conn_id, frame):
    # BlueZ notifies all subscribed centrals; conn_id is advisory.
    if outbox_char is not None:
        outbox_char.notify(frame)


def on_local_message(msg):
    sender = (msg.get("from") or {}).get("name", "peer")
    print(f"\n{sender}: {msg['text']}\n> ", end="", flush=True)


class Advertisement(dbus.service.Object):
    def __init__(self, bus, name):
        self.path = ADVERT_PATH
        self.name = name
        super().__init__(bus, self.path)

    def get_properties(self):
        return {
            LE_ADVERTISEMENT_IFACE: {
                "Type": "peripheral",
                "ServiceUUIDs": dbus.Array([P.SERVICE_UUID], signature="s"),
                "LocalName": dbus.String(self.name),
                "Includes": dbus.Array(["tx-power"], signature="s"),
            }
        }

    @dbus.service.method(DBUS_PROP_IFACE, in_signature="s",
                         out_signature="a{sv}")
    def GetAll(self, interface):
        return self.get_properties().get(interface, {})

    @dbus.service.method(LE_ADVERTISEMENT_IFACE, in_signature="",
                         out_signature="")
    def Release(self):
        log("advertisement released")


class Characteristic(dbus.service.Object):
    def __init__(self, bus, path, uuid, flags, service_path):
        self.path = path
        self.uuid = uuid
        self.flags = flags
        self.service_path = service_path
        self.notifying = False
        super().__init__(bus, path)

    def get_properties(self):
        return {
            GATT_CHRC_IFACE: {
                "Service": dbus.ObjectPath(self.service_path),
                "UUID": self.uuid,
                "Flags": dbus.Array(self.flags, signature="s"),
            }
        }

    @dbus.service.method(DBUS_PROP_IFACE, in_signature="s",
                         out_signature="a{sv}")
    def GetAll(self, interface):
        return self.get_properties().get(interface, {})

    @dbus.service.signal(DBUS_PROP_IFACE, signature="sa{sv}as")
    def PropertiesChanged(self, interface, changed, invalidated):
        pass

    def notify(self, frame):
        if self.notifying:
            self.PropertiesChanged(
                GATT_CHRC_IFACE,
                {"Value": dbus.Array(frame, signature="y")}, [])


class InboxCharacteristic(Characteristic):
    def __init__(self, bus):
        super().__init__(bus, INBOX_PATH, P.INBOX_UUID,
                         ["write", "write-without-response"], SERVICE_PATH)

    @dbus.service.method(GATT_CHRC_IFACE, in_signature="aya{sv}",
                         out_signature="")
    def WriteValue(self, value, options):
        # BlueZ may pass options["device"] on newer versions; without
        # it, multi-phone attribution falls back to a single conn id
        # (relay still works for one phone; upgrade BlueZ for two).
        conn_id = str(options.get("device", "central")) \
            if isinstance(options, dict) else "central"
        if core is not None:
            if conn_id not in core.centrals:
                core.connect(conn_id)
            core.receive(conn_id, bytes(value))


class OutboxCharacteristic(Characteristic):
    def __init__(self, bus):
        super().__init__(bus, OUTBOX_PATH, P.OUTBOX_UUID,
                         ["notify"], SERVICE_PATH)

    @dbus.service.method(GATT_CHRC_IFACE, in_signature="",
                         out_signature="")
    def StartNotify(self):
        self.notifying = True
        log("central subscribed to outbox notifications")

    @dbus.service.method(GATT_CHRC_IFACE, in_signature="",
                         out_signature="")
    def StopNotify(self):
        self.notifying = False


class Service(dbus.service.Object):
    def __init__(self, bus):
        self.path = SERVICE_PATH
        super().__init__(bus, self.path)

    def get_properties(self):
        return {
            GATT_SERVICE_IFACE: {
                "UUID": P.SERVICE_UUID,
                "Primary": True,
                "Characteristics": dbus.Array(
                    [dbus.ObjectPath(INBOX_PATH),
                     dbus.ObjectPath(OUTBOX_PATH)], signature="o"),
            }
        }

    @dbus.service.method(DBUS_PROP_IFACE, in_signature="s",
                         out_signature="a{sv}")
    def GetAll(self, interface):
        return self.get_properties().get(interface, {})


class Application(dbus.service.Object):
    def __init__(self, bus):
        self.service = Service(bus)
        self.inbox = InboxCharacteristic(bus)
        self.outbox = OutboxCharacteristic(bus)
        super().__init__(bus, APP_PATH)

    @dbus.service.method(DBUS_OM_IFACE, in_signature="",
                         out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        return {
            SERVICE_PATH: self.service.get_properties(),
            INBOX_PATH: self.inbox.get_properties(),
            OUTBOX_PATH: self.outbox.get_properties(),
        }


def find_adapter(bus, suffix=None):
    manager = dbus.Interface(
        bus.get_object(BLUEZ, "/"), DBUS_OM_IFACE)
    for path, interfaces in manager.GetManagedObjects().items():
        if GATT_MANAGER_IFACE in interfaces and \
                LE_ADVERTISING_MANAGER_IFACE in interfaces:
            if suffix is None or path.endswith(suffix):
                return path
    return None


def console_thread():
    print("Console: type to broadcast, /to <peerId> <text>, "
          "/stats, /quit")
    while True:
        try:
            line = input("> ").strip()
        except (EOFError, KeyboardInterrupt):
            if main_loop:
                main_loop.quit()
            return
        if not line or core is None:
            continue
        if line == "/quit":
            if main_loop:
                main_loop.quit()
            return
        if line == "/stats":
            print(core.stats)
            print("centrals:",
                  [c.peer_id for c in core.centrals.values()])
            continue
        if line.startswith("/to "):
            parts = line[4:].split(" ", 1)
            if len(parts) == 2:
                status = core.send_local(parts[1], to=parts[0])
                print(f"ack status {status}")
            continue
        status = core.send_local(line, to="*")
        print(f"ack status {status}")


def main():
    global core, outbox_char, main_loop
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--name", default="PlaneChat Pi",
                        help="advertised Bluetooth name")
    parser.add_argument("--peer-id", default="companion-pi-1",
                        help="stable peer id (4-64 chars [A-Za-z0-9._-])")
    parser.add_argument("--adapter", default=None,
                        help="adapter suffix, e.g. hci0")
    parser.add_argument("--private-key", default=None, metavar="12345",
                        help="require this 5-digit key to use the "
                             "companion (convenience gate)")
    parser.add_argument("--no-console", action="store_true",
                        help="headless (systemd)")
    args = parser.parse_args()
    if args.private_key is not None and \
            not P.is_valid_private_key(args.private_key):
        sys.exit("--private-key must be exactly 5 digits")

    core = P.RelayCore(
        peer_id=args.peer_id, name=args.name, send_frame=send_frame,
        on_local_message=on_local_message, log=log,
        app="planechat-companion-pi", private_key=args.private_key)

    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    bus = dbus.SystemBus()
    adapter_path = find_adapter(bus, args.adapter)
    if not adapter_path:
        sys.exit("No Bluetooth adapter with GATT + LE advertising. "
                 "Check: bluetoothctl show; rfkill list; "
                 "systemctl status bluetooth")
    adapter = dbus.Interface(
        bus.get_object(BLUEZ, adapter_path), DBUS_PROP_IFACE)
    adapter.Set(ADAPTER_IFACE, "Powered", dbus.Boolean(True))
    adapter.Set(ADAPTER_IFACE, "Alias", args.name)

    app = Application(bus)
    outbox_char = app.outbox
    advert = Advertisement(bus, args.name)

    gatt_manager = dbus.Interface(
        bus.get_object(BLUEZ, adapter_path), GATT_MANAGER_IFACE)
    ad_manager = dbus.Interface(
        bus.get_object(BLUEZ, adapter_path), LE_ADVERTISING_MANAGER_IFACE)

    def on_registered():
        log(f"advertising '{args.name}' ({P.SERVICE_UUID})")

    def on_error(error):
        log(f"registration failed: {error}")
        if main_loop:
            main_loop.quit()

    gatt_manager.RegisterApplication(
        APP_PATH, {}, reply_handler=on_registered, error_handler=on_error)
    ad_manager.RegisterAdvertisement(
        ADVERT_PATH, {}, reply_handler=lambda: None,
        error_handler=on_error)

    main_loop = GLib.MainLoop()
    GLib.timeout_add(250, lambda: (core.tick(), True)[1])
    if not args.no_console:
        threading.Thread(target=console_thread, daemon=True).start()
    try:
        main_loop.run()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
