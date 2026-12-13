// PlaneChat ESP32 companion (NimBLE peripheral + relay).
//
// Phones (Bluefy/Chrome centrals) connect, chat with the serial
// console, and relay phone <-> ESP32 <-> phone with store-and-
// forward (RAM only, 32/peer, 1h TTL, max 4 centrals).
// Protocol: docs/PROTOCOL.md. Codec: planechat_protocol.h
// (host-tested). Honest limits: not yet flashed to hardware by the
// authors; identity self-asserted; text plaintext on radio/in RAM;
// private mode (below) is a 5-digit convenience gate, not crypto.
//
// Private mode: set PRIVATE_KEY to a 5-digit string to require it.
// Proof verification uses mbedTLS PBKDF2-HMAC-SHA256 + SHA-256.

#include <Arduino.h>
#include <NimBLEDevice.h>
#include <deque>
#include <map>
#include <string>
#include <vector>

#include "mbedtls/md.h"
#include "mbedtls/pkcs5.h"
#include "planechat_protocol.h"

using namespace planechat;

static const char* DEVICE_NAME = "PlaneChat ESP32";
static const char* PEER_ID = "companion-esp32-1";
static const char* PRIVATE_KEY = "";  // e.g. "12345" to enable
static const int LED_PIN = 2;         // -1 to disable

static NimBLECharacteristic* outboxChar = nullptr;

// ---- tiny JSON field extraction (envelopes we accept are flat-ish)
static std::string jsonString(const std::string& json,
                              const std::string& key) {
  std::string needle = "\"" + key + "\":\"";
  size_t at = json.find(needle);
  if (at == std::string::npos) return "";
  at += needle.size();
  std::string out;
  for (size_t i = at; i < json.size(); i++) {
    if (json[i] == '\\' && i + 1 < json.size()) { out += json[i + 1]; i++; }
    else if (json[i] == '"') break;
    else out += json[i];
  }
  return out;
}
static long jsonLong(const std::string& json, const std::string& key,
                     long fallback) {
  std::string needle = "\"" + key + "\":";
  size_t at = json.find(needle);
  if (at == std::string::npos) return fallback;
  return strtol(json.c_str() + at + needle.size(), nullptr, 10);
}
static std::string jsonEscape(const std::string& s) {
  std::string out;
  for (char c : s) {
    if (c == '"' || c == '\\') { out += '\\'; out += c; }
    else if ((uint8_t)c < 0x20) out += ' ';
    else out += c;
  }
  return out;
}
static std::string toHex(const uint8_t* data, size_t len) {
  static const char* digits = "0123456789abcdef";
  std::string out;
  for (size_t i = 0; i < len; i++) {
    out += digits[data[i] >> 4];
    out += digits[data[i] & 0x0F];
  }
  return out;
}
static std::vector<uint8_t> fromHex(const std::string& hex) {
  std::vector<uint8_t> out;
  for (size_t i = 0; i + 1 < hex.size(); i += 2) {
    out.push_back((uint8_t)strtol(hex.substr(i, 2).c_str(), nullptr, 16));
  }
  return out;
}

// ---- private mode state
static std::string privSalt, privChallenge, privVerifier;
static std::string deriveVerifier(const std::string& key,
                                  const std::string& saltHex) {
  auto salt = fromHex(saltHex);
  uint8_t out[32];
  const mbedtls_md_info_t* info =
      mbedtls_md_info_from_type(MBEDTLS_MD_SHA256);
  mbedtls_pkcs5_pbkdf2_hmac_ext(
      MBEDTLS_MD_SHA256, (const uint8_t*)key.data(), key.size(),
      salt.data(), salt.size(), PRIVATE_PBKDF2_ITERATIONS, 32, out);
  (void)info;
  return toHex(out, 32);
}
static std::string proofFor(const std::string& context) {
  std::string data = "planechat-private-v1:" + privVerifier + ":" +
                     privChallenge + ":" + context;
  uint8_t out[32];
  mbedtls_md(mbedtls_md_info_from_type(MBEDTLS_MD_SHA256),
             (const uint8_t*)data.data(), data.size(), out);
  return toHex(out, 32);
}
static bool privateEnabled() { return isValidPrivateKey(PRIVATE_KEY); }
static std::string randomHex16() {
  uint8_t bytes[16];
  for (auto& b : bytes) b = (uint8_t)esp_random();
  return toHex(bytes, 16);
}

