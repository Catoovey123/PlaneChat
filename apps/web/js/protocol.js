// PlaneChat protocol v1 — reference JS codec. Spec: docs/PROTOCOL.md.
// Pure, no DOM/Bluetooth: framing, chunking, reassembly, envelopes,
// private-mode key gate. Mirrored in protocol.py and
// planechat_protocol.h; shared/test_vectors.json pins all three.

export const SERVICE_UUID = "706c616e-6563-4841-5400-000000000001";
export const INBOX_UUID = "706c616e-6563-4841-5400-000000000002";
export const OUTBOX_UUID = "706c616e-6563-4841-5400-000000000003";

export const MAGIC = 0x50;
export const VERSION = 1;
export const HEADER_BYTES = 12;
export const CRC_BYTES = 4;
export const MIN_FRAME_BYTES = 20;
export const MAX_FRAME_BYTES = 1024;
export const MAX_NEGOTIATED_FRAME = 512;
export const MAX_ENVELOPE_BYTES = 64 * 1024;
export const MAX_CHUNKS = 8192;
export const MAX_TEXT_CHARS = 4000;
export const MAX_HOPS = 4;

export const TYPE = Object.freeze({
  HELLO: 1, WELCOME: 2, CHAT: 3, ACK: 4, NACK: 5,
  PING: 6, PONG: 7, BYE: 8, AUTH: 9, AUTH_RESULT: 10, TYPING: 11,
});

// Hardware relays (ESP32 / Raspberry Pi, docs/PROTOCOL.md): both
// advertise this exact local name so pickers can filter for them,
// and hello with a hardware app id + relay peerId prefix. A hardware
// relay is infrastructure, not a person: clients never list or
// message it as a peer; people behind it arrive via its directory.
export const RELAY_DEVICE_NAME = "PlaneChat Relay";
export const HARDWARE_RELAY_APPS = Object.freeze([
  "planechat-esp32-relay", "planechat-pi-relay",
]);
export function isHardwareRelayPeer(peer) {
  if (!peer || typeof peer !== "object") return false;
  const id = String(peer.peerId || peer.id || "").replace(/^pc:/, "");
  // Name arm is pre-hello only (a person could choose that name).
  return HARDWARE_RELAY_APPS.includes(peer.app) ||
    /^(esp32|pi)-relay-/.test(id) ||
    (!peer.app && (peer.deviceName || peer.name) === RELAY_DEVICE_NAME &&
     (peer.relay === true || peer.identified !== true));
}
const TYPE_NAMES = Object.fromEntries(
  Object.entries(TYPE).map(([k, v]) => [v, k]));

export const ACK_STATUS = Object.freeze({
  OK: 0, MALFORMED: 1, STORED_AT_RELAY: 2, PRIVATE_REJECTED: 3,
});

const encoder = new TextEncoder();
const decoder = new TextDecoder("utf-8", { fatal: true });

export function clampFrameBytes(n) {
  if (!Number.isFinite(n)) return MIN_FRAME_BYTES;
  return Math.max(MIN_FRAME_BYTES,
    Math.min(MAX_NEGOTIATED_FRAME, Math.floor(n)));
}
export function chunkPayloadBytes(frameBytes) {
  return clampFrameBytes(frameBytes) - HEADER_BYTES - CRC_BYTES;
}

