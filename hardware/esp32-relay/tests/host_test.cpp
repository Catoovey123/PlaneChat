// Host test for planechat_relay_core.h (no Arduino/NimBLE needed).
// Build/run: tests/run.sh  (or g++ -std=c++17 -Wall -Wextra -Werror
//   hardware/esp32-relay/tests/host_test.cpp -o /tmp/relay_test)
#include <cstdio>
#include <string>
#include <vector>

#include "../planechat_relay_core.h"

using namespace planechat_relay;

static int failures = 0;
#define CHECK(cond, msg) do { \
  if (!(cond)) { std::printf("FAIL: %s (line %d)\n", msg, __LINE__); \
                 failures++; } \
} while (0)

// One fake central: writes frames in, collects targeted notify out.
struct FakeCentral {
  Relay* relay;
  uint16_t connId;
  std::string peerId, name;
  std::vector<std::vector<uint8_t>> inbox;
  std::vector<std::pair<int, Json>> envelopes;
  std::vector<std::pair<uint32_t, int>> acks;
  uint32_t nextId = 100;
  // tiny reassembler for relay->central envelopes
  std::map<uint32_t, std::map<uint16_t, std::vector<uint8_t>>> partials;
  std::map<uint32_t, uint16_t> totals;

  void onNotify(const uint8_t* data, size_t len) {
    inbox.emplace_back(data, data + len);
    Frame frame;
    if (!decodeFrame(data, len, &frame)) return;
    if (frame.type == ACK) {
      acks.emplace_back(frame.messageId,
                        frame.payload.empty() ? 0 : frame.payload[0]);
      return;
    }
    if (frame.type == PING || frame.type == PONG || frame.type == NACK ||
        frame.type == BYE || frame.type == TYPING)
      return;
    partials[frame.messageId][frame.seq] = frame.payload;
    totals[frame.messageId] = frame.total;
    if (partials[frame.messageId].size() == frame.total) {
      std::vector<uint8_t> payload;
      for (uint16_t i = 0; i < frame.total; i++)
        payload.insert(payload.end(),
                       partials[frame.messageId][i].begin(),
                       partials[frame.messageId][i].end());
      Json env;
      if (parseJson(payload.data(), payload.size(), &env))
        envelopes.emplace_back(frame.type, env);
      partials.erase(frame.messageId);
    }
  }
  uint32_t send(uint8_t type, const std::string& json, uint32_t nowMs,
                size_t frameBytes = 20) {
    uint32_t mid = ++nextId;
    for (const auto& f : chunkMessage(type, mid, json, frameBytes))
      relay->receive(connId, f.data(), f.size(), nowMs);
    return mid;
  }
  void hello(uint32_t nowMs, bool priv = false) {
    std::string json = "{\"kind\":\"hello\",\"v\":1,\"peerId\":\"" + peerId +
        "\",\"name\":\"" + name +
        "\",\"app\":\"planechat-web\",\"maxFrame\":182,"
        "\"caps\":[\"chat\",\"ack\",\"nack\",\"crc32\"]";
    if (priv)
      json += ",\"private\":{\"required\":true,\"salt\":\"" +
              std::string(32, 'a') + "\",\"challenge\":\"" +
              std::string(32, 'b') + "\"}";
    json += "}";
    send(HELLO, json, nowMs);
  }
  uint32_t chat(const std::string& text, const std::string& to,
                const std::string& id, uint32_t nowMs,
                const std::string& auth = "") {
    Json env = Json::object();
    env.set("kind", Json::string("chat"));
    env.set("v", Json::number(1));
    env.set("id", Json::string(id));
    env.set("text", Json::string(text));
    env.set("ts", Json::number(1730000000000.0));
    Json from = Json::object();
    from.set("peerId", Json::string(peerId));
    from.set("name", Json::string(name));
    env.set("from", std::move(from));
    env.set("to", Json::string(to));
    if (!auth.empty()) env.set("auth", Json::string(auth));
    return send(CHAT, serializeJson(env), nowMs);
  }
  std::vector<Json> ofType(int type) const {
    std::vector<Json> out;
    for (const auto& e : envelopes)
      if (e.first == type) out.push_back(e.second);
    return out;
  }
  bool acked(uint32_t mid, int status) const {
    for (const auto& a : acks)
      if (a.first == mid && a.second == status) return true;
    return false;
  }
};

