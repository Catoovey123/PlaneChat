// PlaneChat ESP32 relay — optional peripheral for web/Bluefy users.
//
// Advertises as "PlaneChat Relay" and routes PlaneChat frames
// between connected centrals (hello/welcome + directory,
// store-and-forward, ACK/NACK). All protocol logic is in
// planechat_relay_core.h (pure C++, host-tested in tests/); this
// sketch is only NimBLE glue with per-central targeted notify.
//
// Target: ESP32-S3 DevKitC-1 N8R2/N16R8 (44-pin, dual USB-C). Arduino board:
// ESP32S3 Dev Module; flash via UART USB-C port. S3 is BLE-only.
// Requires: ESP32 Arduino core + NimBLE-Arduino 2.x library
// (Arduino IDE Library Manager). The bundled Bluedroid BLE library
// cannot tell which central wrote a frame or notify one central,
// so it cannot run a real relay — that is why NimBLE is required.
// Not validated on physical hardware yet. See README.md.
#include <NimBLEDevice.h>

#include "planechat_relay_core.h"

namespace {

using planechat_relay::Relay;

NimBLECharacteristic* gOutbox = nullptr;
Relay* gRelay = nullptr;
SemaphoreHandle_t gLock = nullptr;

struct LockGuard {
  LockGuard() { xSemaphoreTake(gLock, portMAX_DELAY); }
  ~LockGuard() { xSemaphoreGive(gLock); }
};

std::string peerIdFromAddress() {
  // esp32-relay-<last 6 hex of MAC>: stable per board.
  std::string mac = NimBLEDevice::getAddress().toString();
  std::string hex;
  for (char c : mac)
    if (c != ':') hex.push_back(c);
  if (hex.size() > 6) hex = hex.substr(hex.size() - 6);
  return "esp32-relay-" + hex;
}

void startAdvertising() {
  NimBLEAdvertising* adv = NimBLEDevice::getAdvertising();
  adv->setName(planechat_relay::RELAY_DEVICE_NAME);
  adv->addServiceUUID(planechat_relay::SERVICE_UUID);
  adv->enableScanResponse(true);
  adv->start();
}

class ServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer* server, NimBLEConnInfo& connInfo) override {
    LockGuard lock;
    uint16_t connId = connInfo.getConnHandle();
    int attPayload = (int)connInfo.getMTU() - 3;
    if (!gRelay->connect(connId, attPayload)) {
      Serial.printf("relay full; disconnecting central %u\n", connId);
      server->disconnect(connId);
      return;
    }
    Serial.printf("central %u connected (MTU %u)\n", connId,
                  connInfo.getMTU());
    startAdvertising();  // keep accepting more centrals
  }
  void onDisconnect(NimBLEServer* /*server*/, NimBLEConnInfo& connInfo,
                    int /*reason*/) override {
    LockGuard lock;
    gRelay->disconnect(connInfo.getConnHandle(), millis());
    Serial.printf("central %u disconnected; %u people, %u stored\n",
                  connInfo.getConnHandle(),
                  (unsigned)gRelay->identifiedCount(),
                  (unsigned)gRelay->storedCount());
    startAdvertising();
  }
  void onMTUChange(uint16_t mtu, NimBLEConnInfo& connInfo) override {
    LockGuard lock;
    gRelay->setAttPayload(connInfo.getConnHandle(), (int)mtu - 3);
  }
};

class InboxCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* characteristic,
               NimBLEConnInfo& connInfo) override {
    LockGuard lock;
    NimBLEAttValue value = characteristic->getValue();
    gRelay->receive(connInfo.getConnHandle(), value.data(),
                    value.length(), millis());
  }
};

}  // namespace

void setup() {
  Serial.begin(115200);
  gLock = xSemaphoreCreateMutex();

  NimBLEDevice::init(planechat_relay::RELAY_DEVICE_NAME);
  // Frames negotiate up to 512 bytes; ATT payload = MTU - 3.
  NimBLEDevice::setMTU(515);

  Relay::Config config;
  config.peerId = peerIdFromAddress();
  gRelay = new Relay(
      config,
      [](uint16_t connId, const uint8_t* data, size_t len) {
        if (gOutbox) gOutbox->notify(data, len, connId);
      },
      [](const std::string& line) { Serial.println(line.c_str()); });

  NimBLEServer* server = NimBLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());
  NimBLEService* service =
      server->createService(planechat_relay::SERVICE_UUID);
  NimBLECharacteristic* inbox = service->createCharacteristic(
      planechat_relay::INBOX_UUID,
      NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_NR);
  inbox->setCallbacks(new InboxCallbacks());
  gOutbox = service->createCharacteristic(planechat_relay::OUTBOX_UUID,
                                          NIMBLE_PROPERTY::NOTIFY);
  service->start();
  startAdvertising();
  Serial.printf("PlaneChat Relay up: %s, advertising as \"%s\"\n",
                config.peerId.c_str(),
                planechat_relay::RELAY_DEVICE_NAME);
}

void loop() {
  {
    LockGuard lock;
    gRelay->tick(millis());  // ACK retries + store TTL
  }
  delay(50);
}