// CRC-32 IEEE (reflected). Check: "123456789" -> 0xCBF43926.
const CRC_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let n = 0; n < 256; n += 1) {
    let c = n;
    for (let k = 0; k < 8; k += 1) {
      c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    }
    table[n] = c >>> 0;
  }
  return table;
})();
export function crc32(bytes) {
  let crc = 0xffffffff;
  for (let i = 0; i < bytes.length; i += 1) {
    crc = CRC_TABLE[(crc ^ bytes[i]) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) >>> 0;
}

export function encodeFrame({ type, messageId, seq = 0, total = 1,
                              payload, relayed = false }) {
  if (!TYPE_NAMES[type]) throw new Error(`unknown frame type ${type}`);
  if (!Number.isInteger(messageId) || messageId <= 0 ||
      messageId > 0xffffffff) {
    throw new Error("messageId must be a non-zero uint32");
  }
  if (!Number.isInteger(total) || total < 1 || total > MAX_CHUNKS) {
    throw new Error("total chunk count out of range");
  }
  if (!Number.isInteger(seq) || seq < 0 || seq >= total) {
    throw new Error("seq out of range");
  }
  const body = payload instanceof Uint8Array ? payload : new Uint8Array(0);
  if (HEADER_BYTES + body.length + CRC_BYTES > MAX_FRAME_BYTES) {
    throw new Error("frame too large");
  }
  const frame = new Uint8Array(HEADER_BYTES + body.length + CRC_BYTES);
  const view = new DataView(frame.buffer);
  frame[0] = MAGIC;
  frame[1] = (VERSION << 4) | type;
  frame[2] = relayed ? 1 : 0;
  frame[3] = 0;
  view.setUint32(4, messageId, false);
  view.setUint16(8, seq, false);
  view.setUint16(10, total, false);
  frame.set(body, HEADER_BYTES);
  view.setUint32(HEADER_BYTES + body.length,
    crc32(frame.subarray(0, HEADER_BYTES + body.length)), false);
  return frame;
}

export function decodeFrame(input) {
  let bytes;
  if (input instanceof Uint8Array) bytes = input;
  else if (input instanceof ArrayBuffer) bytes = new Uint8Array(input);
  else if (ArrayBuffer.isView(input)) {
    bytes = new Uint8Array(input.buffer, input.byteOffset, input.byteLength);
  } else throw new Error("frame must be bytes");
  if (bytes.length < HEADER_BYTES + CRC_BYTES) {
    throw new Error("frame too short");
  }
  if (bytes.length > MAX_FRAME_BYTES) throw new Error("frame too large");
  if (bytes[0] !== MAGIC) throw new Error("bad magic");
  const version = bytes[1] >> 4;
  const type = bytes[1] & 0x0f;
  if (version !== VERSION) throw new Error(`bad version ${version}`);
  if (!TYPE_NAMES[type]) throw new Error(`unknown frame type ${type}`);
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const messageId = view.getUint32(4, false);
  const seq = view.getUint16(8, false);
  const total = view.getUint16(10, false);
  if (messageId === 0) throw new Error("messageId must be non-zero");
  if (total < 1 || total > MAX_CHUNKS || seq >= total) {
    throw new Error("chunk seq/total out of range");
  }
  const payloadEnd = bytes.length - CRC_BYTES;
  if (crc32(bytes.subarray(0, payloadEnd)) !==
      view.getUint32(payloadEnd, false)) {
    throw new Error("bad CRC");
  }
  return {
    type, typeName: TYPE_NAMES[type], messageId, seq, total,
    relayed: (bytes[2] & 1) === 1,
    payload: bytes.slice(HEADER_BYTES, payloadEnd),
  };
}

export function chunkMessage({ type, messageId, payload, frameBytes,
                               relayed = false }) {
  const per = chunkPayloadBytes(frameBytes);
  const total = Math.max(1, Math.ceil(payload.length / per));
  if (total > MAX_CHUNKS) throw new Error("envelope too large to chunk");
  const frames = [];
  for (let seq = 0; seq < total; seq += 1) {
    frames.push(encodeFrame({
      type, messageId, seq, total, relayed,
      payload: payload.subarray(seq * per, (seq + 1) * per),
    }));
  }
  return frames;
}

export function encodeEnvelope(obj) {
  return encoder.encode(JSON.stringify(obj));
}
export function decodeEnvelope(bytes) {
  const obj = JSON.parse(decoder.decode(bytes));
  if (!obj || typeof obj !== "object" || Array.isArray(obj)) {
    throw new Error("envelope must be a JSON object");
  }
  return obj;
}

const isShortString = (v, max) =>
  typeof v === "string" && v.length > 0 && v.length <= max;
export function isHex(v, len) {
  return typeof v === "string" && v.length === len &&
    /^[0-9a-fA-F]+$/.test(v);
}
export function sanitizePeerId(v) {
  if (typeof v !== "string") return null;
  const clean = v.replace(/[^A-Za-z0-9._-]/g, "").slice(0, 64);
  return clean.length >= 4 ? clean : null;
}
export function sanitizePrivateBlock(v) {
  if (!v || typeof v !== "object" || v.required !== true) return null;
  if (!isHex(v.salt, 32) || !isHex(v.challenge, 32)) return null;
  return { required: true, salt: v.salt.toLowerCase(),
           challenge: v.challenge.toLowerCase() };
}
function sanitizeDirectory(v) {
  if (!Array.isArray(v)) return [];
  const out = [];
  for (const entry of v.slice(0, 32)) {
    if (!entry || typeof entry !== "object") continue;
    const peerId = sanitizePeerId(entry.peerId);
    if (!peerId) continue;
    out.push({
      peerId,
      name: isShortString(entry.name, 64) ? entry.name : "PlaneChat peer",
      private: sanitizePrivateBlock(entry.private),
    });
  }
  return out;
}

export function validateHello(env) {
  if (!env || (env.kind !== "hello" && env.kind !== "welcome")) return null;
  const peerId = sanitizePeerId(env.peerId);
  if (!peerId) return null;
  return {
    peerId,
    name: isShortString(env.name, 64) ? env.name : "PlaneChat peer",
    app: isShortString(env.app, 64) ? env.app : "",
    maxFrame: clampFrameBytes(env.maxFrame),
    caps: Array.isArray(env.caps)
      ? env.caps.filter((c) => isShortString(c, 32)).slice(0, 16) : [],
    private: sanitizePrivateBlock(env.private),
    directory: sanitizeDirectory(env.directory),
  };
}

export function makeHello({ kind = "hello", peerId, name, maxFrame,
                            caps, app, private: priv, directory }) {
  const base = ["chat", "ack", "nack", "crc32"];
  const cleanPrivate = sanitizePrivateBlock(priv);
  const cleanDirectory = sanitizeDirectory(directory);
  const allCaps = [...new Set([...base,
    ...(Array.isArray(caps) ? caps.filter((c) => isShortString(c, 32)) : []),
    ...(cleanPrivate ? ["private"] : []),
    ...(cleanDirectory.length ? ["directory"] : []),
  ])].slice(0, 16);
  return {
    kind, v: 1, peerId,
    name: String(name || "PlaneChat").slice(0, 64),
    app: isShortString(app, 64) ? app : "planechat",
    maxFrame: clampFrameBytes(maxFrame),
    caps: allCaps,
    ...(cleanPrivate ? { private: cleanPrivate } : {}),
    ...(cleanDirectory.length ? { directory: cleanDirectory } : {}),
  };
}

export function validateChat(env) {
  if (!env || env.kind !== "chat") return null;
  if (!isShortString(env.id, 128)) return null;
  if (typeof env.text !== "string" || !env.text ||
      env.text.length > MAX_TEXT_CHARS) return null;
  const out = {
    id: env.id, text: env.text,
    ts: Number.isFinite(env.ts) ? env.ts : null,
    from: null, to: null, hops: 0,
    auth: isHex(env.auth, 64) ? env.auth.toLowerCase() : null,
  };
  if (env.from && typeof env.from === "object") {
    const peerId = sanitizePeerId(env.from.peerId);
    if (peerId) {
      out.from = {
        peerId,
        name: isShortString(env.from.name, 64)
          ? env.from.name : "PlaneChat peer",
      };
    }
  }
  if (env.to === "*") out.to = "*";
  else if (env.to != null) out.to = sanitizePeerId(env.to);
  if (Number.isInteger(env.hops) && env.hops > 0) {
    out.hops = Math.min(env.hops, 255);
  }
  return out;
}

export function makeChat({ id, text, ts, from, to, hops, auth }) {
  const env = { kind: "chat", v: 1, id, text, ts: ts ?? Date.now() };
  if (from && sanitizePeerId(from.peerId)) {
    env.from = {
      peerId: sanitizePeerId(from.peerId),
      name: String(from.name || "PlaneChat peer").slice(0, 64),
    };
  }
  if (to === "*") env.to = "*";
  else if (to && sanitizePeerId(to)) env.to = sanitizePeerId(to);
  if (Number.isInteger(hops) && hops > 0) env.hops = Math.min(hops, 255);
  if (isHex(auth, 64)) env.auth = auth.toLowerCase();
  return env;
}

export const encodeAckPayload = (status = 0) => new Uint8Array([status & 0xff]);
export function decodeAckPayload(payload) {
  return { status: payload && payload.length ? payload[0] : 0 };
}
export function encodeNackPayload(missingSeqs, maxSeqs = 200) {
  const cap = Number.isInteger(maxSeqs) && maxSeqs > 0 ? maxSeqs : 200;
  const seqs = [...missingSeqs].slice(0, cap);
  const out = new Uint8Array(seqs.length * 2);
  const view = new DataView(out.buffer);
  seqs.forEach((s, i) => view.setUint16(i * 2, s, false));
  return out;
}
export function decodeNackPayload(payload) {
  if (!payload || payload.length % 2 !== 0) return [];
  const view = new DataView(
    payload.buffer, payload.byteOffset, payload.byteLength);
  const seqs = [];
  for (let i = 0; i < payload.length / 2; i += 1) {
    seqs.push(view.getUint16(i * 2, false));
  }
  return seqs;
}

// Reassembly: one instance per connection/direction.
// push(frame) -> {status:"pending"|"complete"|"duplicate"|"dropped", ...}
export function createReassembler({
  maxEnvelopeBytes = MAX_ENVELOPE_BYTES,
  ttlMs = 30000,
  rememberCompleted = 256,
  maxPartials = 32,
  now = () => Date.now(),
} = {}) {
  const partials = new Map();
  const completed = [];
  const completedSet = new Set();
  function prune() {
    const t = now();
    for (const [id, p] of partials) {
      if (t - p.startedAt > ttlMs) partials.delete(id);
    }
  }
  return {
    reset() { partials.clear(); },
    push(frame) {
      prune();
      const { messageId, seq, total, type } = frame;
      if (completedSet.has(messageId)) {
        return { status: "duplicate", messageId };
      }
      let p = partials.get(messageId);
      if (!p) {
        if (partials.size >= maxPartials) {
          return { status: "dropped", messageId,
                   reason: "too many partial messages" };
        }
        p = { type, total, chunks: new Map(), bytes: 0,
              startedAt: now(), sawLast: false };
        partials.set(messageId, p);
      }
      if (p.total !== total || p.type !== type) {
        partials.delete(messageId);
        return { status: "dropped", messageId,
                 reason: "inconsistent chunk header" };
      }
      if (seq === total - 1) p.sawLast = true;
      if (!p.chunks.has(seq)) {
        p.bytes += frame.payload.length;
        if (p.bytes > maxEnvelopeBytes) {
          partials.delete(messageId);
          return { status: "dropped", messageId,
                   reason: "envelope too large" };
        }
        p.chunks.set(seq, frame.payload);
      }
      if (p.chunks.size < total) {
        const missing = [];
        for (let i = 0; i < total; i += 1) {
          if (!p.chunks.has(i)) missing.push(i);
        }
        return { status: "pending", messageId,
                 received: p.chunks.size, total, missing,
                 sawLast: p.sawLast };
      }
      const payload = new Uint8Array(p.bytes);
      let offset = 0;
      for (let i = 0; i < total; i += 1) {
        payload.set(p.chunks.get(i), offset);
        offset += p.chunks.get(i).length;
      }
      partials.delete(messageId);
      completed.push(messageId);
      completedSet.add(messageId);
      while (completed.length > rememberCompleted) {
        completedSet.delete(completed.shift());
      }
      return { status: "complete", messageId, type, payload };
    },
  };
}

export function shortHash(str) {
  let h = 0x811c9dc5;
  for (const ch of String(str || "")) {
    h ^= ch.codePointAt(0);
    h = Math.imul(h, 0x01000193) >>> 0;
  }
  return h.toString(36);
}

// ---- Private mode: 10-character key gate (see PROTOCOL.md) ----
// New keys: exactly 10 chars [A-Za-z0-9], case-insensitive,
// normalised to uppercase before PBKDF2/storage/share/display.
// Legacy exactly-5-digit keys are accepted only for an existing
// peer/relay key: entering/verifying it, parsing share/bare codes,
// deriving a verifier, or loading stored state. They are never a
// valid newly set/rotated own key: isValidPrivateKey is new-only.
// No symbols or spaces. Convenience gate, NOT strong crypto.
export const PRIVATE_PBKDF2_ITERATIONS = 60000;
export const PRIVATE_MAX_ATTEMPTS = 5;
export const PRIVATE_COOLDOWN_MS = 60000;

const keyMatches = (key, re) => typeof key === "string" && re.test(key);
export const isValidPrivateKey = (key) =>
  keyMatches(key, /^[A-Za-z0-9]{10}$/);
export const isLegacyPrivateKey = (key) => keyMatches(key, /^[0-9]{5}$/);
export const isAcceptedPrivateKey = (key) =>
  isValidPrivateKey(key) || isLegacyPrivateKey(key);
export const normalizePrivateKey = (key) =>
  isAcceptedPrivateKey(key) ? key.toUpperCase() : null;
export function generatePrivateKey(randomBytes) {
  // Unbiased over A-Z0-9: reject bytes >= 252 (= 7 * 36) pre-mod.
  let out = "";
  while (out.length < 10) {
    const need = 10 - out.length;
    const bytes = randomBytes ? randomBytes(need)
      : globalThis.crypto.getRandomValues(new Uint8Array(need));
    if (!bytes?.length) throw new Error("no randomness");
    for (const b of bytes) {
      if (b < 252 && out.length < 10) {
        out += "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"[b % 36];
      }
    }
  }
  return out;
}
export function randomHex(byteCount = 16) {
  const bytes = globalThis.crypto.getRandomValues(new Uint8Array(byteCount));
  return [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
}
const hexToBytes = (hex) =>
  Uint8Array.from(hex.match(/../g).map((h) => parseInt(h, 16)));
const bytesToHex = (bytes) =>
  [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");
function subtle() {
  if (!globalThis.crypto?.subtle) {
    throw new Error("WebCrypto unavailable");
  }
  return globalThis.crypto.subtle;
}

export async function derivePrivateVerifier(
    key, saltHex, iterations = PRIVATE_PBKDF2_ITERATIONS) {
  const normalized = normalizePrivateKey(key);
  if (!normalized) {
    throw new Error("invalid private key");
  }
  if (!isHex(saltHex, 32)) throw new Error("salt must be 32 hex chars");
  const base = await subtle().importKey(
    "raw", encoder.encode(normalized), "PBKDF2", false, ["deriveBits"]);
  const bits = await subtle().deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt: hexToBytes(saltHex),
      iterations }, base, 256);
  return bytesToHex(new Uint8Array(bits));
}
export async function privateProofFromVerifier(verifier, challenge, context) {
  const data = encoder.encode(
    `planechat-private-v1:${verifier}:${challenge}:${context}`);
  return bytesToHex(new Uint8Array(await subtle().digest("SHA-256", data)));
}
export async function privateProof(key, saltHex, challenge, context,
                                   iterations = PRIVATE_PBKDF2_ITERATIONS) {
  const verifier = await derivePrivateVerifier(key, saltHex, iterations);
  return privateProofFromVerifier(verifier, challenge, context);
}
export function timingSafeEqualHex(a, b) {
  if (!isHex(a, 64) || !isHex(b, 64)) return false;
  let diff = 0;
  for (let i = 0; i < 64; i += 1) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
export async function verifyPrivateProof(verifier, challenge, context, proof) {
  if (!isHex(proof, 64)) return false;
  const expected = await privateProofFromVerifier(verifier, challenge, context);
  return timingSafeEqualHex(expected, proof.toLowerCase());
}

export function createPrivateGate({
  verifier, salt, challenge,
  maxAttempts = PRIVATE_MAX_ATTEMPTS,
  cooldownMs = PRIVATE_COOLDOWN_MS,
  now = () => Date.now(),
} = {}) {
  let current = { verifier, salt, challenge };
  let failures = 0;
  let cooldownUntil = 0;
  return {
    helloBlock() {
      return { required: true, salt: current.salt,
               challenge: current.challenge };
    },
    state() {
      const t = now();
      return { failures, maxAttempts, cooldownUntil,
               coolingDown: t < cooldownUntil,
               retryAfterMs: Math.max(0, cooldownUntil - t) };
    },
    async attempt(proof, context) {
      const t = now();
      if (t < cooldownUntil) {
        return { ok: false, reason: "cooldown",
                 retryAfterMs: cooldownUntil - t };
      }
      const ok = await verifyPrivateProof(
        current.verifier, current.challenge, context, proof);
      if (ok) { failures = 0; return { ok: true }; }
      failures += 1;
      if (failures >= maxAttempts) {
        cooldownUntil = t + cooldownMs;
        failures = 0;
        return { ok: false, reason: "cooldown", retryAfterMs: cooldownMs };
      }
      return { ok: false, reason: "wrong-key",
               attemptsLeft: maxAttempts - failures };
    },
    rotate({ verifier: v, salt: s, challenge: c }) {
      current = { verifier: v, salt: s, challenge: c };
      failures = 0;
      cooldownUntil = 0;
    },
  };
}

export function formatShareCode(peerId, key) {
  // May format an existing legacy key; new keys are canonicalised.
  if (!sanitizePeerId(peerId) || !isAcceptedPrivateKey(key)) return null;
  return `PLANECHAT1:${peerId}:${normalizePrivateKey(key)}`;
}
export function parseShareCode(text) {
  if (typeof text !== "string") return null;
  const trimmed = text.trim();
  const m = trimmed.match(
    /^PLANECHAT1:([A-Za-z0-9._-]{4,64}):([A-Za-z0-9]{10}|[0-9]{5})$/i);
  if (m) return { peerId: m[1], key: normalizePrivateKey(m[2]) };
  if (isAcceptedPrivateKey(trimmed)) {
    return { peerId: null, key: normalizePrivateKey(trimmed) };
  }
  return null;
}
