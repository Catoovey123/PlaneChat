// NearbyBle.cs — PlaneChat Bluetooth LE discovery + links (Windows).
// Host role: GattServiceProvider advertises the PlaneChat service;
// guests write Inbox, we notify Outbox. Guest role:
// BluetoothLEAdvertisementWatcher filtered on the service UUID finds
// nearby hosts, connects, writes Inbox, subscribes Outbox.
// Needs Windows 10 19041+ and a BLE adapter; hosting also needs adapter/
// driver GATT-server support — failures surface in Status/Log, not faked.
// Verify on hardware (uncompiled on Linux): Outbox notify uses the
// broadcast NotifyValueAsync overload; MeshRouter drops packets addressed
// to others, but nearby guests can see bytes (plaintext regardless).
// Prefer targeted GattClientNotificationParameters once verified.
using System;
using System.Collections.Generic;
using System.Threading.Tasks;
using Windows.Devices.Bluetooth;
using Windows.Devices.Bluetooth.Advertisement;
using Windows.Devices.Bluetooth.GenericAttributeProfile;
using Windows.Storage.Streams;
using PlaneChat.Protocol;

namespace PlaneChat.Ble
{
    public sealed class NearbyBle : IDisposable
    {
        private readonly MeshRouter _router;
        private GattServiceProvider _provider;
        private GattLocalCharacteristic _inbox, _outbox;
        private BluetoothLEAdvertisementWatcher _watcher;
        private readonly Dictionary<string, GattCharacteristic> _guestInboxs =
            new Dictionary<string, GattCharacteristic>();
        private readonly Dictionary<string, BluetoothLEDevice> _guestDevices =
            new Dictionary<string, BluetoothLEDevice>();
        private readonly HashSet<ulong> _connecting = new HashSet<ulong>();
        private readonly Dictionary<string, int> _lastRssi =
            new Dictionary<string, int>();
        private readonly HashSet<string> _hostLinks = new HashSet<string>();

        public event Action<string> Log;
        public string HostStatus { get; private set; } = "Off";
        public string GuestStatus { get; private set; } = "Off";

        public NearbyBle(MeshRouter router)
        {
            _router = router;
            _router.SendPacketAsync = SendPacketAsync;
        }

        // ---- host: advertise, accept guests ----
        public async Task StartHostingAsync()
        {
            try
            {
                var result = await GattServiceProvider.CreateAsync(
                    PlaneChatProtocol.ServiceUuid);
                if (result.Error != BluetoothError.Success)
                {
                    HostStatus = "Unavailable: " + result.Error;
                    Log?.Invoke("hosting unavailable: " + result.Error);
                    return;
                }
                _provider = result.ServiceProvider;
                var up = await _provider.Service.CreateCharacteristicAsync(
                    PlaneChatProtocol.InboxUuid,
                    new GattLocalCharacteristicParameters
                    {
                        CharacteristicProperties =
                            GattCharacteristicProperties.Write |
                            GattCharacteristicProperties.WriteWithoutResponse,
                        WriteProtectionLevel = GattProtectionLevel.Plain,
                        UserDescription = "PlaneChat inbox"
                    });
                if (up.Error != BluetoothError.Success)
                { HostStatus = "Inbox failed: " + up.Error; return; }
                _inbox = up.Characteristic;
                _inbox.WriteRequested += OnInboxWrite;

                var down = await _provider.Service.CreateCharacteristicAsync(
                    PlaneChatProtocol.OutboxUuid,
                    new GattLocalCharacteristicParameters
                    {
                        CharacteristicProperties = GattCharacteristicProperties.Notify,
                        ReadProtectionLevel = GattProtectionLevel.Plain,
                        UserDescription = "PlaneChat outbox"
                    });
                if (down.Error != BluetoothError.Success)
                { HostStatus = "Outbox failed: " + down.Error; return; }
                _outbox = down.Characteristic;
                _outbox.SubscribedClientsChanged += OnGuestsChanged;

                _provider.AdvertisementStatusChanged += (s, e) =>
                    Log?.Invoke("advertising: " + e.Status + " " + e.Error);
                _provider.StartAdvertising(
                    new GattServiceProviderAdvertisingParameters
                    { IsConnectable = true, IsDiscoverable = true });
                HostStatus = "Visible to nearby passengers";
            }
            catch (Exception ex)
            {
                HostStatus = "Unavailable: " + ex.GetType().Name;
                Log?.Invoke("hosting failed: " + ex.Message);
            }
        }

