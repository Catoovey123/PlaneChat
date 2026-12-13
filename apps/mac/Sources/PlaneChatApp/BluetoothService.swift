import Foundation
import CoreBluetooth
import PlaneChatCore

/// CoreBluetooth, both roles at once (native apps may be peripheral +
/// central and talk phone-to-phone where the OS allows):
/// - Peripheral: advertises the PlaneChat service, receives frames on the
///   inbox characteristic, pushes frames on the outbox (notify).
/// - Central: scans for the service, connects, writes frames to the
///   peer's inbox, subscribes to the peer's outbox.
/// Background behaviour is whatever the OS allows — iOS restricts
/// background advertising/scanning, so keep the app open on the plane.
final class BluetoothService: NSObject {
    var onFrameData: ((Data) -> Void)?
    var onPeerSeen: ((_ rssi: Int) -> Void)?
    var onLinkChange: ((_ connected: Bool) -> Void)?
    var onStateChange: ((String) -> Void)?

    private var central: CBCentralManager!
    private var peripheral: CBPeripheralManager!
    private var inboxChar: CBMutableCharacteristic!
    private var outboxChar: CBMutableCharacteristic!
    private var centrals: [CBCentral] = []
    private var links: [UUID: CBPeripheral] = [:]
    private var remoteInbox: [UUID: CBCharacteristic] = [:]
    private var displayName = "PlaneChat"
    /// Off until the profile sheet is saved (and after Erase
    /// everything): delegate state callbacks must not scan/advertise
    /// a name the user has not chosen.
    private var enabled = false
    private let serviceUUID = CBUUID(string: PlaneProtocol.serviceUUID)
    private let inboxUUID = CBUUID(string: PlaneProtocol.inboxUUID)
    private let outboxUUID = CBUUID(string: PlaneProtocol.outboxUUID)

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
        peripheral = CBPeripheralManager(delegate: self, queue: .main)
    }

    func start(displayName: String) {
        enabled = true
        self.displayName = displayName
        if central.state == .poweredOn { scan() }
        if peripheral.state == .poweredOn { advertise() }
    }

    /// Name edited in the profile sheet: re-advertise under the new
    /// local name. The service/characteristics are reused (see
    /// advertise()), so subscribed centrals keep their link; the model
    /// also re-hellos so connected peers update at once.
    func updateDisplayName(_ name: String) {
        displayName = name
        guard peripheral.state == .poweredOn else { return }
        peripheral.stopAdvertising()
        advertise()
    }

    func stop() {
        enabled = false
        central.stopScan()
        peripheral.stopAdvertising()
        for link in links.values { central.cancelPeripheralConnection(link) }
    }

    private func scan() {
        guard enabled else { return }
        central.scanForPeripherals(withServices: [serviceUUID],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    private func advertise() {
        guard enabled else { return }
        // Build the service once; re-advertising for a name change must
        // not replace the characteristics centrals are subscribed to.
        if inboxChar == nil {
            inboxChar = CBMutableCharacteristic(type: inboxUUID,
                                                properties: [.write, .writeWithoutResponse],
                                                value: nil, permissions: [.writeable])
            outboxChar = CBMutableCharacteristic(type: outboxUUID, properties: [.notify],
                                                 value: nil, permissions: [.readable])
            let service = CBMutableService(type: serviceUUID, primary: true)
            service.characteristics = [inboxChar, outboxChar]
            peripheral.removeAllServices()
            peripheral.add(service)
        }
        peripheral.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: [serviceUUID],
            CBAdvertisementDataLocalNameKey: displayName,
        ])
    }

    /// Largest frame we can receive as a central (ATT payload = MTU - 3),
    /// advertised as maxFrame in hello. iOS typically gives 182.
    var receiveMaxFrame: Int {
        let lengths = links.values.filter { $0.state == .connected }
            .map { $0.maximumWriteValueLength(for: .withResponse) }
        return max(PlaneProtocol.defaultMaxFrame, lengths.min() ?? 182)
    }

    /// Send already-framed bytes over every live link. Returns true if at
    /// least one link accepted them.
    @discardableResult
    func send(frames: [Data]) -> Bool {
        var sent = false
        for (id, link) in links where link.state == .connected {
            guard let inbox = remoteInbox[id] else { continue }
            for frame in frames { link.writeValue(frame, for: inbox, type: .withResponse) }
            sent = true
        }
        if !centrals.isEmpty {
            for frame in frames {
                if peripheral.updateValue(frame, for: outboxChar, onSubscribedCentrals: centrals) {
                    sent = true
                }
            }
        }
        return sent
    }

    var hasAnyLink: Bool {
        !centrals.isEmpty || links.values.contains { $0.state == .connected }
    }
}

extension BluetoothService: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ manager: CBCentralManager) {
        onStateChange?(manager.state == .poweredOn ? "Bluetooth on" : "Bluetooth unavailable")
        if manager.state == .poweredOn { scan() }
    }
    func centralManager(_ manager: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        onPeerSeen?(RSSI.intValue)
        if links[peripheral.identifier] == nil {
            links[peripheral.identifier] = peripheral
            peripheral.delegate = self
            manager.connect(peripheral, options: nil)
        }
    }
    func centralManager(_ manager: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([serviceUUID])
    }
    func centralManager(_ manager: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        remoteInbox[peripheral.identifier] = nil
        links[peripheral.identifier] = nil
        onLinkChange?(false)
    }
    func centralManager(_ manager: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        links[peripheral.identifier] = nil
        onLinkChange?(false)
    }
}

extension BluetoothService: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for service in peripheral.services ?? [] where service.uuid == serviceUUID {
            peripheral.discoverCharacteristics([inboxUUID, outboxUUID], for: service)
        }
    }
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        for characteristic in service.characteristics ?? [] {
            if characteristic.uuid == inboxUUID { remoteInbox[peripheral.identifier] = characteristic }
            if characteristic.uuid == outboxUUID { peripheral.setNotifyValue(true, for: characteristic) }
        }
        onLinkChange?(true) // link usable: model sends hello + flushes queue
    }
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let value = characteristic.value { onFrameData?(value) }
    }
}

extension BluetoothService: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ manager: CBPeripheralManager) {
        if manager.state == .poweredOn {
            onStateChange?("Bluetooth on")
            advertise()
        }
    }
    func peripheralManager(_ manager: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests {
            if let value = request.value { onFrameData?(value) }
            manager.respond(to: request, withResult: .success)
        }
    }
    func peripheralManager(_ manager: CBPeripheralManager, central: CBCentral,
                           didSubscribeTo characteristic: CBCharacteristic) {
        if !centrals.contains(where: { $0.identifier == central.identifier }) {
            centrals.append(central)
        }
        onLinkChange?(true)
    }
    func peripheralManager(_ manager: CBPeripheralManager, central: CBCentral,
                           didUnsubscribeFrom characteristic: CBCharacteristic) {
        centrals.removeAll { $0.identifier == central.identifier }
        onLinkChange?(false)
    }
}