// ---- centrals
struct Central {
  uint16_t connHandle = 0;
  std::string peerId;
  std::string name;
  size_t attPayload = MIN_FRAME_BYTES;
  size_t centralMaxFrame = MIN_FRAME_BYTES;
  Reassembler reassembler;
  uint32_t nextMessageId = 1;
  bool authed = false;
  PrivateGateState gate;
  std::string privateSalt, privateChallenge;
  struct OutItem {
    uint8_t type;
    std::string envelope;
    bool expectAck;
    std::string storeKey;
  };
  std::deque<OutItem> outbox;
  bool inFlight = false;
  uint32_t inFlightId = 0;
  std::vector<std::vector<uint8_t>> inFlightFrames;
  OutItem inFlightItem{0, "", false, ""};
  uint32_t sentAtMs = 0;
  int retries = 0;
  size_t sendFrameBytes() const {
    return clampFrameBytes(
        (long)std::min(attPayload, centralMaxFrame));
  }
};
static std::map<uint16_t, Central> centrals;
static std::map<std::string, std::deque<std::pair<uint32_t, std::string>>>
    stored;
static std::deque<std::string> seenKeys;
static uint32_t localCounter = 0;

static void storeEnvelope(const std::string& key,
                          const std::string& envelope, bool front) {
  auto& q = stored[key];
  if (front) q.push_front({millis(), envelope});
  else q.push_back({millis(), envelope});
  while (q.size() > 32) {
    if (front) q.pop_back(); else q.pop_front();
  }
}
static bool seenBefore(const std::string& key) {
  for (auto& k : seenKeys) if (k == key) return true;
  seenKeys.push_back(key);
  while (seenKeys.size() > 512) seenKeys.pop_front();
  return false;
}

static void pump(Central& c);
static void queueEnvelope(Central& c, uint8_t type,
                          const std::string& envelope, bool expectAck,
                          const std::string& storeKey = "") {
  c.outbox.push_back({type, envelope, expectAck, storeKey});
  pump(c);
}
static void pump(Central& c) {
  if (c.inFlight || c.outbox.empty() || !outboxChar) return;
  auto item = c.outbox.front();
  c.outbox.pop_front();
  uint32_t messageId = c.nextMessageId;
  c.nextMessageId = (c.nextMessageId + 1) & 0xFFFFFFFFu;
  if (c.nextMessageId == 0) c.nextMessageId = 1;
  auto frames = chunkMessage(
      item.type, messageId, (const uint8_t*)item.envelope.data(),
      item.envelope.size(), c.sendFrameBytes());
  for (auto& f : frames) {
    outboxChar->notify(f.data(), f.size(), c.connHandle);
  }
  if (!item.expectAck) { pump(c); return; }
  c.inFlight = true;
  c.inFlightId = messageId;
  c.inFlightFrames = frames;
  c.inFlightItem = item;
  c.sentAtMs = millis();
  c.retries = 0;
}
static void finishInFlight(Central& c, bool ok) {
  if (!c.inFlight) return;
  if (!ok && !c.inFlightItem.storeKey.empty()) {
    storeEnvelope(c.inFlightItem.storeKey, c.inFlightItem.envelope, true);
  }
  c.inFlight = false;
  pump(c);
}

static std::string directoryJson(uint16_t excludeHandle) {
  std::string out;
  for (auto& [handle, c] : centrals) {
    if (handle == excludeHandle || c.peerId.empty()) continue;
    if (!out.empty()) out += ",";
    out += "{\"peerId\":\"" + c.peerId + "\",\"name\":\"" +
           jsonEscape(c.name) + "\"";
    if (!c.privateSalt.empty()) {
      out += ",\"private\":{\"required\":true,\"salt\":\"" +
             c.privateSalt + "\",\"challenge\":\"" +
             c.privateChallenge + "\"}";
    }
    out += "}";
  }
  return out;
}
static std::string helloEnvelope(Central& c, const char* kind) {
  std::string dir = directoryJson(c.connHandle);
  std::string env = "{\"kind\":\"";
  env += kind;
  env += "\",\"v\":1,\"peerId\":\"";
  env += PEER_ID;
  env += "\",\"name\":\"";
  env += DEVICE_NAME;
  env += "\",\"app\":\"planechat-companion-esp32\",\"maxFrame\":";
  env += std::to_string(clampFrameBytes((long)c.attPayload));
  env += ",\"caps\":[\"chat\",\"ack\",\"nack\",\"crc32\",\"relay\"";
  if (privateEnabled()) env += ",\"private\"";
  if (!dir.empty()) env += ",\"directory\"";
  env += "]";
  if (privateEnabled()) {
    env += ",\"private\":{\"required\":true,\"salt\":\"" + privSalt +
           "\",\"challenge\":\"" + privChallenge + "\"}";
  }
  if (!dir.empty()) env += ",\"directory\":[" + dir + "]";
  env += "}";
  return env;
}