        public void StopHosting()
        {
            try { _provider?.StopAdvertising(); } catch { }
            foreach (string link in new List<string>(_hostLinks)) _router.LinkDown(link);
            _hostLinks.Clear();
            HostStatus = "Off";
        }

        private void OnGuestsChanged(GattLocalCharacteristic sender, object args)
        {
            var current = new HashSet<string>();
            foreach (var client in sender.SubscribedClients)
            {
                string linkId = "host:" + client.Session.DeviceId.Id;
                current.Add(linkId);
                if (_hostLinks.Add(linkId))
                {
                    _router.LinkUp(linkId, MtuOf(client.Session));
                    client.Session.MaxPduSizeChanged += (s, e) =>
                        _router.LinkMtuChanged(linkId, MtuOf(s));
                }
            }
            foreach (string link in new List<string>(_hostLinks))
                if (!current.Contains(link))
                { _hostLinks.Remove(link); _router.LinkDown(link); }
        }

        private async void OnInboxWrite(GattLocalCharacteristic sender,
                                         GattWriteRequestedEventArgs args)
        {
            var deferral = args.GetDeferral();
            try
            {
                var request = await args.GetRequestAsync();
                byte[] packet = ReadBuffer(request.Value);
                string linkId = "host:" + args.Session.DeviceId.Id;
                if (_hostLinks.Add(linkId)) _router.LinkUp(linkId, MtuOf(args.Session));
                if (request.Option == GattWriteOption.WriteWithResponse)
                    request.Respond();
                _router.OnPacket(linkId, packet);
            }
            catch (Exception ex) { Log?.Invoke("inbox write failed: " + ex.GetType().Name); }
            finally { deferral.Complete(); }
        }

        private static int MtuOf(GattSession session) =>
            Math.Max(PlaneChatProtocol.MinFrameBytes, (int)session.MaxPduSize - 3);

        // ---- guest: discover nearby hosts, connect ----
        public void StartLooking()
        {
            try
            {
                _watcher = new BluetoothLEAdvertisementWatcher
                { ScanningMode = BluetoothLEScanningMode.Active };
                _watcher.AdvertisementFilter.Advertisement.ServiceUuids.Add(
                    PlaneChatProtocol.ServiceUuid);
                _watcher.Received += OnAdvertisement;
                _watcher.Stopped += (s, e) => Log?.Invoke("looking stopped: " + e.Error);
                _watcher.Start();
                GuestStatus = "Looking for nearby passengers";
            }
            catch (Exception ex)
            {
                GuestStatus = "Unavailable: " + ex.GetType().Name;
                Log?.Invoke("looking failed: " + ex.Message);
            }
        }

        public void StopLooking()
        {
            try { _watcher?.Stop(); } catch { }
            foreach (string link in new List<string>(_guestInboxs.Keys))
                _router.LinkDown(link);
            foreach (var d in _guestDevices.Values) d.Dispose();
            _guestInboxs.Clear(); _guestDevices.Clear();
            GuestStatus = "Off";
        }

