// PlaneChat ESP32 relay — optional peripheral for web/Bluefy centrals.
// Forwards opaque PlaneChat frames to all other connected centrals.
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#define SERVICE_UUID "706c616e-6563-4841-5400-000000000001"
#define INBOX_UUID   "706c616e-6563-4841-5400-000000000002"
#define OUTBOX_UUID  "706c616e-6563-4841-5400-000000000003"
BLECharacteristic* outbox;
class InboxCB : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* c) override {
    std::string v = c->getValue();
    if (v.size() < 16 || (uint8_t)v[0] != 0x50) return; // magic 'P'
    outbox->setValue((uint8_t*)v.data(), v.size());
    outbox->notify(); // broadcast; receivers drop frames not for them
  }
};
class ServerCB : public BLEServerCallbacks {
  void onConnect(BLEServer* s) override { BLEDevice::startAdvertising(); }
  void onDisconnect(BLEServer* s) override { BLEDevice::startAdvertising(); }
};
void setup() {
  BLEDevice::init("PlaneChat Relay");
  BLEServer* server = BLEDevice::createServer();
  server->setCallbacks(new ServerCB());
  BLEService* svc = server->createService(SERVICE_UUID);
  BLECharacteristic* inbox = svc->createCharacteristic(INBOX_UUID,
      BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR);
  inbox->setCallbacks(new InboxCB());
  outbox = svc->createCharacteristic(OUTBOX_UUID, BLECharacteristic::PROPERTY_NOTIFY);
  outbox->addDescriptor(new BLE2902());
  svc->start();
  BLEAdvertising* adv = BLEDevice::getAdvertising();
  adv->addServiceUUID(SERVICE_UUID); adv->setScanResponse(true);
  BLEDevice::startAdvertising();
}
void loop() { delay(1000); }