static void flushStored(Central& c) {
  if (c.peerId.empty()) return;
  for (const std::string& key : {c.peerId, std::string("*")}) {
    auto it = stored.find(key);
    if (it == stored.end()) continue;
    std::deque<std::pair<uint32_t, std::string>> keep;
    for (auto& [at, env] : it->second) {
      if (key == "*" &&
          jsonString(env, "peerId") == c.peerId) {
        keep.push_back({at, env});
        continue;
      }
      queueEnvelope(c, CHAT, env, true, key);
    }
    if (keep.empty()) stored.erase(it);
    else it->second = keep;
  }
}

static Central* centralForPeer(const std::string& peerId) {
  for (auto& [handle, c] : centrals) {
    if (c.peerId == peerId) return &c;
  }
  return nullptr;
}

// Returns ACK status for the sender.
static uint8_t routeChat(const std::string& env, Central* sender) {
  std::string id = jsonString(env, "id");
  std::string text = jsonString(env, "text");
  std::string to = jsonString(env, "to");
  std::string fromId = jsonString(env, "peerId");
  long hops = jsonLong(env, "hops", 0);
  if (id.empty() || text.empty() || text.size() > 4000) {
    return ACK_MALFORMED;
  }
  if (hops > MAX_HOPS) return ACK_MALFORMED;
  if (fromId.empty() && sender) fromId = sender->peerId;
  if (sender && seenBefore(fromId + "\0" + id)) return ACK_OK;
  if (sender && privateEnabled() && !sender->authed) {
    std::string auth = jsonString(env, "auth");
    std::string context =
        std::string(PEER_ID) + ":" + fromId + ":" + id;
    bool ok = auth == proofFor(context);
    if (!sender->gate.recordAttempt(ok, millis())) {
      return ACK_PRIVATE_REJECTED;
    }
  }
  if (sender && !to.empty() && to != "*" && to != PEER_ID) {
    Central* dest = centralForPeer(to);
    if (dest && !dest->privateSalt.empty() &&
        jsonString(env, "auth").empty()) {
      return ACK_PRIVATE_REJECTED;
    }
  }
  // Forward original envelope (auth preserved for final peer).
  if (to.empty() || to == PEER_ID) {
    Serial.printf("\n%s: %s\n> ", fromId.c_str(), text.c_str());
    return ACK_OK;
  }
  if (to == "*") {
    bool any = false;
    for (auto& [handle, c] : centrals) {
      if (!c.peerId.empty() && &c != sender && c.peerId != fromId) {
        queueEnvelope(c, CHAT, env, true, "*");
        any = true;
      }
    }
    if (!any) {
      storeEnvelope("*", env, false);
      return ACK_STORED_AT_RELAY;
    }
    return ACK_OK;
  }
  Central* target = centralForPeer(to);
  if (target && target != sender) {
    queueEnvelope(*target, CHAT, env, true, to);
    return ACK_OK;
  }
  storeEnvelope(to, env, false);
  return ACK_STORED_AT_RELAY;
}

static void sendLocal(const std::string& text, const std::string& to) {
  localCounter++;
  std::string env =
      "{\"kind\":\"chat\",\"v\":1,\"id\":\"companion-" +
      std::to_string(millis()) + "-" + std::to_string(localCounter) +
      "\",\"text\":\"" + jsonEscape(text) +
      "\",\"ts\":" + std::to_string(millis()) +
      ",\"from\":{\"peerId\":\"" + PEER_ID + "\",\"name\":\"" +
      DEVICE_NAME + "\"},\"to\":\"" + to + "\"}";
  uint8_t status = routeChat(env, nullptr);
  Serial.printf("ack status %u\n> ", status);
}

class ServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer* server, NimBLEConnInfo& info) override {
    Central c;
    c.connHandle = info.getConnHandle();
    centrals[c.connHandle] = c;
    if (LED_PIN >= 0) digitalWrite(LED_PIN, HIGH);
    Serial.printf("central connected (%u)\n", c.connHandle);
    NimBLEDevice::startAdvertising();
  }
  void onDisconnect(NimBLEServer* server, NimBLEConnInfo& info,
                    int reason) override {
    auto it = centrals.find(info.getConnHandle());
    if (it != centrals.end()) {
      Central& c = it->second;
      if (c.inFlight && !c.inFlightItem.storeKey.empty()) {
        storeEnvelope(c.inFlightItem.storeKey, c.inFlightItem.envelope,
                      true);
      }
      for (auto& item : c.outbox) {
        if (!item.storeKey.empty()) {
          storeEnvelope(item.storeKey, item.envelope, true);
        }
      }
      centrals.erase(it);
    }
    if (LED_PIN >= 0 && centrals.empty()) digitalWrite(LED_PIN, LOW);
    Serial.println("central disconnected");
    NimBLEDevice::startAdvertising();
  }
  void onMTUChange(uint16_t mtu, NimBLEConnInfo& info) override {
    auto it = centrals.find(info.getConnHandle());
    if (it == centrals.end()) return;
    it->second.attPayload =
        mtu > 3 ? (size_t)(mtu - 3) : MIN_FRAME_BYTES;
    if (!it->second.peerId.empty()) {
      queueEnvelope(it->second, HELLO,
                    helloEnvelope(it->second, "hello"), false);
    }
  }
};

class InboxCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* chr, NimBLEConnInfo& info) override {
    auto it = centrals.find(info.getConnHandle());
    if (it == centrals.end()) return;
    Central& c = it->second;
    std::string value = chr->getValue();
    auto decoded = decodeFrame((const uint8_t*)value.data(), value.size());
    if (!decoded.ok) {
      Serial.printf("dropped bad frame: %s\n", decoded.error.c_str());
      return;
    }
    Frame& frame = decoded.frame;
    if (frame.type == ACK) {
      if (c.inFlight && c.inFlightId == frame.messageId) {
        uint8_t status = frame.payload.empty() ? ACK_OK : frame.payload[0];
        finishInFlight(c, status == ACK_OK ||
                              status == ACK_STORED_AT_RELAY);
      }
      return;
    }
    if (frame.type == NACK) {
      if (c.inFlight && c.inFlightId == frame.messageId) {
        for (size_t i = 0; i + 1 < frame.payload.size(); i += 2) {
          uint16_t seq = (frame.payload[i] << 8) | frame.payload[i + 1];
          if (seq < c.inFlightFrames.size() && outboxChar) {
            auto& f = c.inFlightFrames[seq];
            outboxChar->notify(f.data(), f.size(), c.connHandle);
          }
        }
      }
      return;
    }
    if (frame.type == PING) {
      auto pong = encodeFrame(PONG, frame.messageId, nullptr, 0);
      if (outboxChar) {
        outboxChar->notify(pong.data(), pong.size(), c.connHandle);
      }
      return;
    }
    if (frame.type == PONG || frame.type == BYE) return;

    auto result = c.reassembler.push(frame);
    if (result.status == Reassembler::Result::DUPLICATE) {
      if (frame.type == CHAT && outboxChar) {
        uint8_t status = ACK_OK;
        auto ack = encodeFrame(ACK, frame.messageId, &status, 1);
        outboxChar->notify(ack.data(), ack.size(), c.connHandle);
      } else if (frame.type == HELLO) {
        queueEnvelope(c, WELCOME, helloEnvelope(c, "welcome"), false);
      }
      return;
    }
    if (result.status == Reassembler::Result::PENDING) {
      if (result.sawLast && !result.missing.empty() && outboxChar) {
        size_t per = std::max<size_t>(
            1, (c.sendFrameBytes() - HEADER_BYTES - CRC_BYTES) / 2);
        for (size_t i = 0; i < result.missing.size(); i += per) {
          std::vector<uint8_t> payload;
          for (size_t j = i;
               j < std::min(i + per, result.missing.size()); j++) {
            payload.push_back((uint8_t)(result.missing[j] >> 8));
            payload.push_back((uint8_t)result.missing[j]);
          }
          auto nack = encodeFrame(NACK, frame.messageId, payload.data(),
                                  payload.size());
          outboxChar->notify(nack.data(), nack.size(), c.connHandle);
        }
      }
      return;
    }
    if (result.status != Reassembler::Result::COMPLETE) return;
    std::string env(result.payload.begin(), result.payload.end());

