import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as P from "../shared/protocol.js";
import * as WebP from "../apps/web/js/protocol.js";

const root = new URL("..", import.meta.url).pathname;
const vectors = JSON.parse(readFileSync(root + "shared/test_vectors.json", "utf8"));

test("shared and web protocol copies are identical", () => {
  assert.equal(readFileSync(root + "shared/protocol.js", "utf8"),
               readFileSync(root + "apps/web/js/protocol.js", "utf8"));
  assert.equal(P.SERVICE_UUID, WebP.SERVICE_UUID);
});

test("crc32 + frame vectors", () => {
  const enc = new TextEncoder();
  for (const v of vectors.crc32) {
    assert.equal(P.crc32(enc.encode(v.input)), v.crc, v.input);
  }
  for (const v of vectors.frames) {
    const payload = Uint8Array.from(Buffer.from(v.payloadHex, "hex"));
    const frame = P.encodeFrame({ type: v.type, messageId: v.messageId,
      seq: v.seq, total: v.total, payload });
    assert.equal(Buffer.from(frame).toString("hex"), v.frameHex);
    const d = P.decodeFrame(Uint8Array.from(Buffer.from(v.frameHex, "hex")));
    assert.equal(d.messageId, v.messageId);
    assert.deepEqual([...d.payload], [...payload]);
  }
});

test("bad frames rejected", () => {
  const frame = P.encodeFrame({ type: P.TYPE.CHAT, messageId: 9,
    payload: new TextEncoder().encode("hi") });
  for (const i of [0, 1, 5, 12, frame.length - 1]) {
    const bad = new Uint8Array(frame);
    bad[i] ^= 1;
    assert.throws(() => P.decodeFrame(bad));
  }
  assert.throws(() => P.encodeFrame({ type: 99, messageId: 1 }));
  assert.throws(() => P.encodeFrame({ type: P.TYPE.CHAT, messageId: 0 }));
});

test("chunk + reassemble shuffled, duplicate, missing", () => {
  const payload = new TextEncoder().encode("héllo 🌍 ".repeat(300));
  for (const frameBytes of [20, 64, 182, 512]) {
    const frames = P.chunkMessage({ type: P.TYPE.CHAT, messageId: 7,
      payload, frameBytes });
    assert.ok(frames.every((f) => f.length <= frameBytes));
    const r = P.createReassembler();
    let result;
    for (const f of [...frames].reverse()) {
      result = r.push(P.decodeFrame(f));
    }
    assert.equal(result.status, "complete");
    assert.deepEqual([...result.payload], [...payload]);
    assert.equal(r.push(P.decodeFrame(frames[0])).status, "duplicate");
  }
  const frames = P.chunkMessage({ type: P.TYPE.CHAT, messageId: 8,
    payload, frameBytes: 20 });
  const r = P.createReassembler();
  const partial = r.push(P.decodeFrame(frames[frames.length - 1]));
  assert.equal(partial.status, "pending");
  assert.equal(partial.sawLast, true);
  assert.ok(partial.missing.includes(0));
});

test("hello/chat validation + directory + private block", () => {
  const hello = P.makeHello({
    kind: "welcome", peerId: "relay-phone-1", name: "Pi",
    maxFrame: 182, caps: ["relay"],
    private: { required: true, salt: "a".repeat(32),
               challenge: "b".repeat(32) },
    directory: [{ peerId: "phone-1", name: "Caspar",
                  private: { required: true, salt: "c".repeat(32),
                             challenge: "d".repeat(32) } },
                { peerId: "x", name: "bad" }],
  });
  const v = P.validateHello(hello);
  assert.equal(v.peerId, "relay-phone-1");
  assert.ok(v.caps.includes("relay") && v.caps.includes("private"));
  assert.equal(v.directory.length, 1);
  assert.equal(v.directory[0].private.salt, "c".repeat(32));
  assert.equal(P.validateHello({ kind: "hello", peerId: "x" }), null);
  assert.equal(P.validateHello({ kind: "nope", peerId: "peer-1" }), null);

  const chat = P.makeChat({ id: "m1", text: "hi", ts: 1,
    from: { peerId: "phone-1", name: "Caspar" }, to: "phone-2",
    hops: 1, auth: "e".repeat(64) });
  const vc = P.validateChat(chat);
  assert.equal(vc.to, "phone-2");
  assert.equal(vc.auth, "e".repeat(64));
  assert.equal(P.validateChat({ kind: "chat", id: "m", text: "" }), null);
  assert.equal(P.validateChat(
    { kind: "chat", id: "m", text: "x".repeat(4001) }), null);
});