struct Rig {
  std::vector<FakeCentral*> centrals;
  Relay relay;
  Rig() : relay(Relay::Config{"esp32-relay-test01"},
                [this](uint16_t connId, const uint8_t* data, size_t len) {
                  for (auto* c : centrals)
                    if (c->connId == connId) c->onNotify(data, len);
                }) {}
  FakeCentral& join(uint16_t connId, const std::string& peerId,
                    const std::string& name, uint32_t nowMs,
                    bool priv = false) {
    auto* c = new FakeCentral();
    c->relay = &relay; c->connId = connId;
    c->peerId = peerId; c->name = name;
    centrals.push_back(c);
    relay.connect(connId, 244);
    c->hello(nowMs, priv);
    return *c;
  }
  ~Rig() { for (auto* c : centrals) delete c; }
};

static std::string field(const Json& j, const char* key) {
  const Json* v = j.find(key);
  return v && v->kind == Json::Str ? v->str : std::string();
}

int main() {
  // CRC check value + frame round-trip incl. typing type.
  CHECK(crc32(reinterpret_cast<const uint8_t*>("123456789"), 9) ==
            0xCBF43926u, "crc32 check");
  {
    auto f = encodeFrame(TYPING, 7, reinterpret_cast<const uint8_t*>("x"), 1);
    Frame out;
    CHECK(decodeFrame(f.data(), f.size(), &out) && out.type == TYPING,
          "typing frame codec");
    f[12] ^= 0xFF;
    CHECK(!decodeFrame(f.data(), f.size(), &out), "bad CRC dropped");
  }
  // JSON unicode escapes incl. surrogate pair.
  {
    Json j;
    const char* text = "{\"kind\":\"chat\",\"text\":\"hi \\uD83D\\uDE00"
                       " \\\"q\\\" \\u00e9\"}";
    CHECK(parseJson(reinterpret_cast<const uint8_t*>(text),
                    std::strlen(text), &j), "json parse");
    CHECK(field(j, "text") == "hi \xF0\x9F\x98\x80 \"q\" \xC3\xA9",
          "json unicode");
    Json round;
    std::string ser = serializeJson(j);
    CHECK(parseJson(reinterpret_cast<const uint8_t*>(ser.data()),
                    ser.size(), &round) &&
              field(round, "text") == field(j, "text"), "json round-trip");
  }

  Rig rig;
  uint32_t now = 1000;
  FakeCentral& ana = rig.join(1, "phone-ana1", "Ana", now);
  auto welcomes = ana.ofType(WELCOME);
  CHECK(welcomes.size() == 1, "welcome on hello");
  CHECK(field(welcomes[0], "peerId") == "esp32-relay-test01", "relay id");
  CHECK(field(welcomes[0], "name") == "PlaneChat Relay", "relay name");
  CHECK(field(welcomes[0], "app") == "planechat-esp32-relay", "relay app");
  CHECK(welcomes[0].find("directory") == nullptr, "alone: no directory");

  FakeCentral& ben = rig.join(2, "phone-ben1", "Ben", now);
  auto benWelcome = ben.ofType(WELCOME).back();
  const Json* dir = benWelcome.find("directory");
  CHECK(dir && dir->arr.size() == 1 &&
            field(dir->arr[0], "peerId") == "phone-ana1",
        "directory lists Ana for Ben");
  // Ana got a directory push naming Ben.
  bool pushed = false;
  for (const auto& e : ana.ofType(HELLO)) {
    const Json* d = e.find("directory");
    if (d && d->arr.size() == 1 &&
        field(d->arr[0], "peerId") == "phone-ben1")
      pushed = true;
  }
  CHECK(pushed, "directory push to Ana on Ben join");

  // Routed chat: ACK ok to sender, targeted delivery, hops+1, dedupe.
  uint32_t mid = ana.chat("gate 4? \xF0\x9F\x98\x80", "phone-ben1", "c1", now);
  CHECK(ana.acked(mid, ACK_OK), "routed chat ACK ok");
  auto benChats = ben.ofType(CHAT);
  CHECK(benChats.size() == 1 && field(benChats[0], "id") == "c1",
        "chat delivered to Ben only");
  CHECK(field(benChats[0], "text") == "gate 4? \xF0\x9F\x98\x80",
        "chat text intact");
  const Json* hops = benChats[0].find("hops");
  CHECK(hops && hops->num == 1, "hops incremented");
  CHECK(ana.ofType(CHAT).empty(), "no echo to sender (targeted notify)");
  ana.chat("gate 4?", "phone-ben1", "c1", now);
  CHECK(ben.ofType(CHAT).size() == 1, "duplicate deduped");

  // Store-and-forward: ACK stored, flush on join.
  mid = ana.chat("see you", "phone-cid1", "c2", now);
  CHECK(ana.acked(mid, ACK_STORED_AT_RELAY), "stored ACK honest");
  FakeCentral& cid = rig.join(3, "phone-cid1", "Cid", now);
  CHECK(cid.ofType(CHAT).size() == 1 &&
            field(cid.ofType(CHAT)[0], "id") == "c2", "stored flushed");

  // Typing never relayed; bad frame dropped; ping/pong.
  size_t benInbox = ben.inbox.size();
  ana.send(TYPING,
           "{\"kind\":\"typing\",\"v\":1,\"ts\":1,\"from\":{\"peerId\":"
           "\"phone-ana1\",\"name\":\"Ana\"},\"to\":\"phone-ben1\","
           "\"typing\":true}",
           now);
  CHECK(ben.inbox.size() == benInbox, "typing dropped");
  const uint8_t junk[] = {0x00, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13,
                          14, 15, 16};
  rig.relay.receive(1, junk, sizeof(junk), now);
  CHECK(rig.relay.stats().badFrames >= 1, "bad frame counted");

  // Auth for a private person forwarded, not answered by relay.
  Rig rig2;
  FakeCentral& a2 = rig2.join(1, "phone-ana1", "Ana", now);
  FakeCentral& b2 = rig2.join(2, "phone-ben1", "Ben", now, true);
  // Private Ben, no auth on chat: early ACK 3.
  mid = a2.chat("secret", "phone-ben1", "c3", now);
  CHECK(a2.acked(mid, ACK_PRIVATE_REJECTED), "private dest early reject");
  a2.send(AUTH,
          "{\"kind\":\"auth\",\"v\":1,\"for\":\"phone-ben1\",\"from\":"
          "\"phone-ana1\",\"proof\":\"" + std::string(64, 'a') + "\"}",
          now);
  CHECK(b2.ofType(AUTH).size() == 1, "auth forwarded to Ben");
  CHECK(a2.ofType(AUTH_RESULT).empty(), "relay does not answer auth");
  // With proof attached, chat forwards (Ben verifies, not relay).
  mid = a2.chat("secret", "phone-ben1", "c4", now, std::string(64, 'a'));
  CHECK(a2.acked(mid, ACK_OK), "chat with proof forwarded");

  // Leave: directory push without Ben; max centrals enforced.
  ana.envelopes.clear();
  rig.relay.disconnect(2, now);
  bool leavePush = false;
  for (const auto& e : ana.ofType(HELLO)) {
    const Json* d = e.find("directory");
    bool hasBen = false;
    if (d)
      for (const auto& entry : d->arr)
        if (field(entry, "peerId") == "phone-ben1") hasBen = true;
    if (!hasBen) leavePush = true;
  }
  CHECK(leavePush, "directory push on leave");
  Rig rig3;
  for (uint16_t i = 1; i <= 4; i++) CHECK(rig3.relay.connect(i, 20),
                                          "central slot");
  CHECK(!rig3.relay.connect(5, 20), "5th central refused");

  // Retry tick: unacked forwarded chat retries, then re-stores.
  Rig rig4;
  FakeCentral& a4 = rig4.join(1, "phone-ana1", "Ana", now);
  FakeCentral& b4 = rig4.join(2, "phone-ben1", "Ben", now);
  a4.chat("retry me", "phone-ben1", "c5", now);
  size_t firstFrames = b4.inbox.size();
  rig4.relay.tick(now + 4001);
  CHECK(b4.inbox.size() > firstFrames, "retry resends frames");
  rig4.relay.tick(now + 8002);
  rig4.relay.tick(now + 12003);
  rig4.relay.tick(now + 16004);  // retries exhausted -> stored again
  CHECK(rig4.relay.storedCount() == 1, "unacked mail re-stored");

  if (failures) {
    std::printf("%d FAILURES\n", failures);
    return 1;
  }
  std::printf("esp32 relay core host test: all ok\n");
  return 0;
}