        private async void OnAdvertisement(BluetoothLEAdvertisementWatcher sender,
                                           BluetoothLEAdvertisementReceivedEventArgs args)
        {
            ulong address = args.BluetoothAddress;
            string linkId = "guest:" + address.ToString("X12");
            // Report signal on every advertisement (also once linked,
            // so closeness stays live); router maps link -> peer.
            int rssi = args.RawSignalStrengthInDBm;
            lock (_lastRssi) _lastRssi[linkId] = rssi;
            _router.NoteLinkSignal(linkId, rssi);
            lock (_connecting) { if (!_connecting.Add(address)) return; }
            try
            {
                var device = await BluetoothLEDevice.FromBluetoothAddressAsync(address);
                if (device == null) return;
                var services = await device.GetGattServicesForUuidAsync(
                    PlaneChatProtocol.ServiceUuid, BluetoothCacheMode.Uncached);
                if (services.Status != GattCommunicationStatus.Success ||
                    services.Services.Count == 0) { device.Dispose(); return; }
                var service = services.Services[0];
                var inbox = await CharacteristicAsync(service, PlaneChatProtocol.InboxUuid);
                var outbox = await CharacteristicAsync(service, PlaneChatProtocol.OutboxUuid);
                if (inbox == null || outbox == null) { device.Dispose(); return; }
                outbox.ValueChanged += (s, e) =>
                    _router.OnPacket(linkId, ReadBuffer(e.CharacteristicValue));
                var cccd = await outbox
                    .WriteClientCharacteristicConfigurationDescriptorAsync(
                        GattClientCharacteristicConfigurationDescriptorValue.Notify);
                if (cccd != GattCommunicationStatus.Success)
                { Log?.Invoke("outbox subscribe failed: " + cccd); device.Dispose(); return; }
                device.ConnectionStatusChanged += (s, e) =>
                {
                    if (s.ConnectionStatus == BluetoothConnectionStatus.Disconnected)
                    {
                        _guestInboxs.Remove(linkId);
                        _guestDevices.Remove(linkId);
                        _router.LinkDown(linkId);
                    }
                };
                _guestInboxs[linkId] = inbox;
                _guestDevices[linkId] = device;
                // Conservative receive cap for guest links (MTU not exposed).
                _router.LinkUp(linkId, 182);
                lock (_lastRssi)
                    if (_lastRssi.TryGetValue(linkId, out int seen))
                        _router.NoteLinkSignal(linkId, seen);
                Log?.Invoke("connected to nearby host");
            }
            catch (Exception ex) { Log?.Invoke("connect failed: " + ex.GetType().Name); }
            finally { lock (_connecting) _connecting.Remove(address); }
        }

        private static async Task<GattCharacteristic> CharacteristicAsync(
            GattDeviceService service, Guid uuid)
        {
            var result = await service.GetCharacteristicsForUuidAsync(
                uuid, BluetoothCacheMode.Uncached);
            return result.Status == GattCommunicationStatus.Success &&
                   result.Characteristics.Count > 0
                ? result.Characteristics[0] : null;
        }

        public async Task SendPacketAsync(string linkId, byte[] packet)
        {
            if (linkId.StartsWith("host:"))
            {
                if (_outbox == null) return;
                await _outbox.NotifyValueAsync(WriteBuffer(packet));
            }
            else if (_guestInboxs.TryGetValue(linkId, out GattCharacteristic inbox))
            {
                var status = await inbox.WriteValueAsync(WriteBuffer(packet),
                    GattWriteOption.WriteWithoutResponse);
                if (status != GattCommunicationStatus.Success)
                    Log?.Invoke("inbox write status: " + status);
            }
        }

        private static byte[] ReadBuffer(IBuffer buffer)
        {
            using (var reader = DataReader.FromBuffer(buffer))
            {
                var bytes = new byte[reader.UnconsumedBufferLength];
                reader.ReadBytes(bytes);
                return bytes;
            }
        }
        private static IBuffer WriteBuffer(byte[] bytes)
        {
            using (var writer = new DataWriter())
            {
                writer.WriteBytes(bytes);
                return writer.DetachBuffer();
            }
        }

        public void Dispose() { StopLooking(); StopHosting(); }
    }
}
