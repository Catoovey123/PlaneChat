// PlaneChat ESP32 relay core — pure C++17, no Arduino/NimBLE deps.
//
// All protocol logic for the ESP32 hardware relay (docs/PROTOCOL.md
// "Hardware relays"), mirroring shared/protocol.py RelayCore with
// bounded-memory caps. The sketch (planechat_esp32_relay.ino) is
// only NimBLE glue: connect/disconnect/MTU/write in, notify out,
// tick() from loop(). Host-testable: tests/host_test.cpp.
//
// Bounded vs the reference relay: <=4 centrals, envelopes <=20 KiB
// (a 4000-char chat still fits), <=16 stored/peer and <=32 total,
// 1-hour store TTL. Open relay: no private key gate of its own
// (private people behind it still verify their own proofs; auth
// for them is forwarded, never answered here). Typing frames are
// dropped whole. Chat text is plaintext inside the relay.
#pragma once

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <functional>
#include <map>
#include <set>
#include <string>
#include <utility>
#include <vector>

namespace planechat_relay {

constexpr const char* SERVICE_UUID = "706c616e-6563-4841-5400-000000000001";
constexpr const char* INBOX_UUID = "706c616e-6563-4841-5400-000000000002";
constexpr const char* OUTBOX_UUID = "706c616e-6563-4841-5400-000000000003";
constexpr const char* RELAY_DEVICE_NAME = "PlaneChat Relay";
constexpr const char* RELAY_APP = "planechat-esp32-relay";

constexpr uint8_t MAGIC = 0x50;  // 'P'
constexpr uint8_t VERSION = 1;
constexpr size_t HEADER_BYTES = 12;
constexpr size_t CRC_BYTES = 4;
constexpr size_t MIN_FRAME_BYTES = 20;
constexpr size_t MAX_FRAME_BYTES = 1024;
constexpr size_t MAX_NEGOTIATED_FRAME = 512;
constexpr size_t MAX_ENVELOPE_BYTES = 20 * 1024;  // bounded memory
constexpr size_t MAX_TEXT_CHARS = 4000;
constexpr int MAX_HOPS = 4;

enum Type : uint8_t {
  HELLO = 1, WELCOME = 2, CHAT = 3, ACK = 4, NACK = 5, PING = 6,
  PONG = 7, BYE = 8, AUTH = 9, AUTH_RESULT = 10, TYPING = 11,
};
enum AckStatus : uint8_t {
  ACK_OK = 0, ACK_MALFORMED = 1, ACK_STORED_AT_RELAY = 2,
  ACK_PRIVATE_REJECTED = 3,
};

inline uint32_t crc32(const uint8_t* data, size_t len) {
  uint32_t crc = 0xFFFFFFFFu;
  for (size_t i = 0; i < len; i++) {
    crc ^= data[i];
    for (int bit = 0; bit < 8; bit++)
      crc = (crc & 1) ? (0xEDB88320u ^ (crc >> 1)) : (crc >> 1);
  }
  return crc ^ 0xFFFFFFFFu;
}
inline size_t clampFrameBytes(long n) {
  if (n < (long)MIN_FRAME_BYTES) return MIN_FRAME_BYTES;
  if (n > (long)MAX_NEGOTIATED_FRAME) return MAX_NEGOTIATED_FRAME;
  return (size_t)n;
}

struct Frame {
  uint8_t type = 0;
  uint32_t messageId = 0;
  uint16_t seq = 0;
  uint16_t total = 1;
  bool relayed = false;
  std::vector<uint8_t> payload;
};

inline std::vector<uint8_t> encodeFrame(uint8_t type, uint32_t messageId,
                                        const uint8_t* payload, size_t len,
                                        uint16_t seq = 0, uint16_t total = 1,
                                        bool relayed = false) {
  if (type < HELLO || type > TYPING || messageId == 0) return {};
  if (total < 1 || total > 8192 || seq >= total) return {};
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

// Bad magic/version/type/CRC: false, drop whole, no NACK.
inline bool decodeFrame(const uint8_t* data, size_t len, Frame* out) {
  if (!data || len < HEADER_BYTES + CRC_BYTES) return false;
  if (len > MAX_FRAME_BYTES) return false;
  if (data[0] != MAGIC) return false;
  uint8_t version = data[1] >> 4;
  uint8_t type = data[1] & 0x0F;
  if (version != VERSION || type < HELLO || type > TYPING) return false;
  uint32_t messageId = ((uint32_t)data[4] << 24) |
                       ((uint32_t)data[5] << 16) |
                       ((uint32_t)data[6] << 8) | data[7];
  uint16_t seq = (uint16_t)((data[8] << 8) | data[9]);
  uint16_t total = (uint16_t)((data[10] << 8) | data[11]);
  if (messageId == 0 || total < 1 || total > 8192 || seq >= total)
    return false;
  size_t payloadEnd = len - CRC_BYTES;
  uint32_t want = ((uint32_t)data[payloadEnd] << 24) |
                  ((uint32_t)data[payloadEnd + 1] << 16) |
                  ((uint32_t)data[payloadEnd + 2] << 8) | data[payloadEnd + 3];
  if (crc32(data, payloadEnd) != want) return false;
  out->type = type;
  out->messageId = messageId;
  out->seq = seq;
  out->total = total;
  out->relayed = (data[2] & 1) != 0;
  out->payload.assign(data + HEADER_BYTES, data + payloadEnd);
  return true;
}

inline std::vector<std::vector<uint8_t>> chunkMessage(
    uint8_t type, uint32_t messageId, const std::string& payload,
    size_t frameBytes, bool relayed = false) {
  size_t per = clampFrameBytes((long)frameBytes) - HEADER_BYTES - CRC_BYTES;
  size_t total = payload.empty() ? 1 : (payload.size() + per - 1) / per;
  std::vector<std::vector<uint8_t>> out;
  if (total > 8192) return out;
  for (size_t seq = 0; seq < total; seq++) {
    size_t at = seq * per;
    size_t n = payload.size() > at
                   ? (payload.size() - at < per ? payload.size() - at : per)
                   : 0;
    out.push_back(encodeFrame(
        type, messageId,
        reinterpret_cast<const uint8_t*>(payload.data()) + at, n,
        (uint16_t)seq, (uint16_t)total, relayed));
  }
  return out;
}

// ---- Minimal JSON (envelopes only; depth/size capped) -------------

struct Json {
  enum Kind { Null, Bool, Num, Str, Arr, Obj } kind = Null;
  bool boolean = false;
  double num = 0;
  std::string str;
  std::vector<Json> arr;
  std::vector<std::pair<std::string, Json>> obj;
  const Json* find(const char* key) const {
    if (kind != Obj) return nullptr;
    for (const auto& kv : obj)
      if (kv.first == key) return &kv.second;
    return nullptr;
  }
  static Json object() { Json j; j.kind = Obj; return j; }
  static Json array() { Json j; j.kind = Arr; return j; }
  static Json string(std::string v) {
    Json j; j.kind = Str; j.str = std::move(v); return j;
  }
  static Json number(double v) { Json j; j.kind = Num; j.num = v; return j; }
  static Json boolean_(bool v) { Json j; j.kind = Bool; j.boolean = v; return j; }
  void set(const char* key, Json value) {
    obj.emplace_back(key, std::move(value));
  }
};

namespace detail {
struct Parser {
  const uint8_t* p;
  const uint8_t* end;
  int depth = 0;
  void ws() {
    while (p < end && (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r'))
      p++;
  }
  bool consume(char c) {
    ws();
    if (p < end && *p == (uint8_t)c) { p++; return true; }
    return false;
  }
  static void appendUtf8(std::string* out, uint32_t cp) {
    if (cp < 0x80) {
      out->push_back((char)cp);
    } else if (cp < 0x800) {
      out->push_back((char)(0xC0 | (cp >> 6)));
      out->push_back((char)(0x80 | (cp & 0x3F)));
    } else if (cp < 0x10000) {
      out->push_back((char)(0xE0 | (cp >> 12)));
      out->push_back((char)(0x80 | ((cp >> 6) & 0x3F)));
      out->push_back((char)(0x80 | (cp & 0x3F)));
    } else {
      out->push_back((char)(0xF0 | (cp >> 18)));
      out->push_back((char)(0x80 | ((cp >> 12) & 0x3F)));
      out->push_back((char)(0x80 | ((cp >> 6) & 0x3F)));
      out->push_back((char)(0x80 | (cp & 0x3F)));
    }
  }
  bool hex4(uint32_t* out) {
    if (end - p < 4) return false;
    uint32_t v = 0;
    for (int i = 0; i < 4; i++) {
      char c = (char)*p++;
      v <<= 4;
      if (c >= '0' && c <= '9') v |= (uint32_t)(c - '0');
      else if (c >= 'a' && c <= 'f') v |= (uint32_t)(c - 'a' + 10);
      else if (c >= 'A' && c <= 'F') v |= (uint32_t)(c - 'A' + 10);
      else return false;
    }
    *out = v;
    return true;
  }
  bool parseString(std::string* out) {
    if (p >= end || *p != '"') return false;
    p++;
    while (p < end) {
      uint8_t c = *p++;
      if (c == '"') return true;
      if (c < 0x20) return false;
      if (c != '\\') { out->push_back((char)c); continue; }
      if (p >= end) return false;
      char e = (char)*p++;
      switch (e) {
        case '"': out->push_back('"'); break;
        case '\\': out->push_back('\\'); break;
        case '/': out->push_back('/'); break;
        case 'b': out->push_back('\b'); break;
        case 'f': out->push_back('\f'); break;
        case 'n': out->push_back('\n'); break;
        case 'r': out->push_back('\r'); break;
        case 't': out->push_back('\t'); break;
        case 'u': {
          uint32_t cp;
          if (!hex4(&cp)) return false;
          if (cp >= 0xD800 && cp <= 0xDBFF) {  // high surrogate
            if (end - p >= 2 && p[0] == '\\' && p[1] == 'u') {
              p += 2;
              uint32_t lo;
              if (!hex4(&lo) || lo < 0xDC00 || lo > 0xDFFF) return false;
              cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
            } else return false;
          } else if (cp >= 0xDC00 && cp <= 0xDFFF) return false;
          appendUtf8(out, cp);
          break;
        }
        default: return false;
      }
    }
    return false;
  }
  bool parseValue(Json* out) {
    if (++depth > 16) return false;
    ws();
    bool ok = false;
    if (p >= end) { depth--; return false; }
    char c = (char)*p;
    if (c == '{') {
      p++;
      *out = Json::object();
      ok = true;
      if (!consume('}')) {
        for (;;) {
          ws();
          std::string key;
          if (!parseString(&key) || !consume(':')) { ok = false; break; }
          Json value;
          if (!parseValue(&value)) { ok = false; break; }
          out->obj.emplace_back(std::move(key), std::move(value));
          if (consume('}')) break;
          if (!consume(',')) { ok = false; break; }
        }
      }
    } else if (c == '[') {
      p++;
      *out = Json::array();
      ok = true;
      if (!consume(']')) {
        for (;;) {
          Json value;
          if (!parseValue(&value)) { ok = false; break; }
          out->arr.push_back(std::move(value));
          if (consume(']')) break;
          if (!consume(',')) { ok = false; break; }
        }
      }
    } else if (c == '"') {
      std::string v;
      ok = parseString(&v);
      if (ok) *out = Json::string(std::move(v));
    } else if (c == 't' && end - p >= 4 &&
               std::memcmp(p, "true", 4) == 0) {
      p += 4; *out = Json::boolean_(true); ok = true;
    } else if (c == 'f' && end - p >= 5 &&
               std::memcmp(p, "false", 5) == 0) {
      p += 5; *out = Json::boolean_(false); ok = true;
    } else if (c == 'n' && end - p >= 4 &&
               std::memcmp(p, "null", 4) == 0) {
      p += 4; *out = Json(); ok = true;
    } else if (c == '-' || (c >= '0' && c <= '9')) {
      const uint8_t* start = p;
      if (*p == '-') p++;
      while (p < end && ((*p >= '0' && *p <= '9') || *p == '.' ||
                         *p == 'e' || *p == 'E' || *p == '+' || *p == '-'))
        p++;
      std::string text(reinterpret_cast<const char*>(start),
                       (size_t)(p - start));
      char* tail = nullptr;
      double v = std::strtod(text.c_str(), &tail);
      ok = tail && *tail == '\0';
      if (ok) *out = Json::number(v);
    }
    depth--;
    return ok;
  }
};
}  // namespace detail

inline bool parseJson(const uint8_t* data, size_t len, Json* out) {
  if (!data || len > MAX_ENVELOPE_BYTES) return false;
  detail::Parser parser{data, data + len, 0};
  if (!parser.parseValue(out)) return false;
  parser.ws();
  return parser.p == parser.end && out->kind == Json::Obj;
}

inline void appendJsonString(std::string* out, const std::string& v) {
  static const char* hex = "0123456789abcdef";
  out->push_back('"');
  for (uint8_t c : v) {
    switch (c) {
      case '"': *out += "\\\""; break;
      case '\\': *out += "\\\\"; break;
      case '\b': *out += "\\b"; break;
      case '\f': *out += "\\f"; break;
      case '\n': *out += "\\n"; break;
      case '\r': *out += "\\r"; break;
      case '\t': *out += "\\t"; break;
      default:
        if (c < 0x20) {
          *out += "\\u00";
          out->push_back(hex[c >> 4]);
          out->push_back(hex[c & 0x0F]);
        } else out->push_back((char)c);
    }
  }
  out->push_back('"');
}

inline void appendJson(std::string* out, const Json& j) {
  switch (j.kind) {
    case Json::Null: *out += "null"; break;
    case Json::Bool: *out += j.boolean ? "true" : "false"; break;
    case Json::Num: {
      // Envelope numbers are integral (ts, hops, maxFrame, v).
      long long v = (long long)j.num;
      if ((double)v == j.num) *out += std::to_string(v);
      else {
        char buf[32];
        std::snprintf(buf, sizeof(buf), "%.17g", j.num);
        *out += buf;
      }
      break;
    }
    case Json::Str: appendJsonString(out, j.str); break;
    case Json::Arr:
      out->push_back('[');
      for (size_t i = 0; i < j.arr.size(); i++) {
        if (i) out->push_back(',');
        appendJson(out, j.arr[i]);
      }
      out->push_back(']');
      break;
    case Json::Obj:
      out->push_back('{');
      for (size_t i = 0; i < j.obj.size(); i++) {
        if (i) out->push_back(',');
        appendJsonString(out, j.obj[i].first);
        out->push_back(':');
        appendJson(out, j.obj[i].second);
      }
      out->push_back('}');
      break;
  }
}
inline std::string serializeJson(const Json& j) {
  std::string out;
  appendJson(&out, j);
  return out;
}

// ---- Relay ---------------------------------------------------------

inline std::string sanitizePeerId(const std::string& v) {
  std::string clean;
  for (char c : v) {
    bool ok = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
              (c >= '0' && c <= '9') || c == '.' || c == '_' || c == '-';
    if (ok && clean.size() < 64) clean.push_back(c);
  }
  return clean.size() >= 4 ? clean : std::string();
}
inline bool isHex(const std::string& v, size_t len) {
  if (v.size() != len) return false;
  for (char c : v) {
    bool ok = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') ||
              (c >= 'A' && c <= 'F');
    if (!ok) return false;
  }
  return true;
}
inline std::string shortString(const Json* j, size_t maxLen,
                               const char* fallback) {
  if (j && j->kind == Json::Str && !j->str.empty() &&
      j->str.size() <= maxLen)
    return j->str;
  return fallback;
}
inline size_t utf8Chars(const std::string& v) {
  size_t n = 0;
  for (uint8_t c : v)
    if ((c & 0xC0) != 0x80) n++;
  return n;
}

struct Stats {
  uint32_t rxFrames = 0, badFrames = 0, forwarded = 0, stored = 0,
           dropped = 0, duplicates = 0, deliveredLocal = 0,
           privateRejected = 0;
};

class Relay {
 public:
  struct Config {
    std::string peerId;  // e.g. "esp32-relay-a1b2c3"
    std::string name = RELAY_DEVICE_NAME;
    size_t maxCentrals = 4;
    size_t maxStoredPerPeer = 16;
    size_t maxStoredTotal = 32;
    uint32_t storeTtlMs = 60u * 60u * 1000u;
    uint32_t ackTimeoutMs = 4000;
    int maxRetries = 3;
  };
  using SendFn = std::function<void(uint16_t connId, const uint8_t* data,
                                    size_t len)>;
  using LogFn = std::function<void(const std::string& line)>;

  Relay(Config config, SendFn send, LogFn log = nullptr)
      : config_(std::move(config)), send_(std::move(send)),
        log_(std::move(log)) {}

  const std::string& peerId() const { return config_.peerId; }
  const Stats& stats() const { return stats_; }
  size_t centralCount() const { return centrals_.size(); }
  size_t identifiedCount() const {
    size_t n = 0;
    for (const auto& kv : centrals_)
      if (!kv.second.peerId.empty()) n++;
    return n;
  }
  size_t storedCount() const { return storedTotal_; }

  // Returns false when full (sketch should disconnect the extra).
  bool connect(uint16_t connId, int attPayload) {
    auto it = centrals_.find(connId);
    if (it != centrals_.end()) {
      it->second.attPayload = att(attPayload);
      return true;
    }
    if (centrals_.size() >= config_.maxCentrals) return false;
    Central c;
    c.connId = connId;
    c.attPayload = att(attPayload);
    centrals_.emplace(connId, std::move(c));
    return true;
  }

  void disconnect(uint16_t connId, uint32_t nowMs) {
    auto it = centrals_.find(connId);
    if (it == centrals_.end()) return;
    bool wasIdentified = !it->second.peerId.empty();
    // Undelivered queued mail goes back to the store, order kept.
    std::vector<OutItem> pending;
    if (it->second.hasInFlight) pending.push_back(it->second.inFlight.item);
    for (const auto& item : it->second.outbox) pending.push_back(item);
    centrals_.erase(it);
    for (auto rit = pending.rbegin(); rit != pending.rend(); ++rit)
      if (!rit->storeKey.empty())
        store(rit->storeKey, rit->origin, rit->envelopeJson, nowMs, true);
    if (wasIdentified) pushDirectory(0, false);
  }

  void setAttPayload(uint16_t connId, int attPayload) {
    auto it = centrals_.find(connId);
    if (it == centrals_.end()) return;
    int next = att(attPayload);
    if (next == it->second.attPayload) return;
    it->second.attPayload = next;
    if (!it->second.peerId.empty())
      queueEnvelope(&it->second, HELLO, helloJson(it->second, "hello"),
                    false, "", "");
  }

  void receive(uint16_t connId, const uint8_t* data, size_t len,
               uint32_t nowMs) {
    lastNowMs_ = nowMs;
    auto it = centrals_.find(connId);
    if (it == centrals_.end()) {
      if (!connect(connId, (int)MIN_FRAME_BYTES)) return;
      it = centrals_.find(connId);
    }
    Central& c = it->second;
    stats_.rxFrames++;
    Frame frame;
    if (!decodeFrame(data, len, &frame)) {
      stats_.badFrames++;  // drop whole, no NACK
      return;
    }
    switch (frame.type) {
      case ACK: {
        if (c.hasInFlight && c.inFlight.messageId == frame.messageId) {
          uint8_t status = frame.payload.empty() ? (uint8_t)ACK_OK
                                                 : frame.payload[0];
          finishInFlight(&c, status == ACK_OK ||
                                 status == ACK_STORED_AT_RELAY, nowMs);
        }
        return;
      }
      case NACK: {
        if (!c.hasInFlight || c.inFlight.messageId != frame.messageId)
          return;
        for (size_t i = 0; i + 1 < frame.payload.size(); i += 2) {
          size_t seq = ((size_t)frame.payload[i] << 8) | frame.payload[i + 1];
          if (seq < c.inFlight.frames.size())
            emit(c.connId, c.inFlight.frames[seq]);
        }
        return;
      }
      case PING: {
        auto pong = encodeFrame(PONG, frame.messageId, nullptr, 0);
        emit(c.connId, pong);
        return;
      }
      case PONG:
      case BYE:
      case TYPING:  // direct-only: never relayed, stored or ACKed
        return;
      default:
        break;
    }
    Reassembly result = c.reassembler.push(frame);
    if (result.status == Reassembly::Duplicate) {
      if (frame.type == CHAT) sendAck(&c, frame.messageId, ACK_OK);
      else if (frame.type == HELLO)
        queueEnvelope(&c, WELCOME, helloJson(c, "welcome"), false, "", "");
      return;
    }
    if (result.status == Reassembly::Pending) {
      if (result.sawLast && !result.missing.empty()) {
        size_t per = sendFrameBytes(c) > HEADER_BYTES + CRC_BYTES
                         ? (sendFrameBytes(c) - HEADER_BYTES - CRC_BYTES) / 2
                         : 1;
        if (per < 1) per = 1;
        for (size_t i = 0; i < result.missing.size(); i += per) {
          std::vector<uint8_t> payload;
          for (size_t k = i; k < result.missing.size() && k < i + per; k++) {
            payload.push_back((uint8_t)(result.missing[k] >> 8));
            payload.push_back((uint8_t)result.missing[k]);
          }
          emit(c.connId, encodeFrame(NACK, frame.messageId, payload.data(),
                                     payload.size()));
        }
      }
      return;
    }
    if (result.status != Reassembly::Complete) {
      stats_.dropped++;
      return;
    }
    Json env;
    if (!parseJson(result.payload.data(), result.payload.size(), &env)) {
      if (frame.type == CHAT) sendAck(&c, frame.messageId, ACK_MALFORMED);
      return;
    }
    if (frame.type == HELLO || frame.type == WELCOME)
      handleHello(&c, frame.type, env, nowMs);
    else if (frame.type == AUTH)
      handleAuth(&c, env);
    else if (frame.type == CHAT) {
      uint8_t status = routeChat(&c, env, nowMs);
      sendAck(&c, frame.messageId, status);
    }
  }

  void tick(uint32_t nowMs) {
    lastNowMs_ = nowMs;
    for (auto& kv : centrals_) {
      Central& c = kv.second;
      if (!c.hasInFlight) continue;
      if ((int32_t)(nowMs - c.inFlight.sentAtMs) <
          (int32_t)config_.ackTimeoutMs)
        continue;
      if (c.inFlight.retries >= config_.maxRetries) {
        stats_.dropped++;
        finishInFlight(&c, false, nowMs);
      } else {
        c.inFlight.retries++;
        c.inFlight.sentAtMs = nowMs;
        for (const auto& f : c.inFlight.frames) emit(c.connId, f);
      }
    }
    pruneStored(nowMs);
  }

 private:
  struct OutItem {
    uint8_t type = CHAT;
    std::string envelopeJson;
    bool expectAck = true;
    std::string storeKey;  // "" none, "*" broadcast, else peerId
    std::string origin;
  };
  struct InFlight {
    OutItem item;
    uint32_t messageId = 0;
    std::vector<std::vector<uint8_t>> frames;
    uint32_t sentAtMs = 0;
    int retries = 0;
  };
  struct Reassembly {
    enum Status { Pending, Complete, Duplicate, Dropped } status = Pending;
    std::vector<uint8_t> payload;
    std::vector<uint16_t> missing;
    bool sawLast = false;
  };
  struct Reassembler {
    struct Partial {
      uint8_t type = 0;
      uint16_t total = 1;
      std::map<uint16_t, std::vector<uint8_t>> chunks;
      size_t bytes = 0;
      bool sawLast = false;
    };
    std::map<uint32_t, Partial> partials;
    std::deque<uint32_t> completed;
    Reassembly push(const Frame& frame) {
      Reassembly r;
      for (uint32_t id : completed)
        if (id == frame.messageId) {
          r.status = Reassembly::Duplicate;
          return r;
        }
      auto it = partials.find(frame.messageId);
      if (it == partials.end()) {
        if (partials.size() >= 4) {
          r.status = Reassembly::Dropped;
          return r;
        }
        Partial p;
        p.type = frame.type;
        p.total = frame.total;
        it = partials.emplace(frame.messageId, std::move(p)).first;
      }
      Partial& p = it->second;
      if (p.total != frame.total || p.type != frame.type) {
        partials.erase(it);
        r.status = Reassembly::Dropped;
        return r;
      }
      if (frame.seq == frame.total - 1) p.sawLast = true;
      r.sawLast = p.sawLast;
      if (!p.chunks.count(frame.seq)) {
        p.bytes += frame.payload.size();
        if (p.bytes > MAX_ENVELOPE_BYTES) {
          partials.erase(it);
          r.status = Reassembly::Dropped;
          return r;
        }
        p.chunks[frame.seq] = frame.payload;
      }
      if (p.chunks.size() < frame.total) {
        for (uint16_t i = 0; i < frame.total; i++)
          if (!p.chunks.count(i)) r.missing.push_back(i);
        r.status = Reassembly::Pending;
        return r;
      }
      for (uint16_t i = 0; i < frame.total; i++)
        r.payload.insert(r.payload.end(), p.chunks[i].begin(),
                         p.chunks[i].end());
      partials.erase(it);
      completed.push_back(frame.messageId);
      while (completed.size() > 256) completed.pop_front();
      r.status = Reassembly::Complete;
      return r;
    }
  };
  struct Central {
    uint16_t connId = 0;
    int attPayload = (int)MIN_FRAME_BYTES;
    std::string peerId, name, app;
    int centralMaxFrame = (int)MIN_FRAME_BYTES;
    bool hasPrivate = false;
    std::string privSalt, privChallenge;
    Reassembler reassembler;
    std::deque<OutItem> outbox;
    bool hasInFlight = false;
    InFlight inFlight;
  };
  struct Stored {
    std::string envelopeJson;
    std::string origin;
    uint32_t atMs = 0;
  };

  static int att(int mtuPayload) {
    return mtuPayload < (int)MIN_FRAME_BYTES ? (int)MIN_FRAME_BYTES
                                             : mtuPayload;
  }
  size_t sendFrameBytes(const Central& c) const {
    long n = c.attPayload < c.centralMaxFrame ? c.attPayload
                                               : c.centralMaxFrame;
    return clampFrameBytes(n);
  }
  void emit(uint16_t connId, const std::vector<uint8_t>& frame) {
    if (send_ && !frame.empty()) send_(connId, frame.data(), frame.size());
  }
  void log(const std::string& line) {
    if (log_) log_(line);
  }
  Central* centralForPeer(const std::string& peerId) {
    for (auto& kv : centrals_)
      if (kv.second.peerId == peerId) return &kv.second;
    return nullptr;
  }

  std::string helloJson(const Central& forCentral, const char* kind) {
    Json env = Json::object();
    env.set("kind", Json::string(kind));
    env.set("v", Json::number(1));
    env.set("peerId", Json::string(config_.peerId));
    env.set("name", Json::string(config_.name));
    env.set("app", Json::string(RELAY_APP));
    env.set("maxFrame",
            Json::number((double)clampFrameBytes(forCentral.attPayload)));
    Json caps = Json::array();
    for (const char* cap :
         {"chat", "ack", "nack", "crc32", "relay", "directory"})
      caps.arr.push_back(Json::string(cap));
    env.set("caps", std::move(caps));
    Json directory = Json::array();
    for (const auto& kv : centrals_) {
      const Central& other = kv.second;
      if (other.connId == forCentral.connId || other.peerId.empty())
        continue;
      Json entry = Json::object();
      entry.set("peerId", Json::string(other.peerId));
      entry.set("name", Json::string(other.name.empty()
                                         ? "PlaneChat peer" : other.name));
      if (other.hasPrivate) {
        Json priv = Json::object();
        priv.set("required", Json::boolean_(true));
        priv.set("salt", Json::string(other.privSalt));
        priv.set("challenge", Json::string(other.privChallenge));
        entry.set("private", std::move(priv));
      }
      directory.arr.push_back(std::move(entry));
    }
    if (!directory.arr.empty()) env.set("directory", std::move(directory));
    return serializeJson(env);
  }

  void pushDirectory(uint16_t excludeConnId, bool hasExclude) {
    // Snapshot changed: push fresh hello to other identified
    // centrals; they reply welcome (no loop: only identity changes
    // and leaves trigger this).
    std::vector<uint16_t> targets;
    for (const auto& kv : centrals_)
      if (!kv.second.peerId.empty() &&
          (!hasExclude || kv.first != excludeConnId))
        targets.push_back(kv.first);
    for (uint16_t connId : targets) {
      auto it = centrals_.find(connId);
      if (it != centrals_.end())
        queueEnvelope(&it->second, HELLO,
                      helloJson(it->second, "hello"), false, "", "");
    }
  }

  void handleHello(Central* c, uint8_t type, const Json& env,
                   uint32_t nowMs) {
    std::string kind = shortString(env.find("kind"), 16, "");
    if (kind != "hello" && kind != "welcome") return;
    std::string peerId = sanitizePeerId(shortString(env.find("peerId"),
                                                    128, ""));
    if (peerId.empty() || peerId == config_.peerId) return;
    std::string name = shortString(env.find("name"), 64, "PlaneChat peer");
    bool hasPrivate = false;
    std::string salt, challenge;
    if (const Json* priv = env.find("private")) {
      const Json* required = priv->find("required");
      salt = shortString(priv->find("salt"), 64, "");
      challenge = shortString(priv->find("challenge"), 64, "");
      hasPrivate = required && required->kind == Json::Bool &&
                   required->boolean && isHex(salt, 32) &&
                   isHex(challenge, 32);
    }
    bool identityChanged = c->peerId != peerId || c->name != name ||
                           c->hasPrivate != hasPrivate ||
                           c->privSalt != salt ||
                           c->privChallenge != challenge;
    c->peerId = peerId;
    c->name = name;
    c->app = shortString(env.find("app"), 64, "");
    const Json* maxFrame = env.find("maxFrame");
    c->centralMaxFrame = (int)clampFrameBytes(
        maxFrame && maxFrame->kind == Json::Num ? (long)maxFrame->num
                                                : (long)MIN_FRAME_BYTES);
    c->hasPrivate = hasPrivate;
    c->privSalt = hasPrivate ? salt : "";
    c->privChallenge = hasPrivate ? challenge : "";
    log("hello from " + name + " (" + peerId + ")");
    if (type == HELLO)
      queueEnvelope(c, WELCOME, helloJson(*c, "welcome"), false, "", "");
    if (identityChanged) pushDirectory(c->connId, true);
    flushStored(c, nowMs);
  }

  void handleAuth(Central* c, const Json& env) {
    std::string forId = shortString(env.find("for"), 128, "");
    if (!forId.empty() && forId != config_.peerId) {
      // Forward for the private person to verify; never answer here.
      Central* target = centralForPeer(forId);
      if (target && target != c)
        queueEnvelope(target, AUTH, serializeJson(env), false, "", "");
      else
        stats_.dropped++;
      return;
    }
    Json result = Json::object();
    result.set("kind", Json::string("auth-result"));
    result.set("v", Json::number(1));
    result.set("ok", Json::boolean_(true));
    result.set("reason", Json::string("not-required"));
    result.set("retryAfterMs", Json());
    queueEnvelope(c, AUTH_RESULT, serializeJson(result), false, "", "");
  }

  uint8_t routeChat(Central* sender, const Json& env, uint32_t nowMs) {
    if (shortString(env.find("kind"), 16, "") != "chat")
      return ACK_MALFORMED;
    std::string id = shortString(env.find("id"), 128, "");
    const Json* textJson = env.find("text");
    if (id.empty() || !textJson || textJson->kind != Json::Str ||
        textJson->str.empty() ||
        utf8Chars(textJson->str) > MAX_TEXT_CHARS)
      return ACK_MALFORMED;
    std::string originId, originName;
    if (const Json* from = env.find("from")) {
      originId = sanitizePeerId(shortString(from->find("peerId"), 128, ""));
      if (!originId.empty())
        originName = shortString(from->find("name"), 64, "PlaneChat peer");
    }
    if (originId.empty()) {
      originId = sender->peerId;
      originName = sender->name.empty() ? "PlaneChat peer" : sender->name;
    }
    if (originId.empty()) originId = config_.peerId;
    std::string to;
    bool hasTo = false;
    if (const Json* toJson = env.find("to")) {
      if (toJson->kind == Json::Str && toJson->str == "*") {
        to = "*";
        hasTo = true;
      } else if (toJson->kind == Json::Str) {
        to = sanitizePeerId(toJson->str);
        hasTo = !to.empty();
        if (!hasTo) return ACK_MALFORMED;
      }
    }
    const Json* hopsJson = env.find("hops");
    int hops = hopsJson && hopsJson->kind == Json::Num && hopsJson->num > 0
                   ? (int)hopsJson->num
                   : 0;
    if (hops > MAX_HOPS) return ACK_MALFORMED;
    std::string auth = shortString(env.find("auth"), 128, "");
    if (!isHex(auth, 64)) auth.clear();
    std::string seenKey = originId + "\n" + id;
    if (seen_.count(seenKey)) {
      stats_.duplicates++;
      return ACK_OK;
    }
    // Known-private destination without proof: reject early; the
    // person themselves still verifies proofs we forward.
    if (hasTo && to != "*" && to != config_.peerId && auth.empty()) {
      Central* dest = centralForPeer(to);
      if (dest && dest->hasPrivate) {
        stats_.privateRejected++;
        stats_.dropped++;
        return ACK_PRIVATE_REJECTED;
      }
    }
    seen_.insert(seenKey);
    seenOrder_.push_back(seenKey);
    while (seenOrder_.size() > 512) {
      seen_.erase(seenOrder_.front());
      seenOrder_.pop_front();
    }
    Json out = Json::object();
    out.set("kind", Json::string("chat"));
    out.set("v", Json::number(1));
    out.set("id", Json::string(id));
    out.set("text", Json::string(textJson->str));
    const Json* ts = env.find("ts");
    out.set("ts", Json::number(ts && ts->kind == Json::Num ? ts->num : 0));
    Json from = Json::object();
    from.set("peerId", Json::string(originId));
    from.set("name", Json::string(originName));
    out.set("from", std::move(from));
    if (hasTo) out.set("to", Json::string(to));
    out.set("hops", Json::number(hops + 1));
    if (!auth.empty()) out.set("auth", Json::string(auth));
    std::string outJson = serializeJson(out);

    if (!hasTo || to == config_.peerId) {
      stats_.deliveredLocal++;  // nobody reads relay-addressed chat
      return ACK_OK;
    }
    if (to == "*") {
      std::vector<uint16_t> targets;
      for (const auto& kv : centrals_)
        if (!kv.second.peerId.empty() && kv.first != sender->connId &&
            kv.second.peerId != originId)
          targets.push_back(kv.first);
      if (targets.empty()) {
        store("*", originId, outJson, nowMs, false);
        return ACK_STORED_AT_RELAY;
      }
      for (uint16_t connId : targets) {
        auto it = centrals_.find(connId);
        if (it != centrals_.end()) {
          queueEnvelope(&it->second, CHAT, outJson, true, "*", originId);
          stats_.forwarded++;
        }
      }
      return ACK_OK;
    }
    Central* target = centralForPeer(to);
    if (target && target != sender) {
      queueEnvelope(target, CHAT, outJson, true, to, originId);
      stats_.forwarded++;
      return ACK_OK;
    }
    store(to, originId, outJson, nowMs, false);
    return ACK_STORED_AT_RELAY;
  }

  void queueEnvelope(Central* c, uint8_t type, std::string envelopeJson,
                     bool expectAck, std::string storeKey,
                     std::string origin) {
    OutItem item;
    item.type = type;
    item.envelopeJson = std::move(envelopeJson);
    item.expectAck = expectAck;
    item.storeKey = std::move(storeKey);
    item.origin = std::move(origin);
    c->outbox.push_back(std::move(item));
    pump(c, lastNowMs_);
  }

  void pump(Central* c, uint32_t nowMs) {
    while (!c->hasInFlight && !c->outbox.empty()) {
      OutItem item = std::move(c->outbox.front());
      c->outbox.pop_front();
      uint32_t messageId = nextMessageId_;
      nextMessageId_ = (nextMessageId_ + 1) & 0xFFFFFFFFu;
      if (nextMessageId_ == 0) nextMessageId_ = 1;
      auto frames = chunkMessage(item.type, messageId, item.envelopeJson,
                                 sendFrameBytes(*c),
                                 item.type == CHAT);
      if (!item.expectAck) {
        for (const auto& f : frames) emit(c->connId, f);
        continue;
      }
      c->inFlight.item = std::move(item);
      c->inFlight.messageId = messageId;
      c->inFlight.frames = std::move(frames);
      c->inFlight.sentAtMs = nowMs;
      c->inFlight.retries = 0;
      c->hasInFlight = true;
      for (const auto& f : c->inFlight.frames) emit(c->connId, f);
    }
  }

  void finishInFlight(Central* c, bool ok, uint32_t nowMs) {
    if (!c->hasInFlight) return;
    OutItem item = std::move(c->inFlight.item);
    c->hasInFlight = false;
    c->inFlight = InFlight();
    if (!ok && !item.storeKey.empty())
      store(item.storeKey, item.origin, item.envelopeJson, nowMs, true);
    pump(c, nowMs);
  }

  void sendAck(Central* c, uint32_t messageId, uint8_t status) {
    emit(c->connId, encodeFrame(ACK, messageId, &status, 1));
  }

  void store(const std::string& key, const std::string& origin,
             const std::string& envelopeJson, uint32_t nowMs, bool front) {
    auto& queue = stored_[key];
    Stored entry{envelopeJson, origin, nowMs};
    if (front) queue.push_front(std::move(entry));
    else queue.push_back(std::move(entry));
    storedTotal_++;
    while (queue.size() > config_.maxStoredPerPeer) {
      if (front) queue.pop_back();
      else queue.pop_front();
      storedTotal_--;
      stats_.dropped++;
    }
    while (storedTotal_ > config_.maxStoredTotal) {
      // Drop oldest overall; sender was told stored, not delivered.
      bool droppedOne = false;
      for (auto& kv : stored_) {
        if (!kv.second.empty()) {
          kv.second.pop_front();
          storedTotal_--;
          stats_.dropped++;
          droppedOne = true;
          break;
        }
      }
      if (!droppedOne) break;
    }
    if (queue.empty()) stored_.erase(key);
    stats_.stored++;
  }

  void pruneStored(uint32_t nowMs) {
    for (auto it = stored_.begin(); it != stored_.end();) {
      auto& queue = it->second;
      while (!queue.empty() &&
             (int32_t)(nowMs - queue.front().atMs) >
                 (int32_t)config_.storeTtlMs) {
        queue.pop_front();
        storedTotal_--;
        stats_.dropped++;
      }
      if (queue.empty()) it = stored_.erase(it);
      else ++it;
    }
  }

  void flushStored(Central* c, uint32_t nowMs) {
    if (c->peerId.empty()) return;
    pruneStored(nowMs);
    for (const std::string& key : {c->peerId, std::string("*")}) {
      auto it = stored_.find(key);
      if (it == stored_.end()) continue;
      std::deque<Stored> pending = std::move(it->second);
      storedTotal_ -= pending.size();
      stored_.erase(it);
      for (const auto& entry : pending) {
        if (key == "*" && entry.origin == c->peerId) {
          store(key, entry.origin, entry.envelopeJson, entry.atMs, false);
          continue;
        }
        queueEnvelope(c, CHAT, entry.envelopeJson, true, key,
                      entry.origin);
      }
    }
  }

  Config config_;
  SendFn send_;
  LogFn log_;
  Stats stats_;
  std::map<uint16_t, Central> centrals_;
  std::map<std::string, std::deque<Stored>> stored_;
  size_t storedTotal_ = 0;
  std::set<std::string> seen_;
  std::deque<std::string> seenOrder_;
  // One outbound messageId space for all centrals (broadcast-safe,
  // and targeted transports do not care).
  uint32_t nextMessageId_ = 1;
  uint32_t lastNowMs_ = 0;

 public:
  // Sketch glue calls this so queued sends timestamp retries sanely
  // even when queueEnvelope is reached outside receive()/tick().
  void noteTime(uint32_t nowMs) { lastNowMs_ = nowMs; }
};

}  // namespace planechat_relay
