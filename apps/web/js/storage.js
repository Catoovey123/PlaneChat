// PlaneChat encrypted on-device storage + offline queue.
//
// State (identity, chats, drafts, queue, known peers, private mode,
// shared peer keys) is AES-256-GCM encrypted with a per-device key
// (non-extractable in IndexedDB where possible) before it touches
// localStorage. Only ciphertext is persisted. If WebCrypto is
// unavailable we refuse to persist rather than store plaintext.

import { normalizePrivateKey } from "./protocol.js";

export const STORAGE_KEY = "planechat-state-v1";
const DB_NAME = "planechat-keys";
const KEY_ID = "device-key-v1";
const AAD = "planechat-state-v1";
export const MAX_PEERS = 50;
export const MAX_MESSAGES_PER_PEER = 500;
export const MAX_QUEUE = 500;
// "handoff" = photo/video handed to AirDrop/Shortcut/share sheet.
// It is never queued or sent over Bluetooth and never "delivered":
// PlaneChat cannot confirm the other device accepted it.
const STATUSES = ["queued", "sending", "sent", "delivered", "handoff"];

export function emptyState() {
  return {
    v: 1, identity: null, messages: {}, drafts: {}, queue: [],
    peers: [], privateMode: null, peerKeys: {},
    prefs: { theme: "system", haptics: true },
  };
}

const isId = (v) => typeof v === "string" && v.length > 0 && v.length <= 128;
const isText = (v) => typeof v === "string" && v.length <= 4000;