test("private vectors + proof + gate cooldown + rotation", async () => {
  const v = vectors.private;
  assert.equal(v.key, "A7K9QX2M4P");
  const verifier = await P.derivePrivateVerifier(v.key, v.salt, v.iterations);
  assert.equal(verifier, v.verifier);
  // Case-insensitive: mixed case derives the uppercase verifier.
  assert.equal(await P.derivePrivateVerifier(
    "a7k9Qx2m4p", v.salt, v.iterations), v.verifier);
  // Legacy 5-digit keys still derive (peer/relay old key).
  assert.equal(await P.derivePrivateVerifier("12345", v.salt, v.iterations),
    "457378f7901e786a79a3400134607256015cb6e23dbc721ef6296df91467f64d");
  // Symbols/spaces/wrong lengths never derive.
  for (const bad of ["A7K9QX2M4!", "A7K9 QX2M4", "A7K9QX2M4",
                     "A7K9QX2M4PX", "1234", "123456", "", null]) {
    await assert.rejects(
      P.derivePrivateVerifier(bad, v.salt, 1), /invalid private key/);
  }
  assert.equal(await P.privateProofFromVerifier(
    verifier, v.challenge, v.context), v.proof);
  assert.ok(await P.verifyPrivateProof(verifier, v.challenge, v.context, v.proof));
  assert.ok(!await P.verifyPrivateProof(verifier, v.challenge, v.context, "0".repeat(64)));

  let t = 1000;
  const gate = P.createPrivateGate({
    verifier, salt: v.salt, challenge: v.challenge, now: () => t });
  assert.equal(gate.helloBlock().salt, v.salt);
  for (let i = 0; i < P.PRIVATE_MAX_ATTEMPTS; i++) {
    const res = await gate.attempt("0".repeat(64), v.context);
    assert.equal(res.ok, false);
  }
  assert.equal((await gate.attempt(v.proof, v.context)).reason, "cooldown");
  t += P.PRIVATE_COOLDOWN_MS + 1;
  assert.ok((await gate.attempt(v.proof, v.context)).ok);
  // Rotation: old proof dies.
  const salt2 = "11".repeat(16);
  const verifier2 = await P.derivePrivateVerifier("Z9Y8X7W6V5", salt2);
  gate.rotate({ verifier: verifier2, salt: salt2,
                challenge: "22".repeat(16) });
  assert.equal((await gate.attempt(v.proof, v.context)).ok, false);
});

test("private key formats: new, legacy, symbols, generate", () => {
  // New: exactly 10 chars A-Za-z0-9, case-insensitive.
  for (const k of ["A7K9QX2M4P", "a7k9qx2m4p", "a7K9qX2M4p",
                   "0123456789", "ABCDEFGHIJ"]) {
    assert.ok(P.isValidPrivateKey(k), k);
    assert.ok(P.isAcceptedPrivateKey(k), k);
    assert.equal(P.isLegacyPrivateKey(k), false, k);
    assert.equal(P.normalizePrivateKey(k), k.toUpperCase(), k);
  }
  // Legacy: exactly 5 digits — accepted, but never a valid new key.
  assert.ok(P.isLegacyPrivateKey("12345"));
  assert.ok(P.isAcceptedPrivateKey("12345"));
  assert.equal(P.isValidPrivateKey("12345"), false);
  assert.equal(P.normalizePrivateKey("12345"), "12345");
  // Symbols, spaces and wrong lengths are neither.
  for (const k of ["A7K9QX2M4!", "A7K9-QX2M4", "A7K9 QX2M4",
                   " A7K9QX2M4P", "A7K9QX2M4P ", "A7K9QX2M4",
                   "A7K9QX2M4PX", "1234", "123456", "1234a", "", null,
                   undefined, 12345]) {
    assert.equal(P.isValidPrivateKey(k), false, String(k));
    assert.equal(P.isAcceptedPrivateKey(k), false, String(k));
    assert.equal(P.normalizePrivateKey(k), null, String(k));
  }
  // Generated: 10 chars from A-Z0-9 only.
  for (let i = 0; i < 200; i++) {
    assert.match(P.generatePrivateKey(), /^[A-Z0-9]{10}$/);
  }
  // Unbiased rejection sampling: bytes >= 252 are skipped, not modded.
  const batches = [new Uint8Array([252, 255, 0, 35])];
  const key = P.generatePrivateKey(
    (n) => batches.shift() || new Uint8Array(n));
  assert.equal(key, "A9" + "A".repeat(8));
});

test("share codes", () => {
  // New keys canonicalise to uppercase in share/bare codes.
  assert.equal(P.formatShareCode("phone-1", "a7k9qx2m4p"),
               "PLANECHAT1:phone-1:A7K9QX2M4P");
  assert.deepEqual(P.parseShareCode("PLANECHAT1:phone-1:a7K9qX2M4p"),
                   { peerId: "phone-1", key: "A7K9QX2M4P" });
  assert.deepEqual(P.parseShareCode("a7k9qx2m4p"),
                   { peerId: null, key: "A7K9QX2M4P" });
  // Existing legacy keys may still be formatted/parsed.
  assert.equal(P.formatShareCode("phone-1", "12345"),
               "PLANECHAT1:phone-1:12345");
  assert.deepEqual(P.parseShareCode("PLANECHAT1:phone-1:12345"),
                   { peerId: "phone-1", key: "12345" });
  assert.deepEqual(P.parseShareCode("12345"),
                   { peerId: null, key: "12345" });
  assert.equal(P.parseShareCode("nope"), null);
  assert.equal(P.parseShareCode("PLANECHAT1:phone-1:A7K9QX2M4!"), null);
  assert.equal(P.parseShareCode("A7K9 QX2M4"), null);
  assert.equal(P.formatShareCode("phone-1", "123"), null);
  assert.equal(P.formatShareCode("phone-1", "A7K9QX2M4!"), null);
});