    if (frame.type == HELLO || frame.type == WELCOME) {
      c.peerId = jsonString(env, "peerId");
      c.name = jsonString(env, "name");
      c.centralMaxFrame =
          clampFrameBytes(jsonLong(env, "maxFrame", MIN_FRAME_BYTES));
      // Private block fields (salt/challenge appear only there).
      if (env.find("\"private\"") != std::string::npos) {
        c.privateSalt = jsonString(env, "salt");
        c.privateChallenge = jsonString(env, "challenge");
      }
      Serial.printf("hello from %s (%s)\n", c.name.c_str(),
                    c.peerId.c_str());
      if (frame.type == HELLO) {
        queueEnvelope(c, WELCOME, helloEnvelope(c, "welcome"), false);
      }
      if (!privateEnabled() || c.authed) flushStored(c);
      return;
    }
    if (frame.type == AUTH) {
      bool ok = true;
      std::string reason = "not-required";
      if (privateEnabled()) {
        std::string fromId = jsonString(env, "from");
        if (fromId.empty()) fromId = c.peerId;
        std::string proof = jsonString(env, "proof");
        bool proofOk =
            proof == proofFor(std::string(PEER_ID) + ":" + fromId);
        ok = c.gate.recordAttempt(proofOk, millis());
        c.authed = ok;
        reason = ok ? "" : (c.gate.coolingDown(millis())
                                ? "cooldown" : "wrong-key");
      }
      std::string reply =
          "{\"kind\":\"auth-result\",\"v\":1,\"ok\":" +
          std::string(ok ? "true" : "false") + ",\"reason\":" +
          (reason.empty() ? "null" : "\"" + reason + "\"") +
          ",\"retryAfterMs\":null}";
      queueEnvelope(c, AUTH_RESULT, reply, false);
      if (ok) flushStored(c);
      return;
    }
    if (frame.type == CHAT) {
      uint8_t status = routeChat(env, &c);
      if (outboxChar) {
        auto ack = encodeFrame(ACK, frame.messageId, &status, 1);
        outboxChar->notify(ack.data(), ack.size(), c.connHandle);
      }
    }
  }
};

void setup() {
  Serial.begin(115200);
  if (LED_PIN >= 0) pinMode(LED_PIN, OUTPUT);
  if (privateEnabled()) {
    privSalt = randomHex16();
    privChallenge = randomHex16();
    privVerifier = deriveVerifier(PRIVATE_KEY, privSalt);
    Serial.println("private mode on (5-digit key required)");
  }
  NimBLEDevice::init(DEVICE_NAME);
  NimBLEDevice::setMTU(517);
  NimBLEServer* server = NimBLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());
  NimBLEService* service = server->createService(SERVICE_UUID);
  NimBLECharacteristic* inbox = service->createCharacteristic(
      INBOX_UUID, NIMBLE_PROPERTY::WRITE |
                      NIMBLE_PROPERTY::WRITE_NR);
  inbox->setCallbacks(new InboxCallbacks());
  outboxChar = service->createCharacteristic(
      OUTBOX_UUID, NIMBLE_PROPERTY::NOTIFY);
  service->start();
  NimBLEAdvertising* advertising = NimBLEDevice::getAdvertising();
  advertising->addServiceUUID(SERVICE_UUID);
  advertising->setName(DEVICE_NAME);
  advertising->start();
  Serial.printf("advertising '%s' (%s)\n", DEVICE_NAME, SERVICE_UUID);
  Serial.println("Console: type to broadcast, /to <peerId> <text>, /stats");
}

void loop() {
  // Retries + stored TTL.
  uint32_t nowMs = millis();
  for (auto& [handle, c] : centrals) {
    if (c.inFlight && nowMs - c.sentAtMs >= 4000) {
      if (c.retries >= 3) {
        finishInFlight(c, false);
      } else {
        c.retries++;
        c.sentAtMs = nowMs;
        for (auto& f : c.inFlightFrames) {
          if (outboxChar) {
            outboxChar->notify(f.data(), f.size(), c.connHandle);
          }
        }
      }
    }
  }
  for (auto it = stored.begin(); it != stored.end();) {
    auto& q = it->second;
    while (!q.empty() && nowMs - q.front().first > 3600000u) {
      q.pop_front();
    }
    if (q.empty()) it = stored.erase(it);
    else ++it;
  }
  // Serial console.
  static std::string line;
  while (Serial.available()) {
    char ch = (char)Serial.read();
    if (ch == '\n' || ch == '\r') {
      if (!line.empty()) {
        if (line == "/stats") {
          Serial.printf("centrals %u, stored keys %u\n> ",
                        (unsigned)centrals.size(),
                        (unsigned)stored.size());
        } else if (line.rfind("/to ", 0) == 0) {
          size_t split = line.find(' ', 4);
          if (split != std::string::npos) {
            sendLocal(line.substr(split + 1),
                      line.substr(4, split - 4));
          }
        } else {
          sendLocal(line, "*");
        }
        line.clear();
      }
    } else {
      line += ch;
    }
  }
  delay(10);
}