export function sanitizeState(raw) {
  const out = emptyState();
  if (!raw || typeof raw !== "object") return out;
  if (raw.identity && isId(raw.identity.peerId)) {
    out.identity = {
      peerId: raw.identity.peerId,
      name: typeof raw.identity.name === "string" && raw.identity.name
        ? raw.identity.name.slice(0, 64) : "PlaneChat user",
      // Avatar colour + whether the first-open profile sheet was saved.
      ...(/^#[0-9a-f]{6}$/i.test(raw.identity.color || "")
        ? { color: raw.identity.color.toLowerCase() } : {}),
      ...(raw.identity.setup === true ? { setup: true } : {}),
    };
  }
  if (raw.messages && typeof raw.messages === "object") {
    for (const [peerId, msgs] of
         Object.entries(raw.messages).slice(0, MAX_PEERS)) {
      if (!isId(peerId) || !Array.isArray(msgs)) continue;
      out.messages[peerId] = msgs
        .filter((m) => m && isId(m.id) &&
          (m.dir === "in" || m.dir === "out") && isText(m.text) && m.text)
        .slice(-MAX_MESSAGES_PER_PEER)
        .map((m) => ({
          id: m.id, dir: m.dir, text: m.text,
          status: STATUSES.includes(m.status) ? m.status : "delivered",
          via: typeof m.via === "string" ? m.via.slice(0, 64) : null,
          ...(m.storedAtRelay === true ? { storedAtRelay: true } : {}),
          // Photo/video AirDrop handoff placeholder metadata. The
          // file itself is never stored in PlaneChat state.
          ...(m.kind === "media-handoff" ? { kind: "media-handoff" } : {}),
          ...(m.media && typeof m.media === "object" &&
              ["photo", "video", "file"].includes(m.media.kind)
            ? { media: {
                kind: m.media.kind,
                name: typeof m.media.name === "string"
                  ? m.media.name.slice(0, 120) : "",
                type: typeof m.media.type === "string"
                  ? m.media.type.slice(0, 64) : "",
                size: Number.isFinite(m.media.size) && m.media.size >= 0
                  ? Math.floor(m.media.size) : 0,
                handoff: ["shortcut", "share"].includes(m.media.handoff)
                  ? m.media.handoff : "share",
              } } : {}),
          time: typeof m.time === "string" ? m.time.slice(0, 32) : "",
          ...(Number.isFinite(m.ts) && m.ts > 0 ? { ts: m.ts } : {}),
          ...(Number.isFinite(m.readAt) && m.readAt > 0
            ? { readAt: m.readAt } : {}),
        }));
    }
  }
  if (raw.drafts && typeof raw.drafts === "object") {
    for (const [peerId, draft] of
         Object.entries(raw.drafts).slice(0, MAX_PEERS)) {
      if (isId(peerId) && isText(draft) && draft) out.drafts[peerId] = draft;
    }
  }
  if (Array.isArray(raw.queue)) {
    const seen = new Set();
    for (const e of raw.queue) {
      if (out.queue.length >= MAX_QUEUE) break;
      if (!e || !isId(e.qid) || !isId(e.peerId) || !isId(e.msgId) ||
          !isText(e.text) || !e.text || seen.has(e.qid)) continue;
      seen.add(e.qid);
      const clean = { qid: e.qid, peerId: e.peerId,
                      msgId: e.msgId, text: e.text };
      if (Number.isFinite(e.attempts)) {
        clean.attempts = Math.max(0, Math.floor(e.attempts));
      }
      if (Number.isFinite(e.nextAttemptAt)) {
        clean.nextAttemptAt = e.nextAttemptAt;
      }
      out.queue.push(clean);
    }
  }
  if (Array.isArray(raw.peers)) {
    const seen = new Set();
    for (const p of raw.peers) {
      if (out.peers.length >= MAX_PEERS) break;
      if (!p || !isId(p.id) || seen.has(p.id)) continue;
      seen.add(p.id);
      out.peers.push({
        id: p.id,
        name: typeof p.name === "string" && p.name
          ? p.name.slice(0, 64) : "PlaneChat peer",
        deviceName: typeof p.deviceName === "string"
          ? p.deviceName.slice(0, 64) : "",
        identified: p.identified === true,
        relay: p.relay === true,
        ...(typeof p.app === "string" && p.app
          ? { app: p.app.slice(0, 64) } : {}),
        ...(p.viaRelay === true ? { viaRelay: true } : {}),
        ...(/^#[0-9a-f]{6}$/i.test(p.color || "")
          ? { color: p.color.toLowerCase() } : {}),
        ...(Number.isFinite(p.rssi) ? { rssi: p.rssi } : {}),
        ...(Number.isFinite(p.distanceM) && p.distanceM >= 0
          ? { distanceM: p.distanceM } : {}),
        ...(p.private && /^[0-9a-f]{32}$/.test(p.private.salt || "") &&
            /^[0-9a-f]{32}$/.test(p.private.challenge || "")
          ? { private: { salt: p.private.salt,
                         challenge: p.private.challenge } } : {}),
        lastSeen: Number.isFinite(p.lastSeen) ? p.lastSeen : 0,
        ...(Number.isFinite(p.unread) && p.unread > 0
          ? { unread: Math.min(999, Math.floor(p.unread)) } : {}),
        ...(p.muted === true ? { muted: true } : {}),
      });
    }
  }
  // Stored keys: keep an existing legacy 5-digit own/peer key,
  // normalise a new 10-char key to uppercase, drop anything else.
  const pm = raw.privateMode;
  const pmKey = pm ? normalizePrivateKey(pm.key) : null;
  if (pm && pmKey &&
      /^[0-9a-f]{32}$/.test(pm.salt || "") &&
      /^[0-9a-f]{64}$/.test(pm.verifier || "") &&
      /^[0-9a-f]{32}$/.test(pm.challenge || "")) {
    out.privateMode = {
      enabled: pm.enabled === true, key: pmKey, salt: pm.salt,
      verifier: pm.verifier, challenge: pm.challenge,
    };
  }
  if (raw.peerKeys && typeof raw.peerKeys === "object") {
    for (const [peerId, key] of
         Object.entries(raw.peerKeys).slice(0, MAX_PEERS)) {
      const cleanKey = normalizePrivateKey(key);
      if (isId(peerId) && cleanKey) out.peerKeys[peerId] = cleanKey;
    }
  }
  // UI prefs: theme system/light/dark, haptics on unless disabled.
  const prefs = (raw.prefs && typeof raw.prefs === "object")
    ? raw.prefs : {};
  out.prefs = {
    theme: ["system", "light", "dark"].includes(prefs.theme)
      ? prefs.theme : "system",
    haptics: prefs.haptics !== false,
  };
  return out;
}

// Reload-mid-send recovery: queued/sending messages end up queued
// exactly once; stale queue entries are dropped.
export function reconcileState(state) {
  const byKey = new Map();
  for (const [peerId, msgs] of Object.entries(state.messages || {})) {
    for (const m of msgs) byKey.set(`${peerId}\0${m.id}`, m);
  }
  const queue = [];
  const queued = new Set();
  for (const e of state.queue || []) {
    const msg = byKey.get(`${e.peerId}\0${e.msgId}`);
    if (!msg || msg.dir !== "out" || msg.status === "sent" ||
        msg.status === "delivered" || queued.has(e.msgId)) continue;
    msg.status = "queued";
    queued.add(e.msgId);
    queue.push(e);
  }
  for (const [peerId, msgs] of Object.entries(state.messages || {})) {
    for (const m of msgs) {
      if (m.dir === "out" &&
          (m.status === "queued" || m.status === "sending") &&
          !queued.has(m.id)) {
        m.status = "queued";
        queued.add(m.id);
        queue.push({ qid: m.id, peerId, msgId: m.id, text: m.text });
      }
    }
  }
  state.queue = queue;
  return state;
}

