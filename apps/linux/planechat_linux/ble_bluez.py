"""BlueZ D-Bus adapter: peripheral (advertise + GATT server) and
central (scan/connect/GATT client) at once, like the other native
apps. Imports are deferred — core/model/tests need no dbus/gi.

Distro packages: bluez python3-dbus python3-gi (Debian/Ubuntu names).
Honest limits, same as the Pi relay: BlueZ notifications broadcast to
every subscribed central (clients drop spill), WriteValue's device
option identifies the writer on BlueZ >= 5.43-ish, BLE traffic is
plaintext, identity is self-asserted. Not yet validated on physical
hardware — see README.
"""
from __future__ import annotations

from ._protocol import P
from .core import CentralSession, PeripheralHost

BLUEZ = "org.bluez"
ADAPTER_IFACE = "org.bluez.Adapter1"
DEVICE_IFACE = "org.bluez.Device1"
GATT_MANAGER_IFACE = "org.bluez.GattManager1"
LE_ADV_MANAGER_IFACE = "org.bluez.LEAdvertisingManager1"
GATT_SERVICE_IFACE = "org.bluez.GattService1"
GATT_CHRC_IFACE = "org.bluez.GattCharacteristic1"
LE_ADV_IFACE = "org.bluez.LEAdvertisement1"
PROPS_IFACE = "org.freedesktop.DBus.Properties"
OBJECT_MANAGER_IFACE = "org.freedesktop.DBus.ObjectManager"
APP_PATH = "/com/caspar/planechat/linux"
SERVICE_PATH = APP_PATH + "/service0"
INBOX_PATH = SERVICE_PATH + "/char0"
OUTBOX_PATH = SERVICE_PATH + "/char1"
ADV_PATH = APP_PATH + "/advertisement0"


class BluezUnavailable(RuntimeError):
    pass


def _import_dbus():
    try:
        import dbus
        import dbus.mainloop.glib
        import dbus.service
        from gi.repository import GLib
    except ImportError as exc:
        raise BluezUnavailable(
            f"missing BlueZ Python deps ({exc.name}). Install: "
            "sudo apt install bluez python3-dbus python3-gi "
            "(Debian/Ubuntu) or your distro's equivalents.") from exc
    return dbus, GLib


def bluez_status() -> dict:
    """Cheap check for Settings: deps present? adapter powered?"""
    try:
        dbus, _glib = _import_dbus()
    except BluezUnavailable as exc:
        return {"available": False, "detail": str(exc)}
    try:
        bus = dbus.SystemBus()
        manager = dbus.Interface(
            bus.get_object(BLUEZ, "/"), OBJECT_MANAGER_IFACE)
        objects = manager.GetManagedObjects()
    except Exception as exc:  # dbus errors vary by distro
        return {"available": False,
                "detail": f"BlueZ not reachable: {exc}"}
    adapters = [path for path, ifaces in objects.items()
                if ADAPTER_IFACE in ifaces]
    if not adapters:
        return {"available": False,
                "detail": "No Bluetooth adapter found (bluetoothctl show)."}
    powered = any(bool(objects[a][ADAPTER_IFACE].get("Powered"))
                  for a in adapters)
    return {"available": True, "powered": powered,
            "adapters": [str(a) for a in adapters],
            "detail": "Bluetooth on" if powered else "Bluetooth is off"}


