package com.caspar.planechat.ble

// NearbyBle.kt — PlaneChat Bluetooth LE discovery + links (Android).
// Host: BluetoothLeAdvertiser + BluetoothGattServer (Inbox write,
// Outbox notify + CCCD). Guest: BluetoothLeScanner filtered on the
// PlaneChat service UUID, connectGatt, request MTU, write Inbox,
// subscribe Outbox. Per-device notifications, so pass-on traffic is
// targeted (still plaintext on air). Background hosting needs the
// foreground service (see manifest); keep app open in cabin for best
// results. Uncompiled on Linux — verify on hardware.
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothGattServer
import android.bluetooth.BluetoothGattServerCallback
import android.bluetooth.BluetoothGattService
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.os.Build
import android.os.ParcelUuid
import com.caspar.planechat.protocol.MeshRouter
import com.caspar.planechat.protocol.PlaneChatProtocol

@SuppressLint("MissingPermission") // runtime permissions requested in MainActivity
class NearbyBle(private val context: Context, private val router: MeshRouter) {
    var onLog: ((String) -> Unit)? = null
    var hostStatus: String = "Off"; private set
    var guestStatus: String = "Off"; private set

    private val manager: BluetoothManager? =
        context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
    private val adapter: BluetoothAdapter? get() = manager?.adapter

    private var gattServer: BluetoothGattServer? = null
    private var outboxChar: BluetoothGattCharacteristic? = null
    private val subscribedGuests = mutableMapOf<String, BluetoothDevice>()
    private val guestMtu = mutableMapOf<String, Int>()

    private var scanner: BluetoothLeScanner? = null
    private val guestLinks = mutableMapOf<String, BluetoothGatt>()
    private val guestInboxs = mutableMapOf<String, BluetoothGattCharacteristic>()
    private val connecting = mutableSetOf<String>()
    private val lastRssi = mutableMapOf<String, Int>()

    init { router.sendPacket = { linkId, packet -> sendPacket(linkId, packet) } }

    private fun log(msg: String) { onLog?.invoke(msg) }

