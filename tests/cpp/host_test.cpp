// Host test for planechat_protocol.h against shared/test_vectors.json.
// Build/run: tests/cpp/host_test.sh .
#include <cstdio>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

#include "../../shared/planechat_protocol.h"

using namespace planechat;

static int failures = 0;
#define CHECK(cond, msg) do { \
  if (!(cond)) { std::printf("FAIL: %s\n", msg); failures++; } \
} while (0)

static std::vector<uint8_t> fromHex(const std::string& hex) {
  std::vector<uint8_t> out;
  for (size_t i = 0; i + 1 < hex.size(); i += 2) {
    out.push_back((uint8_t)std::stoi(hex.substr(i, 2), nullptr, 16));
  }
  return out;
}
static std::string toHex(const std::vector<uint8_t>& bytes) {
  static const char* digits = "0123456789abcdef";
  std::string out;
  for (uint8_t b : bytes) {
    out += digits[b >> 4];
    out += digits[b & 0x0F];
  }
  return out;
}
// Extract all values of "key": "value" / "key": number in order.
static std::vector<std::string> jsonStrings(const std::string& text,
                                            const std::string& key) {
  std::vector<std::string> out;
  std::string needle = "\"" + key + "\": \"";
  size_t at = 0;
  while ((at = text.find(needle, at)) != std::string::npos) {
    at += needle.size();
    size_t end = text.find('"', at);
    out.push_back(text.substr(at, end - at));
    at = end;
  }
  return out;
}
static std::vector<long long> jsonNumbers(const std::string& text,
                                          const std::string& key) {
  std::vector<long long> out;
  std::string needle = "\"" + key + "\": ";
  size_t at = 0;
  while ((at = text.find(needle, at)) != std::string::npos) {
    at += needle.size();
    out.push_back(std::stoll(text.substr(at)));
  }
  return out;
}