export function makeId(prefix = "id") {
  const bytes = globalThis.crypto?.getRandomValues
    ? globalThis.crypto.getRandomValues(new Uint8Array(6))
    : Uint8Array.from({ length: 6 }, () => Math.floor(Math.random() * 256));
  const rand = [...bytes].map((b) => b.toString(36).padStart(2, "0")).join("");
  return `${prefix}-${Date.now().toString(36)}${rand}`.slice(0, 64);
}

// FIFO queue with exponential backoff (1s doubling, 60s cap).
export function backoffDelayMs(attempts) {
  return Math.min(60000, 1000 * 2 ** Math.max(0, attempts - 1));
}
export function createQueue(initial = [], { now = () => Date.now() } = {}) {
  let entries = sanitizeState({ queue: initial }).queue;
  let flushing = false;
  return {
    list: () => entries.map((e) => ({ ...e })),
    size: () => entries.length,
    has: (qid) => entries.some((e) => e.qid === qid),
    enqueue(entry) {
      if (entries.some((e) => e.qid === entry.qid)) return true;
      if (entries.length >= MAX_QUEUE) return false;
      entries.push({ attempts: 0, ...entry });
      return true;
    },
    remove(qid) { entries = entries.filter((e) => e.qid !== qid); },
    remapPeer(oldId, newId) {
      for (const e of entries) if (e.peerId === oldId) e.peerId = newId;
    },
    nextRetryAt() {
      const times = entries.map((e) => e.nextAttemptAt || 0)
        .filter((t) => t > now());
      return times.length ? Math.min(...times) : null;
    },
    isFlushing: () => flushing,
    async flush(send, canSend, { force = false } = {}) {
      if (flushing) return { sent: [] };
      flushing = true;
      const sent = [];
      try {
        for (const entry of [...entries]) {
          if (!entries.includes(entry)) continue;
          if (!canSend(entry)) continue;
          if (!force && entry.nextAttemptAt &&
              entry.nextAttemptAt > now()) continue;
          const ok = await send(entry);
          if (ok) {
            entries = entries.filter((e) => e !== entry);
            sent.push(entry.qid);
          } else {
            entry.attempts = (entry.attempts || 0) + 1;
            entry.nextAttemptAt = now() + backoffDelayMs(entry.attempts);
          }
        }
      } finally { flushing = false; }
      return { sent };
    },
  };
}

const TRANSITIONS = {
  queued: ["sending"],
  sending: ["queued", "sent", "delivered"],
  sent: ["delivered"],
  delivered: [],
};
export function transition(msg, next) {
  if (msg.status === next) return msg;
  if (!(TRANSITIONS[msg.status] || []).includes(next)) {
    throw new Error(`bad receipt transition ${msg.status} -> ${next}`);
  }
  msg.status = next;
  return msg;
}

// ---- Device crypto ---------------------------------------------------

const b64 = (bytes) => btoa(String.fromCharCode(...bytes));
const unb64 = (text) =>
  Uint8Array.from(atob(text), (c) => c.charCodeAt(0));

function idbGet(key) {
  return new Promise((resolve) => {
    try {
      const req = indexedDB.open(DB_NAME, 1);
      req.onupgradeneeded = () => req.result.createObjectStore("keys");
      req.onerror = () => resolve(null);
      req.onsuccess = () => {
        const tx = req.result.transaction("keys", "readonly");
        const get = tx.objectStore("keys").get(key);
        get.onsuccess = () => resolve(get.result || null);
        get.onerror = () => resolve(null);
      };
    } catch { resolve(null); }
  });
}
function idbPut(key, value) {
  return new Promise((resolve) => {
    try {
      const req = indexedDB.open(DB_NAME, 1);
      req.onupgradeneeded = () => req.result.createObjectStore("keys");
      req.onerror = () => resolve(false);
      req.onsuccess = () => {
        const tx = req.result.transaction("keys", "readwrite");
        tx.objectStore("keys").put(value, key);
        tx.oncomplete = () => resolve(true);
        tx.onerror = () => resolve(false);
      };
    } catch { resolve(false); }
  });
}
function idbDelete(key) {
  return new Promise((resolve) => {
    try {
      const req = indexedDB.open(DB_NAME, 1);
      req.onerror = () => resolve(false);
      req.onsuccess = () => {
        const tx = req.result.transaction("keys", "readwrite");
        tx.objectStore("keys").delete(key);
        tx.oncomplete = () => resolve(true);
        tx.onerror = () => resolve(false);
      };
    } catch { resolve(false); }
  });
}