    // ---------- host ----------
    fun startHosting() {
        val bt = adapter
        if (bt == null || !bt.isEnabled) {
            hostStatus = "Bluetooth is off"; log(hostStatus); return
        }
        val advertiser = bt.bluetoothLeAdvertiser
        if (advertiser == null) {
            hostStatus = "This phone can't advertise (hosting unavailable)"
            log(hostStatus); return
        }
        openGattServer()
        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setConnectable(true)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_MEDIUM)
            .build()
        // Service UUID in primary advertisement (discovery filters on it);
        // name in scan response to stay inside the 31-byte legacy limit.
        val data = AdvertiseData.Builder()
            .addServiceUuid(ParcelUuid(PlaneChatProtocol.SERVICE_UUID))
            .setIncludeDeviceName(false)
            .build()
        val scanResponse = AdvertiseData.Builder()
            .setIncludeDeviceName(true)
            .build()
        advertiser.startAdvertising(settings, data, scanResponse,
            object : AdvertiseCallback() {
                override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
                    hostStatus = "Visible to nearby passengers"; log(hostStatus)
                }
                override fun onStartFailure(errorCode: Int) {
                    hostStatus = "Advertising failed ($errorCode)"; log(hostStatus)
                }
            })
        hostStatus = "Starting…"
    }

    fun stopHosting() {
        try { adapter?.bluetoothLeAdvertiser?.stopAdvertising(
            object : AdvertiseCallback() {}) } catch (e: Exception) { }
        subscribedGuests.keys.toList().forEach { router.linkDown(it) }
        subscribedGuests.clear()
        try { gattServer?.close() } catch (e: Exception) { }
        gattServer = null
        hostStatus = "Off"
    }

    private fun openGattServer() {
        if (gattServer != null) return
        val server = manager?.openGattServer(context, serverCallback) ?: return
        val service = BluetoothGattService(
            PlaneChatProtocol.SERVICE_UUID, BluetoothGattService.SERVICE_TYPE_PRIMARY)
        val inbox = BluetoothGattCharacteristic(
            PlaneChatProtocol.INBOX_UUID,
            BluetoothGattCharacteristic.PROPERTY_WRITE or
                BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE,
            BluetoothGattCharacteristic.PERMISSION_WRITE)
        val outbox = BluetoothGattCharacteristic(
            PlaneChatProtocol.OUTBOX_UUID,
            BluetoothGattCharacteristic.PROPERTY_NOTIFY,
            BluetoothGattCharacteristic.PERMISSION_READ)
        outbox.addDescriptor(BluetoothGattDescriptor(
            PlaneChatProtocol.CCCD_UUID,
            BluetoothGattDescriptor.PERMISSION_READ or
                BluetoothGattDescriptor.PERMISSION_WRITE))
        service.addCharacteristic(inbox)
        service.addCharacteristic(outbox)
        server.addService(service)
        gattServer = server
        outboxChar = outbox
    }

    private val serverCallback = object : BluetoothGattServerCallback() {
        override fun onConnectionStateChange(device: BluetoothDevice,
                                             status: Int, newState: Int) {
            val linkId = "host:${device.address}"
            if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                subscribedGuests.remove(linkId)
                guestMtu.remove(linkId)
                router.linkDown(linkId)
            }
        }
        override fun onMtuChanged(device: BluetoothDevice, mtu: Int) {
            val linkId = "host:${device.address}"
            guestMtu[linkId] = mtu
            if (subscribedGuests.containsKey(linkId))
                router.linkMtuChanged(linkId, maxOf(
                    PlaneChatProtocol.MIN_FRAME_BYTES, mtu - 3))
        }
        override fun onCharacteristicWriteRequest(
            device: BluetoothDevice, requestId: Int,
            characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean, responseNeeded: Boolean,
            offset: Int, value: ByteArray?
        ) {
            if (characteristic.uuid != PlaneChatProtocol.INBOX_UUID ||
                preparedWrite || offset != 0) {
                if (responseNeeded) gattServer?.sendResponse(device, requestId,
                    BluetoothGatt.GATT_REQUEST_NOT_SUPPORTED, 0, null)
                return
            }
            if (responseNeeded) gattServer?.sendResponse(
                device, requestId, BluetoothGatt.GATT_SUCCESS, 0, null)
            val linkId = "host:${device.address}"
            if (!subscribedGuests.containsKey(linkId)) {
                subscribedGuests[linkId] = device
                router.linkUp(linkId, maxOf(PlaneChatProtocol.MIN_FRAME_BYTES,
                    (guestMtu[linkId] ?: 23) - 3))
            }
            value?.let { router.onPacket(linkId, it) }
        }
        override fun onDescriptorWriteRequest(
            device: BluetoothDevice, requestId: Int,
            descriptor: BluetoothGattDescriptor,
            preparedWrite: Boolean, responseNeeded: Boolean,
            offset: Int, value: ByteArray?
        ) {
            if (responseNeeded) gattServer?.sendResponse(
                device, requestId, BluetoothGatt.GATT_SUCCESS, 0, null)
            if (descriptor.uuid == PlaneChatProtocol.CCCD_UUID) {
                val linkId = "host:${device.address}"
                val enabling = value != null && value.isNotEmpty() && value[0].toInt() != 0
                if (enabling && !subscribedGuests.containsKey(linkId)) {
                    subscribedGuests[linkId] = device
                    router.linkUp(linkId, maxOf(PlaneChatProtocol.MIN_FRAME_BYTES,
                        (guestMtu[linkId] ?: 23) - 3))
                } else if (!enabling) {
                    subscribedGuests.remove(linkId)
                    router.linkDown(linkId)
                }
            }
        }
    }

    // ---------- guest ----------
    fun startLooking() {
        val bt = adapter
        if (bt == null || !bt.isEnabled) {
            guestStatus = "Bluetooth is off"; log(guestStatus); return
        }
        scanner = bt.bluetoothLeScanner
        if (scanner == null) {
            guestStatus = "Scanning unavailable"; log(guestStatus); return
        }
        val filter = ScanFilter.Builder()
            .setServiceUuid(ParcelUuid(PlaneChatProtocol.SERVICE_UUID))
            .build()
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .build()
        scanner?.startScan(listOf(filter), settings, scanCallback)
        guestStatus = "Looking for nearby passengers"
    }

    fun stopLooking() {
        try { scanner?.stopScan(scanCallback) } catch (e: Exception) { }
        guestLinks.keys.toList().forEach { router.linkDown(it) }
        guestLinks.values.forEach { try { it.close() } catch (e: Exception) { } }
        guestLinks.clear(); guestInboxs.clear(); connecting.clear()
        guestStatus = "Off"
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val device = result.device ?: return
            val linkId = "guest:${device.address}"
            // Report signal on every advertisement (also once linked,
            // so closeness stays live); router maps link -> peer.
            lastRssi[linkId] = result.rssi
            router.noteLinkSignal(linkId, result.rssi)
            synchronized(connecting) {
                if (linkId in guestLinks || !connecting.add(linkId)) return
            }
            log("found nearby host, connecting…")
            device.connectGatt(context, false, guestCallback(linkId),
                               BluetoothDevice.TRANSPORT_LE)
        }
        override fun onScanFailed(errorCode: Int) {
            guestStatus = "Scan failed ($errorCode)"; log(guestStatus)
        }
    }

    private fun guestCallback(linkId: String) = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(gatt: BluetoothGatt,
                                             status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                guestLinks[linkId] = gatt
                gatt.requestMtu(247)
                gatt.discoverServices()
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                guestLinks.remove(linkId); guestInboxs.remove(linkId)
                synchronized(connecting) { connecting.remove(linkId) }
                router.linkDown(linkId)
                try { gatt.close() } catch (e: Exception) { }
            }
        }
        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS)
                router.linkMtuChanged(linkId, maxOf(
                    PlaneChatProtocol.MIN_FRAME_BYTES, mtu - 3))
        }
        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            if (status != BluetoothGatt.GATT_SUCCESS) return
            val service = gatt.getService(PlaneChatProtocol.SERVICE_UUID) ?: return
            val inbox = service.getCharacteristic(PlaneChatProtocol.INBOX_UUID)
            val outbox = service.getCharacteristic(PlaneChatProtocol.OUTBOX_UUID)
            if (inbox == null || outbox == null) return
            guestInboxs[linkId] = inbox
            gatt.setCharacteristicNotification(outbox, true)
            outbox.getDescriptor(PlaneChatProtocol.CCCD_UUID)?.let { cccd ->
                if (Build.VERSION.SDK_INT >= 33) {
                    gatt.writeDescriptor(cccd,
                        BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)
                } else {
                    @Suppress("DEPRECATION")
                    cccd.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    @Suppress("DEPRECATION")
                    gatt.writeDescriptor(cccd)
                }
            }
            router.linkUp(linkId, 182) // refined by onMtuChanged
            lastRssi[linkId]?.let { router.noteLinkSignal(linkId, it) }
        }
        @Deprecated("pre-33 callback")
        override fun onCharacteristicChanged(gatt: BluetoothGatt,
                                             characteristic: BluetoothGattCharacteristic) {
            if (characteristic.uuid == PlaneChatProtocol.OUTBOX_UUID) {
                @Suppress("DEPRECATION")
                characteristic.value?.let { router.onPacket(linkId, it) }
            }
        }
        override fun onCharacteristicChanged(gatt: BluetoothGatt,
                                             characteristic: BluetoothGattCharacteristic,
                                             value: ByteArray) {
            if (characteristic.uuid == PlaneChatProtocol.OUTBOX_UUID)
                router.onPacket(linkId, value)
        }
    }

    // ---------- packet sink ----------
    fun sendPacket(linkId: String, packet: ByteArray) {
        if (linkId.startsWith("host:")) {
            val device = subscribedGuests[linkId] ?: return
            val server = gattServer ?: return
            val ch = outboxChar ?: return
            if (Build.VERSION.SDK_INT >= 33) {
                server.notifyCharacteristicChanged(device, ch, false, packet)
            } else {
                synchronized(this) {
                    @Suppress("DEPRECATION") ch.value = packet
                    @Suppress("DEPRECATION")
                    server.notifyCharacteristicChanged(device, ch, false)
                }
            }
        } else {
            val gatt = guestLinks[linkId] ?: return
            val inbox = guestInboxs[linkId] ?: return
            if (Build.VERSION.SDK_INT >= 33) {
                gatt.writeCharacteristic(inbox, packet,
                    BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE)
            } else {
                synchronized(this) {
                    @Suppress("DEPRECATION") inbox.value = packet
                    inbox.writeType =
                        BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
                    @Suppress("DEPRECATION") gatt.writeCharacteristic(inbox)
                }
            }
        }
    }

    fun shutdown() { stopLooking(); stopHosting() }
}
