// PlaneChat protocol v1 — pure C++ codec (no Arduino/NimBLE deps),
// host-testable. Spec: docs/PROTOCOL.md. Mirrors shared/protocol.js
// and shared/protocol.py; shared/test_vectors.json pins all three.
#pragma once

#include <cstdint>
#include <cstring>
#include <deque>
#include <map>
#include <string>
#include <vector>

namespace planechat {

constexpr const char* SERVICE_UUID = "706c616e-6563-4841-5400-000000000001";
constexpr const char* INBOX_UUID   = "706c616e-6563-4841-5400-000000000002";
constexpr const char* OUTBOX_UUID  = "706c616e-6563-4841-5400-000000000003";

constexpr uint8_t MAGIC = 0x50;
constexpr uint8_t VERSION = 1;
constexpr size_t HEADER_BYTES = 12;
constexpr size_t CRC_BYTES = 4;
constexpr size_t MIN_FRAME_BYTES = 20;
constexpr size_t MAX_FRAME_BYTES = 1024;
constexpr size_t MAX_NEGOTIATED_FRAME = 512;
constexpr size_t MAX_ENVELOPE_BYTES = 20 * 1024;  // bounded-memory bound
constexpr uint16_t MAX_CHUNKS = 8192;
constexpr int MAX_HOPS = 4;

enum Type : uint8_t {
  HELLO = 1, WELCOME = 2, CHAT = 3, ACK = 4, NACK = 5,
  PING = 6, PONG = 7, BYE = 8, AUTH = 9, AUTH_RESULT = 10,
  TYPING = 11,
};

// Hardware relays (ESP32 / Raspberry Pi): advertised local name and
// hello app ids. Infrastructure, not a person (docs/PROTOCOL.md).
constexpr const char* RELAY_DEVICE_NAME = "PlaneChat Relay";
constexpr const char* ESP32_RELAY_APP = "planechat-esp32-relay";
constexpr const char* PI_RELAY_APP = "planechat-pi-relay";
inline bool isHardwareRelayApp(const std::string& app) {
  return app == ESP32_RELAY_APP || app == PI_RELAY_APP;
}
inline bool isHardwareRelayPeerId(const std::string& peerId) {
  return peerId.rfind("esp32-relay-", 0) == 0 ||
         peerId.rfind("pi-relay-", 0) == 0;
}
enum AckStatus : uint8_t {
  ACK_OK = 0, ACK_MALFORMED = 1, ACK_STORED_AT_RELAY = 2,
  ACK_PRIVATE_REJECTED = 3,
};

// Private mode constants + cooldown logic mirror JS/Python. Proof
// verification needs PBKDF2-HMAC-SHA256 + SHA-256 (platform crypto)
// and lives in the sketch, not this dependency-free header.
constexpr int PRIVATE_PBKDF2_ITERATIONS = 60000;
constexpr int PRIVATE_MAX_ATTEMPTS = 5;
constexpr uint32_t PRIVATE_COOLDOWN_MS = 60000;

struct PrivateGateState {
  int failures = 0;
  uint32_t cooldownUntilMs = 0;
  bool coolingDown(uint32_t nowMs) const {
    return (int32_t)(cooldownUntilMs - nowMs) > 0;
  }
  bool recordAttempt(bool proofOk, uint32_t nowMs) {
    if (coolingDown(nowMs)) return false;
    if (proofOk) { failures = 0; return true; }
    if (++failures >= PRIVATE_MAX_ATTEMPTS) {
      cooldownUntilMs = nowMs + PRIVATE_COOLDOWN_MS;
      failures = 0;
    }
    return false;
  }
  void rotate() { failures = 0; cooldownUntilMs = 0; }
};

// New keys: exactly 10 chars [A-Za-z0-9], case-insensitive,
// normalised to uppercase. Legacy exactly-5-digit keys are accepted
// only for an existing peer/relay key (enter/verify/parse/derive/
// load), never as a newly set/rotated own key. No symbols/spaces.
inline bool isValidPrivateKey(const std::string& key) {
  if (key.size() != 10) return false;
  for (char c : key) {
    if (!((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
          (c >= '0' && c <= '9'))) return false;
  }
  return true;
}
inline bool isLegacyPrivateKey(const std::string& key) {
  if (key.size() != 5) return false;
  for (char c : key) if (c < '0' || c > '9') return false;
  return true;
}
inline bool isAcceptedPrivateKey(const std::string& key) {
  return isValidPrivateKey(key) || isLegacyPrivateKey(key);
}
// Uppercase canonical form, or "" if not an accepted key.
inline std::string normalizePrivateKey(const std::string& key) {
  if (!isAcceptedPrivateKey(key)) return "";
  std::string out = key;
  for (char& c : out) if (c >= 'a' && c <= 'z') c = (char)(c - 'a' + 'A');
  return out;
}

// CRC-32 IEEE reflected. Check: "123456789" -> 0xCBF43926.
inline uint32_t crc32(const uint8_t* data, size_t len) {
  uint32_t crc = 0xFFFFFFFFu;
  for (size_t i = 0; i < len; i++) {
    crc ^= data[i];
    for (int bit = 0; bit < 8; bit++) {
      crc = (crc & 1) ? (0xEDB88320u ^ (crc >> 1)) : (crc >> 1);
    }
  }
  return crc ^ 0xFFFFFFFFu;
}

inline size_t clampFrameBytes(long n) {
  if (n < (long)MIN_FRAME_BYTES) return MIN_FRAME_BYTES;
  if (n > (long)MAX_NEGOTIATED_FRAME) return MAX_NEGOTIATED_FRAME;
  return (size_t)n;
}
inline size_t chunkPayloadBytes(size_t frameBytes) {
  return clampFrameBytes((long)frameBytes) - HEADER_BYTES - CRC_BYTES;
}

struct Frame {
  uint8_t type = 0;
  uint32_t messageId = 0;
  uint16_t seq = 0;
  uint16_t total = 1;
  bool relayed = false;
  std::vector<uint8_t> payload;
};

// Empty vector on invalid input.
inline std::vector<uint8_t> encodeFrame(uint8_t type, uint32_t messageId,
                                        const uint8_t* payload, size_t len,
                                        uint16_t seq = 0, uint16_t total = 1,
                                        bool relayed = false) {
  if (type < HELLO || type > TYPING || messageId == 0) return {};
  if (total < 1 || total > MAX_CHUNKS || seq >= total) return {};
  if (HEADER_BYTES + len + CRC_BYTES > MAX_FRAME_BYTES) return {};
  std::vector<uint8_t> f(HEADER_BYTES + len + CRC_BYTES);
  f[0] = MAGIC;
  f[1] = (uint8_t)((VERSION << 4) | type);
  f[2] = relayed ? 1 : 0;
  f[3] = 0;
  f[4] = (uint8_t)(messageId >> 24);
  f[5] = (uint8_t)(messageId >> 16);
  f[6] = (uint8_t)(messageId >> 8);
  f[7] = (uint8_t)messageId;
  f[8] = (uint8_t)(seq >> 8);
  f[9] = (uint8_t)seq;
  f[10] = (uint8_t)(total >> 8);
  f[11] = (uint8_t)total;
  if (len) std::memcpy(f.data() + HEADER_BYTES, payload, len);
  uint32_t crc = crc32(f.data(), HEADER_BYTES + len);
  size_t at = HEADER_BYTES + len;
  f[at] = (uint8_t)(crc >> 24);
  f[at + 1] = (uint8_t)(crc >> 16);
  f[at + 2] = (uint8_t)(crc >> 8);
  f[at + 3] = (uint8_t)crc;
  return f;
}

struct DecodeResult {
  bool ok = false;
  std::string error;
  Frame frame;
};

inline DecodeResult decodeFrame(const uint8_t* data, size_t len) {
  auto fail = [](const char* e) {
    DecodeResult r; r.error = e; return r;
  };
  if (len < HEADER_BYTES + CRC_BYTES) return fail("frame too short");
  if (len > MAX_FRAME_BYTES) return fail("frame too large");
  if (data[0] != MAGIC) return fail("bad magic");
  uint8_t version = data[1] >> 4;
  uint8_t type = data[1] & 0x0F;
  if (version != VERSION) return fail("bad version");
  if (type < HELLO || type > TYPING) return fail("unknown frame type");
  uint32_t messageId = ((uint32_t)data[4] << 24) | ((uint32_t)data[5] << 16) |
                       ((uint32_t)data[6] << 8) | data[7];
  uint16_t seq = (uint16_t)((data[8] << 8) | data[9]);
  uint16_t total = (uint16_t)((data[10] << 8) | data[11]);
  if (messageId == 0) return fail("messageId must be non-zero");
  if (total < 1 || total > MAX_CHUNKS || seq >= total) {
    return fail("chunk seq/total out of range");
  }
  size_t payloadEnd = len - CRC_BYTES;
  uint32_t want = ((uint32_t)data[payloadEnd] << 24) |
                  ((uint32_t)data[payloadEnd + 1] << 16) |
                  ((uint32_t)data[payloadEnd + 2] << 8) |
                  data[payloadEnd + 3];
  if (crc32(data, payloadEnd) != want) return fail("bad CRC");
  DecodeResult r;
  r.ok = true;
  r.frame.type = type;
  r.frame.messageId = messageId;
  r.frame.seq = seq;
  r.frame.total = total;
  r.frame.relayed = (data[2] & 1) != 0;
  r.frame.payload.assign(data + HEADER_BYTES, data + payloadEnd);
  return r;
}

inline std::vector<std::vector<uint8_t>> chunkMessage(
    uint8_t type, uint32_t messageId, const uint8_t* payload, size_t len,
    size_t frameBytes, bool relayed = false) {
  size_t per = chunkPayloadBytes(frameBytes);
  size_t total = len == 0 ? 1 : (len + per - 1) / per;
  std::vector<std::vector<uint8_t>> out;
  if (total > MAX_CHUNKS) return out;
  for (size_t seq = 0; seq < total; seq++) {
    size_t at = seq * per;
    size_t n = len > at ? (len - at < per ? len - at : per) : 0;
    out.push_back(encodeFrame(type, messageId, payload + at, n,
                              (uint16_t)seq, (uint16_t)total, relayed));
  }
  return out;
}

struct Reassembler {
  struct Result {
    enum Status { PENDING, COMPLETE, DUPLICATE, DROPPED } status = PENDING;
    uint32_t messageId = 0;
    uint8_t type = 0;
    std::vector<uint8_t> payload;
    std::vector<uint16_t> missing;
    bool sawLast = false;
    std::string reason;
  };
  struct Partial {
    uint8_t type = 0;
    uint16_t total = 1;
    std::map<uint16_t, std::vector<uint8_t>> chunks;
    size_t bytes = 0;
    bool sawLast = false;
  };
  std::map<uint32_t, Partial> partials;
  std::deque<uint32_t> completed;
  size_t maxPartials = 16;
  size_t rememberCompleted = 256;

  void reset() { partials.clear(); }

  Result push(const Frame& frame) {
    Result r;
    r.messageId = frame.messageId;
    for (uint32_t id : completed) {
      if (id == frame.messageId) { r.status = Result::DUPLICATE; return r; }
    }
    auto it = partials.find(frame.messageId);
    if (it == partials.end()) {
      if (partials.size() >= maxPartials) {
        r.status = Result::DROPPED;
        r.reason = "too many partial messages";
        return r;
      }
      Partial p;
      p.type = frame.type;
      p.total = frame.total;
      it = partials.emplace(frame.messageId, p).first;
    }
    Partial& p = it->second;
    if (p.total != frame.total || p.type != frame.type) {
      partials.erase(it);
      r.status = Result::DROPPED;
      r.reason = "inconsistent chunk header";
      return r;
    }
    if (frame.seq == frame.total - 1) p.sawLast = true;
    r.sawLast = p.sawLast;
    if (!p.chunks.count(frame.seq)) {
      p.bytes += frame.payload.size();
      if (p.bytes > MAX_ENVELOPE_BYTES) {
        partials.erase(it);
        r.status = Result::DROPPED;
        r.reason = "envelope too large";
        return r;
      }
      p.chunks[frame.seq] = frame.payload;
    }
    if (p.chunks.size() < frame.total) {
      for (uint16_t i = 0; i < frame.total; i++) {
        if (!p.chunks.count(i)) r.missing.push_back(i);
      }
      r.status = Result::PENDING;
      return r;
    }
    r.type = p.type;
    for (uint16_t i = 0; i < frame.total; i++) {
      r.payload.insert(r.payload.end(), p.chunks[i].begin(),
                       p.chunks[i].end());
    }
    partials.erase(it);
    completed.push_back(frame.messageId);
    while (completed.size() > rememberCompleted) completed.pop_front();
    r.status = Result::COMPLETE;
    return r;
  }
};

}  // namespace planechat