export function createDeviceCrypto() {
  const subtle = globalThis.crypto?.subtle;
  let keyPromise = null;
  let mode = subtle ? "starting" : "unavailable";
  async function loadKey() {
    if (!subtle) return null;
    if (typeof indexedDB !== "undefined") {
      const stored = await idbGet(KEY_ID);
      if (stored && typeof stored === "object" && stored.type === "secret") {
        mode = "indexeddb-cryptokey";
        return stored;
      }
      if (stored && stored.kty) {
        mode = "indexeddb-jwk";
        return subtle.importKey("jwk", stored,
          { name: "AES-GCM" }, false, ["encrypt", "decrypt"]);
      }
      const key = await subtle.generateKey(
        { name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
      if (await idbPut(KEY_ID, key)) {
        mode = "indexeddb-cryptokey";
        return key;
      }
      // IndexedDB present but CryptoKey storage failed: fall through
      // to an extractable key stored as JWK, else memory-only.
      const extractable = await subtle.generateKey(
        { name: "AES-GCM", length: 256 }, true, ["encrypt", "decrypt"]);
      const jwk = await subtle.exportKey("jwk", extractable);
      if (await idbPut(KEY_ID, jwk)) {
        mode = "indexeddb-jwk";
        return extractable;
      }
      mode = "memory";
      return extractable;
    }
    mode = "memory";
    return subtle.generateKey(
      { name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
  }
  function key() {
    if (!keyPromise) keyPromise = loadKey();
    return keyPromise;
  }
  return {
    status: () => ({ available: !!subtle, mode }),
    async encryptJSON(value, aad = AAD) {
      const k = await key();
      if (!k) return null;
      const iv = globalThis.crypto.getRandomValues(new Uint8Array(12));
      const plain = new TextEncoder().encode(JSON.stringify(value));
      const cipher = await subtle.encrypt(
        { name: "AES-GCM", iv,
          additionalData: new TextEncoder().encode(aad) }, k, plain);
      return { v: 1, iv: b64(iv), data: b64(new Uint8Array(cipher)) };
    },
    async decryptJSON(record, aad = AAD) {
      const k = await key();
      if (!k || !record || record.v !== 1) throw new Error("unreadable");
      const plain = await subtle.decrypt(
        { name: "AES-GCM", iv: unb64(record.iv),
          additionalData: new TextEncoder().encode(aad) },
        k, unb64(record.data));
      return JSON.parse(new TextDecoder().decode(plain));
    },
    async reset() {
      keyPromise = null;
      mode = subtle ? "starting" : "unavailable";
      if (typeof indexedDB !== "undefined") await idbDelete(KEY_ID);
    },
  };
}

export function isEncryptedRecord(v) {
  return !!v && v.v === 1 && typeof v.iv === "string" &&
    typeof v.data === "string";
}

export function createStore({ storage, deviceCrypto }) {
  if (!storage) throw new Error("createStore needs storage");
  if (!deviceCrypto) throw new Error("createStore needs deviceCrypto");
  let chain = Promise.resolve();
  const serial = (fn) => {
    const run = chain.then(fn, fn);
    chain = run.catch(() => {});
    return run;
  };
  return {
    save(state) {
      const snapshot = sanitizeState(JSON.parse(JSON.stringify(state)));
      return serial(async () => {
        let record;
        try { record = await deviceCrypto.encryptJSON(snapshot, AAD); }
        catch { return { saved: false, reason: "encryption-failed" }; }
        if (!record) return { saved: false, reason: "webcrypto-unavailable" };
        try {
          storage.setItem(STORAGE_KEY, JSON.stringify(record));
        } catch {
          return { saved: false, reason: "storage-unavailable" };
        }
        return { saved: true };
      });
    },
    load() {
      return serial(async () => {
        let raw;
        try { raw = storage.getItem(STORAGE_KEY); }
        catch { return { state: emptyState(), restored: false,
                         unreadable: true }; }
        if (!raw) return { state: emptyState(), restored: false };
        let record;
        try { record = JSON.parse(raw); } catch {
          return { state: emptyState(), restored: false, unreadable: true };
        }
        if (!isEncryptedRecord(record)) {
          return { state: emptyState(), restored: false, unreadable: true };
        }
        try {
          const state = await deviceCrypto.decryptJSON(record, AAD);
          return { state: sanitizeState(state), restored: true };
        } catch {
          return { state: emptyState(), restored: false, unreadable: true };
        }
      });
    },
    clear() {
      return serial(async () => {
        try { storage.removeItem(STORAGE_KEY); } catch { /* gone */ }
        await deviceCrypto.reset();
      });
    },
  };
}