class BluezTransport:
    """Owns the GLib main loop integration. The GUI calls start(),
    then pumps GLib via poll() from its own timer (Tk) so no thread
    touches widgets. Headless use: run() blocks in GLib.MainLoop.
    """

    def __init__(self, state, on_event, log=lambda _l: None,
                 adapter_name="hci0"):
        self.state = state
        self._on_event = on_event
        self._log = log
        self.adapter_name = adapter_name
        self.host: PeripheralHost | None = None
        self.sessions: dict[str, CentralSession] = {}  # device path ->
        self._dbus = None
        self._glib = None
        self._bus = None
        self._outbox_obj = None
        self._keep_refs = []
        self._context = None

    # -- setup -------------------------------------------------------
    def start(self):
        dbus, GLib = _import_dbus()
        self._dbus, self._glib = dbus, GLib
        dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
        self._bus = dbus.SystemBus()
        adapter_path = f"/org/bluez/{self.adapter_name}"
        try:
            adapter = self._bus.get_object(BLUEZ, adapter_path)
            props = dbus.Interface(adapter, PROPS_IFACE)
            props.Set(ADAPTER_IFACE, "Powered", dbus.Boolean(True))
            props.Set(ADAPTER_IFACE, "Alias",
                      dbus.String(self.state.username or "PlaneChat"))
        except Exception as exc:
            raise BluezUnavailable(
                f"Bluetooth adapter {adapter_path} unavailable: {exc}. "
                "Check `bluetoothctl show` and that bluetoothd runs."
            ) from exc
        self._adapter = adapter
        self._register_peripheral()
        self._bus.add_signal_receiver(
            self._on_props_changed, dbus_interface=PROPS_IFACE,
            signal_name="PropertiesChanged", path_keyword="path")
        self._bus.add_signal_receiver(
            self._on_interfaces_added,
            dbus_interface=OBJECT_MANAGER_IFACE,
            signal_name="InterfacesAdded")
        GLib.timeout_add_seconds(1, self._every_second)
        self._context = GLib.MainContext.default()
        self._log("PlaneChat Linux Bluetooth started "
                  f"({self.state.peer_id})")

    def poll(self):
        """Pump pending GLib/D-Bus events once (GUI timer calls this)."""
        if self._context is not None:
            while self._context.pending():
                self._context.iteration(False)

    def run(self):
        self.start()
        try:
            self._glib.MainLoop().run()
        except KeyboardInterrupt:
            pass

    def _every_second(self):
        if self.host:
            self.host.tick()
        for session in list(self.sessions.values()):
            session.tick()
        return True

    # -- peripheral ----------------------------------------------------
    def _register_peripheral(self):
        dbus = self._dbus
        holder = {}

        class Application(dbus.service.Object):
            @dbus.service.method(OBJECT_MANAGER_IFACE,
                                 out_signature="a{oa{sa{sv}}}")
            def GetManagedObjects(self):
                return {
                    SERVICE_PATH: {GATT_SERVICE_IFACE: {
                        "UUID": P.SERVICE_UUID, "Primary": True,
                        "Characteristics": dbus.Array(
                            [dbus.ObjectPath(INBOX_PATH),
                             dbus.ObjectPath(OUTBOX_PATH)],
                            signature="o")}},
                    INBOX_PATH: {GATT_CHRC_IFACE: {
                        "UUID": P.INBOX_UUID,
                        "Service": dbus.ObjectPath(SERVICE_PATH),
                        "Flags": dbus.Array(
                            ["write", "write-without-response"],
                            signature="s")}},
                    OUTBOX_PATH: {GATT_CHRC_IFACE: {
                        "UUID": P.OUTBOX_UUID,
                        "Service": dbus.ObjectPath(SERVICE_PATH),
                        "Flags": dbus.Array(["notify"], signature="s")}},
                }

        class Inbox(dbus.service.Object):
            @dbus.service.method(GATT_CHRC_IFACE, in_signature="aya{sv}")
            def WriteValue(self, value, options):
                conn = str(options.get("device", "unknown-central"))
                holder["host"].write_inbox(conn, bytes(value),
                                           mtu=options.get("mtu"))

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
                conn = str(options.get("device", "unknown-central"))
                holder["host"].central_subscribed(
                    conn, mtu=options.get("mtu"))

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

        name = self.state.username or "PlaneChat"

        class Advertisement(dbus.service.Object):
            @dbus.service.method(PROPS_IFACE, in_signature="s",
                                 out_signature="a{sv}")
            def GetAll(self, _interface):
                return {"Type": "peripheral",
                        "ServiceUUIDs": dbus.Array([P.SERVICE_UUID],
                                                   signature="s"),
                        "LocalName": dbus.String(name),
                        "Includes": dbus.Array(["tx-power"],
                                               signature="s")}

            @dbus.service.method(LE_ADV_IFACE)
            def Release(self):
                pass

        app = Application(self._bus, APP_PATH)
        inbox = Inbox(self._bus, INBOX_PATH)
        outbox = Outbox(self._bus, OUTBOX_PATH)
        adv = Advertisement(self._bus, ADV_PATH)
        self._keep_refs += [app, inbox, outbox, adv]
        self._outbox_obj = outbox
        self.host = PeripheralHost(self.state, outbox.notify_frame,
                                   self._on_event, log=self._log)
        holder["host"] = self.host
        gatt = self._dbus.Interface(self._adapter, GATT_MANAGER_IFACE)
        gatt.RegisterApplication(
            APP_PATH, {},
            reply_handler=lambda: self._log("GATT application registered"),
            error_handler=lambda e: self._log(
                f"GATT registration failed: {e}"))
        adv_mgr = self._dbus.Interface(self._adapter,
                                       LE_ADV_MANAGER_IFACE)
        adv_mgr.RegisterAdvertisement(
            ADV_PATH, {},
            reply_handler=lambda: self._log(
                f"advertising as {name!r}"),
            error_handler=lambda e: self._log(
                f"advertisement failed: {e}"))

    # -- central -------------------------------------------------------
    def start_discovery(self):
        """Scan for the PlaneChat service (peers + ESP32/Pi relays)."""
        dbus = self._dbus
        adapter = dbus.Interface(self._adapter, ADAPTER_IFACE)
        try:
            adapter.SetDiscoveryFilter({
                "UUIDs": dbus.Array([P.SERVICE_UUID], signature="s"),
                "Transport": dbus.String("le")})
        except Exception as exc:
            self._log(f"discovery filter failed: {exc}")
        adapter.StartDiscovery(
            reply_handler=lambda: self._log("scanning for PlaneChat…"),
            error_handler=lambda e: self._log(f"scan failed: {e}"))

    def stop_discovery(self):
        try:
            self._dbus.Interface(
                self._adapter, ADAPTER_IFACE).StopDiscovery()
        except Exception:
            pass

    def connect_device(self, device_path: str):
        """Connect out to a discovered device; session starts on
        ServicesResolved with inbox/outbox characteristics found."""
        dbus = self._dbus
        device = self._bus.get_object(BLUEZ, device_path)
        iface = dbus.Interface(device, DEVICE_IFACE)
        iface.Connect(
            reply_handler=lambda: self._log(
                f"connected {device_path}, resolving services…"),
            error_handler=lambda e: self._on_event(
                {"kind": "ble-error", "detail": f"connect failed: {e}"}))

    def _on_interfaces_added(self, path, interfaces):
        props = interfaces.get(DEVICE_IFACE)
        if props and P.SERVICE_UUID in [
                str(u).lower() for u in props.get("UUIDs", [])]:
            self._on_event({
                "kind": "discovered", "path": str(path),
                "name": str(props.get("Name") or props.get("Alias")
                            or "PlaneChat device"),
                "rssi": int(props["RSSI"]) if "RSSI" in props else None,
                "isRelayName": str(props.get("Name") or "")
                == P.RELAY_DEVICE_NAME})

    def _on_props_changed(self, interface, changed, _invalidated,
                          path=None):
        if interface == DEVICE_IFACE and path:
            if changed.get("Connected") is False:
                if self.host:
                    self.host.central_disconnected(str(path))
                self.sessions.pop(str(path), None)
            if changed.get("ServicesResolved") is True:
                self._open_session(str(path))
            if "RSSI" in changed:
                self._on_event({"kind": "rssi", "path": str(path),
                                "rssi": int(changed["RSSI"])})
        if interface == GATT_CHRC_IFACE and "Value" in changed and path:
            # Notification on a remote outbox characteristic.
            for device_path, session in self.sessions.items():
                if str(path).startswith(device_path):
                    session.receive(bytes(changed["Value"]))
                    break

    def _open_session(self, device_path: str):
        dbus = self._dbus
        manager = dbus.Interface(self._bus.get_object(BLUEZ, "/"),
                                 OBJECT_MANAGER_IFACE)
        inbox_path = outbox_path = None
        for path, ifaces in manager.GetManagedObjects().items():
            if not str(path).startswith(device_path):
                continue
            chrc = ifaces.get(GATT_CHRC_IFACE)
            if not chrc:
                continue
            uuid = str(chrc.get("UUID", "")).lower()
            if uuid == P.INBOX_UUID:
                inbox_path = str(path)
            elif uuid == P.OUTBOX_UUID:
                outbox_path = str(path)
        if not inbox_path or not outbox_path:
            self._on_event({"kind": "ble-error",
                            "detail": "PlaneChat characteristics "
                                      "not found on that device"})
            return
        inbox = dbus.Interface(self._bus.get_object(BLUEZ, inbox_path),
                               GATT_CHRC_IFACE)
        outbox = dbus.Interface(self._bus.get_object(BLUEZ, outbox_path),
                                GATT_CHRC_IFACE)

        def send_frame(frame: bytes):
            inbox.WriteValue(dbus.Array(frame, signature="y"), {},
                             reply_handler=lambda: None,
                             error_handler=lambda e: self._log(
                                 f"write failed: {e}"))

        session = CentralSession(self.state, send_frame, self._on_event,
                                 log=self._log)
        self.sessions[device_path] = session
        outbox.StartNotify(
            reply_handler=session.start,
            error_handler=lambda e: self._on_event(
                {"kind": "ble-error", "detail": f"notify failed: {e}"}))