int main(int argc, char** argv) {
  if (argc < 2) {
    std::printf("usage: host_test <test_vectors.json>\n");
    return 2;
  }
  std::ifstream in(argv[1]);
  std::stringstream buffer;
  buffer << in.rdbuf();
  std::string vectors = buffer.str();
  CHECK(!vectors.empty(), "vectors file readable");

  // CRC32 vectors (inputs include UTF-8; JSON file is UTF-8 raw).
  auto crcInputs = jsonStrings(vectors, "input");
  auto crcValues = jsonNumbers(vectors, "crc");
  CHECK(crcInputs.size() == crcValues.size(), "crc vector count");
  for (size_t i = 0; i < crcInputs.size() && i < crcValues.size(); i++) {
    uint32_t got = crc32((const uint8_t*)crcInputs[i].data(),
                         crcInputs[i].size());
    CHECK(got == (uint32_t)crcValues[i], "crc32 vector");
  }
  CHECK(crc32((const uint8_t*)"123456789", 9) == 0xCBF43926u,
        "crc32 check value");

  // Frame vectors.
  auto types = jsonNumbers(vectors, "type");
  auto messageIds = jsonNumbers(vectors, "messageId");
  auto seqs = jsonNumbers(vectors, "seq");
  auto totals = jsonNumbers(vectors, "total");
  auto payloads = jsonStrings(vectors, "payloadHex");
  auto frames = jsonStrings(vectors, "frameHex");
  CHECK(frames.size() == 5, "frame vector count");
  for (size_t i = 0; i < frames.size(); i++) {
    auto payload = fromHex(payloads[i]);
    auto encoded = encodeFrame((uint8_t)types[i],
                               (uint32_t)messageIds[i],
                               payload.data(), payload.size(),
                               (uint16_t)seqs[i], (uint16_t)totals[i]);
    CHECK(toHex(encoded) == frames[i], "encodeFrame vector");
    auto raw = fromHex(frames[i]);
    auto decoded = decodeFrame(raw.data(), raw.size());
    CHECK(decoded.ok, "decodeFrame vector ok");
    CHECK(decoded.frame.messageId == (uint32_t)messageIds[i],
          "decodeFrame messageId");
    CHECK(decoded.frame.payload == payload, "decodeFrame payload");
  }

  // Corrupt frame rejected.
  auto raw = fromHex(frames[0]);
  raw[14] ^= 1;
  CHECK(!decodeFrame(raw.data(), raw.size()).ok, "bad CRC rejected");

  // Chunk + reassemble at 20-byte frames, shuffled.
  std::string text;
  for (int i = 0; i < 200; i++) text += "plane ";
  auto chunks = chunkMessage(CHAT, 77, (const uint8_t*)text.data(),
                             text.size(), 20);
  CHECK(chunks.size() > 10, "chunked into many frames");
  for (auto& f : chunks) CHECK(f.size() <= 20, "frame size cap");
  Reassembler reassembler;
  Reassembler::Result result;
  for (size_t i = chunks.size(); i-- > 0;) {
    auto decoded = decodeFrame(chunks[i].data(), chunks[i].size());
    CHECK(decoded.ok, "chunk decodes");
    result = reassembler.push(decoded.frame);
  }
  CHECK(result.status == Reassembler::Result::COMPLETE, "reassembled");
  CHECK(std::string(result.payload.begin(), result.payload.end()) == text,
        "reassembled payload matches");
  // Duplicate after completion.
  auto first = decodeFrame(chunks[0].data(), chunks[0].size());
  CHECK(reassembler.push(first.frame).status ==
            Reassembler::Result::DUPLICATE,
        "duplicate detected");

  // Private gate cooldown logic.
  PrivateGateState gate;
  for (int i = 0; i < PRIVATE_MAX_ATTEMPTS; i++) {
    CHECK(!gate.recordAttempt(false, 1000), "wrong key rejected");
  }
  CHECK(gate.coolingDown(2000), "cooldown after max attempts");
  CHECK(!gate.recordAttempt(true, 2000),
        "correct key rejected during cooldown");
  CHECK(gate.recordAttempt(true, 1000 + PRIVATE_COOLDOWN_MS + 1),
        "correct key accepted after cooldown");
  // New keys: 10 chars A-Za-z0-9, case-insensitive, normalised.
  CHECK(isValidPrivateKey("A7K9QX2M4P"), "new key valid");
  CHECK(isValidPrivateKey("a7k9qx2m4p"), "lowercase new key valid");
  CHECK(isAcceptedPrivateKey("a7K9qX2M4p"), "mixed-case accepted");
  CHECK(normalizePrivateKey("a7K9qX2M4p") == "A7K9QX2M4P",
        "new key normalised to uppercase");
  // Legacy 5-digit: accepted for existing keys, not a valid new key.
  CHECK(!isValidPrivateKey("12345"), "legacy is not a new key");
  CHECK(isLegacyPrivateKey("12345"), "legacy key recognised");
  CHECK(isAcceptedPrivateKey("12345"), "legacy key accepted");
  CHECK(normalizePrivateKey("12345") == "12345", "legacy unchanged");
  // Symbols, spaces, wrong lengths: neither.
  CHECK(!isAcceptedPrivateKey("A7K9QX2M4!"), "symbol key invalid");
  CHECK(!isAcceptedPrivateKey("A7K9 QX2M4"), "space key invalid");
  CHECK(!isAcceptedPrivateKey("A7K9QX2M4"), "short key invalid");
  CHECK(!isAcceptedPrivateKey("A7K9QX2M4PX"), "long key invalid");
  CHECK(!isAcceptedPrivateKey("1234"), "short legacy invalid");
  CHECK(normalizePrivateKey("A7K9QX2M4!").empty(),
        "invalid key normalises to empty");

  if (failures) {
    std::printf("%d failure(s)\n", failures);
    return 1;
  }
  std::printf("C++ host test ok (vectors + chunking + private gate)\n");
  return 0;
}
