// PlaneChat web app — DOM wiring.
// Real Bluetooth only (Bluefy/Chrome central -> native app peripheral).
// No fake peers, no fake transport: if Bluetooth is
// unavailable the app says so and messages queue encrypted.

import {
  generatePrivateKey, randomHex, derivePrivateVerifier,
  formatShareCode, parseShareCode,
} from "./protocol.js";
import { createTransport, detectBluetooth } from "./transport.js";
import {
  createDeviceCrypto, createStore, createQueue, emptyState,
  reconcileState, makeId, transition,
} from "./storage.js";
import {
  buildShortcutUrl, detectPlatform, mediaKind, formatBytes,
  handoffPlan, placeholderText, shortcutInputText,
} from "./airdrop.js";

export function escapeHtml(s) {
  return String(s).replace(/[&<>"]/g, (c) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;",
  }[c])).replace(/'/g, "&#39;");
}

export function receiptLabel(msg) {
  if (msg.status === "delivered" && msg.storedAtRelay) {
    return "Stored at relay — not acked yet";
  }
  return {
    queued: "Queued — sends on reconnect",
    sending: "Sending…",
    sent: "Sent (Bluetooth)",
    delivered: "Delivered (Bluetooth ack)",
    handoff: "Handed off — receipt not confirmed",
  }[msg.status] || msg.status;
}

// Apple system colours for avatar circles.
export const PROFILE_COLORS = ["#007aff", "#34c759", "#ff9500",
  "#ff2d55", "#af52de", "#5ac8fa", "#ffcc00", "#8e8e93"];
export const isProfileColor = (v) =>
  typeof v === "string" && /^#[0-9a-f]{6}$/i.test(v);
export function initialsFor(name) {
  const words = String(name || "").trim().split(/\s+/).filter(Boolean);
  if (!words.length) return "P";
  return words.slice(0, 2).map((w) => [...w][0]).join("").toUpperCase();
}
export function colorForPeer(peer) {
  if (isProfileColor(peer?.color)) return peer.color.toLowerCase();
  const seed = String(peer?.id || peer?.name || "planechat");
  let hash = 0;
  for (const c of seed) hash = (hash * 31 + c.codePointAt(0)) >>> 0;
  return PROFILE_COLORS[hash % PROFILE_COLORS.length];
}
// Signal bars 1-4. Real RSSI wins; otherwise this is link state,
// not a measurement (web Bluetooth exposes no RSSI here): direct
// connection = 4, known via a relay directory = 2, seen before = 1.
export function signalLevel(peer, live = false) {
  if (Number.isFinite(peer?.rssi)) {
    return peer.rssi >= -55 ? 4 : peer.rssi >= -65 ? 3
      : peer.rssi >= -75 ? 2 : 1;
  }
  return live ? 4 : peer?.viaRelay ? 2 : 1;
}
export function distanceLabel(peer, live = false) {
  if (Number.isFinite(peer?.distanceM)) {
    return peer.distanceM < 1 ? "Right here"
      : `~${Math.round(peer.distanceM)} m away`;
  }
  if (Number.isFinite(peer?.rssi)) {
    // Rough free-space estimate from RSSI; label it approximate.
    const metres = Math.max(1,
      Math.round(10 ** ((-59 - peer.rssi) / 20)));
    return `~${metres} m away`;
  }
  if (live) return "Connected";
  return peer?.viaRelay ? "Nearby · via relay" : "Seen nearby";
}
export const profileNeedsSetup = (identity) => !identity?.setup;
export function validateProfile({ name, color, key } = {}) {
  const cleanName = String(name || "").trim().slice(0, 64);
  if (!cleanName) return { ok: false, error: "Choose a username." };
  const cleanKey = String(key || "").trim();
  if (cleanKey && !/^[0-9]{5}$/.test(cleanKey)) {
    return { ok: false, error: "Key must be 5 digits, or blank." };
  }
  return { ok: true, name: cleanName, key: cleanKey || null,
           color: isProfileColor(color) ? color.toLowerCase()
             : PROFILE_COLORS[0] };
}
function barsHtml(level) {
  return `<span class="bars" aria-hidden="true">${[1, 2, 3, 4]
    .map((n) => `<i${n <= level ? ' class="on"' : ""}></i>`).join("")}</span>`;
}
export function renderPerson({ id, name, color, meta, level, active,
                               index = 0, attr }) {
  const label = `${name || "PlaneChat peer"} — ${meta}`;
  return `<button type="button" class="person${active ? " active" : ""}" style="--i:${index}" ${attr}="${escapeHtml(id)}" aria-label="${escapeHtml(label)}"><span class="avatar" style="background:${colorForPeer({ id, name, color })}" aria-hidden="true">${escapeHtml(initialsFor(name))}</span><span class="person-name">${escapeHtml(name || "PlaneChat peer")}</span><span class="person-meta">${barsHtml(level)}${escapeHtml(meta)}</span></button>`;
}
// Nearby people as AirDrop-style avatar circles; tap to message.
// No code needed unless that person is private (gated in openChat).
export function renderPeers(peers, liveId, activeId) {
  return (peers || []).map((peer, i) => {
    const live = peer.id === liveId;
    const meta = [distanceLabel(peer, live),
      peer.private ? "private · key required" : null,
      peer.relay && live ? "relay" : null,
    ].filter(Boolean).join(" · ");
    return renderPerson({ id: peer.id, name: peer.name,
      color: peer.color, meta, level: signalLevel(peer, live),
      active: peer.id === activeId, index: i, attr: "data-open" });
  }).join("");
}

export function renderMessages(messages) {
  if (!messages.length) {
    return `<p class="muted empty">No messages yet. Say hello — ` +
      `it queues encrypted if they're unreachable.</p>`;
  }
  return messages.map((m) => {
    const t = escapeHtml(m.text), time = escapeHtml(m.time || "");
    if (m.kind === "media-handoff" || m.status === "handoff") {
      return `<div class="msg out handoff-msg">${t}<span class="receipt">${escapeHtml(receiptLabel(m))} · ${time}</span></div>`;
    }
    if (m.dir === "in") {
      return `<div class="msg in">${t}<span class="via">${escapeHtml(m.via || "Bluetooth")} · ${time}</span></div>`;
    }
    return `<div class="msg out">${t}${m.via ? `<span class="via">via ${escapeHtml(m.via)}</span>` : ""}<span class="receipt">${escapeHtml(receiptLabel(m))} · ${time}</span></div>`;
  }).join("");
}

const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const nowTime = () => new Date().toLocaleTimeString("en-AU",
  { hour: "numeric", minute: "2-digit" });
export const chatIdFor = (peerId) => `pc:${peerId}`;
export const peerIdOfChat = (chatId) =>
  typeof chatId === "string" && chatId.startsWith("pc:")
    ? chatId.slice(3) : null;

async function init() {
  const $ = (id) => document.getElementById(id);
  const els = {
    support: $("bleSupport"),
    profileBtn: $("profileBtn"), profileBtnAvatar: $("profileBtnAvatar"),
    sheet: $("profileSheet"), sheetTitle: $("profileTitle"),
    sheetAvatar: $("profileAvatar"), sheetName: $("profileName"),
    sheetColors: $("profileColors"), sheetPrivate: $("profilePrivate"),
    sheetKey: $("profileKey"), sheetHint: $("profileHint"),
    sheetCancel: $("profileCancel"), sheetSave: $("profileSave"),
    radar: $("radar"), radarHint: $("radarHint"),
    pair: $("pairBtn"), acceptAll: $("acceptAllToggle"),
    status: $("bleStatus"), disconnect: $("disconnectBtn"),
    reconnect: $("reconnectBtn"), granted: $("grantedList"),
    peers: $("peerList"), log: $("bleLog"),
    privToggle: $("privateToggle"), privKey: $("privateKeyDisplay"),
    privRotate: $("privateRotateBtn"), privShare: $("privateShareCode"),
    privCopy: $("privateCopyBtn"), privStatus: $("privateStatus"),
    peerCode: $("peerCodeInput"), peerCodeSave: $("peerCodeSaveBtn"),
    queue: $("queueStatus"), retry: $("retryBtn"),
    clear: $("clearBtn"), crypto: $("cryptoStatus"),
    chatTitle: $("chatTitle"), chatMeta: $("chatMeta"),
    messages: $("messages"), composer: $("composer"),
    input: $("composerInput"), send: $("sendBtn"),
    attach: $("attachBtn"), attachInput: $("attachInput"),
    handoffPanel: $("handoffPanel"), handoffTitle: $("handoffTitle"),
    handoffActions: $("handoffActions"), handoffNote: $("handoffNote"),
    handoffCancel: $("handoffCancelBtn"),
  };

  const deviceCrypto = createDeviceCrypto();
  const store = createStore({ storage: window.localStorage, deviceCrypto });
  const support = detectBluetooth({
    nav: navigator, isSecureContext: window.isSecureContext });

  let state = emptyState();
  let queue = createQueue();
  let activeChatId = null;
  let ble = null;
  let bleState = { status: "idle", peer: null, frameBytes: 20,
                   hasDevice: false };
  let grantedDevices = [];
  let saveTimer = null;
  let epoch = 0;
  const logLines = [];

  const msgsFor = (id) => (state.messages[id] ||= []);
  const liveChatId = () =>
    bleState.peer ? chatIdFor(bleState.peer.peerId) : null;
  const peerRecord = (chatId) =>
    (state.peers || []).find((p) => p.id === chatId) || null;

  function snapshot() {
    return { ...state, queue: queue.list() };
  }
  async function persist() {
    const res = await store.save(snapshot());
    renderCrypto(res);
    return res;
  }
  function persistSoon() {
    clearTimeout(saveTimer);
    saveTimer = setTimeout(persist, 300);
  }

  function renderCrypto(saveRes) {
    const s = deviceCrypto.status();
    if (saveRes && !saveRes.saved &&
        saveRes.reason === "storage-unavailable") {
      els.crypto.textContent =
        "Storage full/unavailable — changes NOT saved.";
      return;
    }
    if (!s.available || (saveRes && !saveRes.saved)) {
      els.crypto.textContent =
        "WebCrypto unavailable — NOT saving. Open over https.";
      return;
    }
    els.crypto.textContent = "AES-256-GCM encrypted on this device" +
      (s.mode === "memory" ? " (in-memory key, this session only)." : ".");
  }
  function renderQueue() {
    const n = queue.size();
    els.queue.textContent = n
      ? `Queue: ${n} waiting — flushes on reconnect`
      : "Queue: 0 waiting";
    els.retry.disabled = n === 0 || queue.isFlushing();
  }
  function log(line) {
    logLines.push(`${nowTime()} ${line}`);
    while (logLines.length > 30) logLines.shift();
    els.log.innerHTML = logLines
      .map((l) => `<li>${escapeHtml(l)}</li>`).join("");
    els.log.scrollTop = els.log.scrollHeight;
  }
  function renderBle() {
    els.support.textContent = support.message;
    const busy = ["pairing", "connecting", "identifying", "reconnecting"]
      .includes(bleState.status);
    els.pair.disabled = !support.available || !ble || busy;
    els.pair.textContent = bleState.hasDevice
      ? "Find different people" : "Find nearby people";
    els.disconnect.disabled =
      !(bleState.connected || bleState.status === "reconnecting");
    els.reconnect.disabled = !bleState.hasDevice || bleState.connected || busy;
    const p = bleState.peer;
    els.status.textContent = {
      idle: "Not paired yet.",
      pairing: "Waiting for you to pick a device…",
      connecting: `Connecting to ${bleState.deviceName || "device"}…`,
      identifying: "Connected, exchanging hello…",
      ready: p
        ? `Connected to ${p.name} · ${bleState.frameBytes}-byte frames` +
          `${p.relay ? " · relay" : ""}` +
          `${bleState.authStatus && bleState.authStatus !== "not-required"
            ? ` · private: ${bleState.authStatus}` : ""}` +
          "."
        : "Connected.",
      reconnecting: "Connection lost, auto-reconnecting… queue is safe.",
      disconnected: "Disconnected. Messages queue encrypted.",
      error: "Last attempt failed — see log.",
    }[bleState.status] || bleState.status;
    const seen = new Set([...els.peers.querySelectorAll("[data-open]")]
      .map((el) => el.dataset.open));
    els.peers.innerHTML = renderPeers(
      state.peers || [],
      bleState.status === "ready" ? liveChatId() : null, activeChatId);
    for (const el of els.peers.querySelectorAll("[data-open]")) {
      if (seen.has(el.dataset.open)) el.style.animation = "none";
    }
    els.granted.innerHTML = grantedDevices.map((g, i) =>
      renderPerson({ id: String(i), name: g.name,
        meta: "Paired · tap to connect", level: 1, index: i,
        attr: "data-granted" })).join("");
    const searching = busy || bleState.status !== "ready";
    els.radar.classList.toggle("searching", searching);
    els.radarHint.textContent = busy
      ? "Searching for nearby people…"
      : (state.peers || []).length
        ? "Tap a person to message them."
        : "No one nearby yet — tap Find nearby people.";
  }
  function renderChat() {
    const record = peerRecord(activeChatId);
    if (!record) {
      els.chatTitle.textContent = "Messages";
      els.chatMeta.textContent = "";
      els.input.disabled = true;
      els.send.disabled = true;
      return;
    }
    els.chatTitle.textContent = record.name;
    const live = activeChatId === liveChatId() &&
      bleState.status === "ready";
    els.chatMeta.textContent = live
      ? "Bluetooth · connected · delivered = ack"
      : relayTargetFor(activeChatId)
        ? "Via relay phone · ack = relay has it, not their phone yet"
        : "Not connected · messages queue encrypted";
    if (record.private) {
      els.chatMeta.textContent += " · private (key required)";
    }
    els.messages.innerHTML = renderMessages(msgsFor(activeChatId));
    els.messages.scrollTop = els.messages.scrollHeight;
    // Private people stay gated: no composing until their key is saved.
    const locked = !!record.private &&
      !(state.peerKeys || {})[peerIdOfChat(activeChatId)];
    els.input.disabled = locked;
    els.send.disabled = locked;
    els.input.placeholder = locked
      ? "Private — enter their 5-digit key below first" : "iMessage…";
  }
  function renderPrivate() {
    const m = state.privateMode;
    els.privToggle.checked = !!(m?.enabled);
    els.privKey.textContent = m ? m.key : "—";
    els.privShare.value = m
      ? formatShareCode(state.identity.peerId, m.key) || "" : "";
    els.privRotate.disabled = !m;
    els.privCopy.disabled = !m;
    if (!els.privStatus.dataset.sticky) {
      els.privStatus.textContent = m?.enabled
        ? "Private mode on: people need your 5-digit key to message you."
        : "Private mode off: anyone paired/relayed can message you.";
    }
  }
  function renderAll() {
    renderQueue(); renderBle(); renderChat();
    renderPrivate(); renderProfileBtn();
  }
  function renderProfileBtn() {
    const id = state.identity || {};
    els.profileBtnAvatar.textContent = initialsFor(id.name);
    els.profileBtnAvatar.style.background = colorForPeer(
      { id: id.peerId, name: id.name, color: id.color });
  }

  // Liquid Glass profile sheet: first open chooses the username,
  // avatar colour and private mode; Profile button reopens it as
  // settings. First open has no Cancel — Save is the way in.
  let sheetColor = PROFILE_COLORS[0];
  let sheetFirst = false;
  function renderSheetPreview() {
    els.sheetAvatar.textContent = initialsFor(els.sheetName.value);
    els.sheetAvatar.style.background = sheetColor;
    els.sheetColors.innerHTML = PROFILE_COLORS.map((c) =>
      `<button type="button" class="swatch" data-color="${c}" ` +
      `style="background:${c}" aria-label="Avatar colour ${c}" ` +
      `aria-pressed="${c === sheetColor}"></button>`).join("");
    els.sheetKey.disabled = !els.sheetPrivate.checked;
  }
  function openProfile(first = false) {
    sheetFirst = first;
    const id = state.identity || {};
    els.sheetTitle.textContent = first
      ? "Choose your username" : "Profile & settings";
    els.sheetName.value = first && id.name === "PlaneChat user"
      ? "" : id.name || "";
    sheetColor = isProfileColor(id.color) ? id.color
      : colorForPeer({ id: id.peerId, name: id.name });
    els.sheetPrivate.checked = !!state.privateMode?.enabled;
    els.sheetKey.value = "";
    els.sheetKey.placeholder = state.privateMode
      ? `Keep key ${state.privateMode.key}, or type a new one`
      : "Leave blank to generate one";
    els.sheetHint.textContent = first
      ? "Without private mode, nearby people can message " +
        "you straight away — no code needed."
      : "";
    els.sheetCancel.hidden = first;
    renderSheetPreview();
    els.sheet.hidden = false;
    requestAnimationFrame(() => els.sheet.classList.add("open"));
    setTimeout(() => els.sheetName.focus(), 60);
  }
  function closeProfile() {
    if (sheetFirst && profileNeedsSetup(state.identity)) return;
    els.sheet.classList.remove("open");
    setTimeout(() => { els.sheet.hidden = true; }, 180);
  }
  async function saveProfile() {
    const check = validateProfile({ name: els.sheetName.value,
      color: sheetColor,
      key: els.sheetPrivate.checked ? els.sheetKey.value : "" });
    if (!check.ok) {
      els.sheetHint.textContent = check.error;
      (check.error.includes("key") ? els.sheetKey : els.sheetName).focus();
      return;
    }
    try {
      if (els.sheetPrivate.checked) {
        if (check.key && check.key !== state.privateMode?.key) {
          await ensurePrivateKey(!!state.privateMode, check.key);
        } else if (!state.privateMode) await ensurePrivateKey(false);
        else if (!state.privateMode.enabled) {
          state.privateMode.enabled = true;
          delete els.privStatus.dataset.sticky;
          ble?.refreshPrivateHello().catch(() => {});
        }
      } else if (state.privateMode?.enabled) {
        state.privateMode.enabled = false;
        delete els.privStatus.dataset.sticky;
        ble?.refreshPrivateHello().catch(() => {});
      }
    } catch (err) {
      els.sheetHint.textContent = `Private mode failed: ${err.message}`;
      return;
    }
    state.identity = { ...state.identity, name: check.name,
                       color: check.color, setup: true };
    ble?.setIdentity(state.identity);
    sheetFirst = false;
    closeProfile();
    log(`Profile saved: ${check.name}` +
      `${state.privateMode?.enabled
        ? `, private (key ${state.privateMode.key})` : ""}.`);
    renderAll(); persistSoon();
  }

  function relayTargetFor(chatId) {
    const peerId = peerIdOfChat(chatId);
    if (!peerId || !ble?.isReady()) return null;
    if (chatId === liveChatId()) return null;
    return bleState.peer?.relay ? peerId : null;
  }
  function reachableVia(chatId) {
    if (!ble?.isReady()) return null;
    if (chatId === liveChatId()) return "Bluetooth";
    if (relayTargetFor(chatId)) return "Bluetooth relay";
    return null;
  }
  function privateTargetFor(chatId) {
    const peerId = peerIdOfChat(chatId);
    const record = peerRecord(chatId);
    if (!peerId || !record?.private) return null;
    if (chatId === liveChatId()) return null; // transport handles direct
    return { peerId, salt: record.private.salt,
             challenge: record.private.challenge,
             key: (state.peerKeys || {})[peerId] || null };
  }

  async function deliver(msg, chatId, via) {
    const ep = epoch;
    msg.via = via;
    try { transition(msg, "sending"); } catch { return; }
    renderChat(); persistSoon();
    try {
      const res = await ble.sendChat({
        id: msg.id, text: msg.text, to: relayTargetFor(chatId),
        privateTarget: privateTargetFor(chatId),
      });
      if (res.storedAtRelay || relayTargetFor(chatId)) {
        msg.storedAtRelay = true;
      }
    } catch (err) {
      if (ep !== epoch) return;
      try { transition(msg, "queued"); } catch { /* cleared */ }
      queue.enqueue({ qid: msg.id, peerId: chatId,
                      msgId: msg.id, text: msg.text });
      log(`Send failed (${err.message}); queued encrypted.`);
      renderChat(); renderQueue(); persistSoon();
      return;
    }
    if (ep !== epoch) return;
    try {
      transition(msg, "sent");
      transition(msg, "delivered");
    } catch { return; }
    renderChat(); persistSoon();
  }

  async function flushQueue(force = false) {
    if (!queue.size()) { renderQueue(); return; }
    const ep = epoch;
    renderQueue();
    await queue.flush(async (entry) => {
      if (ep !== epoch) return false;
      const msg = msgsFor(entry.peerId).find((m) => m.id === entry.msgId);
      if (!msg || msg.status === "delivered" || msg.status === "sent") {
        return true;
      }
      const via = reachableVia(entry.peerId);
      if (!via) return false;
      if (msg.status === "sending") msg.status = "queued";
      msg.via = via;
      transition(msg, "sending");
      renderChat();
      try {
        const res = await ble.sendChat({
          id: msg.id, text: msg.text, to: relayTargetFor(entry.peerId),
          privateTarget: privateTargetFor(entry.peerId),
        });
        if (res.storedAtRelay || relayTargetFor(entry.peerId)) {
          msg.storedAtRelay = true;
        }
      } catch (err) {
        try { transition(msg, "queued"); } catch { /* cleared */ }
        log(`Queued send failed (${err.message}); retry with backoff.`);
        renderChat();
        return false;
      }
      if (ep !== epoch) return false;
      try {
        transition(msg, "sent");
        transition(msg, "delivered");
      } catch { return false; }
      renderChat();
      return true;
    }, (entry) => !!reachableVia(entry.peerId), { force });
    if (ep !== epoch) return;
    renderQueue(); renderChat(); persistSoon();
  }

  function sendCurrent() {
    const text = els.input.value.trim().slice(0, 4000);
    if (!text || !activeChatId) return;
    const chatId = activeChatId;
    const msg = { id: makeId("out"), dir: "out", text,
                  status: "queued", via: null, time: nowTime() };
    msgsFor(chatId).push(msg);
    els.input.value = "";
    delete state.drafts[chatId];
    const via = reachableVia(chatId);
    const queuedAhead = queue.list().some((e) => e.peerId === chatId);
    if (via && !queuedAhead) {
      renderChat(); persistSoon();
      deliver(msg, chatId, via);
    } else {
      if (!queue.enqueue({ qid: msg.id, peerId: chatId,
                           msgId: msg.id, text }) && !queue.has(msg.id)) {
        els.queue.textContent =
          "Queue is full — reconnect to flush, then resend.";
      }
      renderChat(); renderQueue(); persistSoon();
      if (via) flushQueue(true);
    }
  }

  function openChat(chatId) {
    activeChatId = chatId;
    els.input.value = state.drafts[chatId] || "";
    renderBle(); renderChat();
    const record = peerRecord(chatId);
    if (record?.private &&
        !(state.peerKeys || {})[peerIdOfChat(chatId)]) {
      els.privStatus.dataset.sticky = "1";
      els.privStatus.textContent =
        `${record.name} is private — enter their 5-digit key ` +
        "or share code to message them.";
      renderPrivate();
      els.peerCode.scrollIntoView?.({ block: "center" });
      els.peerCode.focus();
    } else els.input.focus();
  }

  function upsertPeer({ peerId, name, deviceName, identified, relay,
                        viaRelay, color, rssi, distanceM,
                        private: priv, privateKnown }) {
    const chatId = chatIdFor(peerId);
    const list = state.peers || (state.peers = []);
    const existing = list.find((p) => p.id === chatId);
    const record = {
      id: chatId, name, deviceName: deviceName || "",
      identified: !!identified, relay: !!relay, viaRelay: !!viaRelay,
      ...(isProfileColor(color) ? { color } : {}),
      ...(Number.isFinite(rssi) ? { rssi } : {}),
      ...(Number.isFinite(distanceM) ? { distanceM } : {}),
      ...(priv ? { private: priv }
        : privateKnown ? { private: undefined } : {}),
      lastSeen: Date.now(),
    };
    if (existing) Object.assign(existing, record);
    else list.push(record);
    return chatId;
  }

  let wakeLock = null;
  async function syncWakeLock() {
    try {
      if (bleState.status === "ready" && navigator.wakeLock &&
          document.visibilityState === "visible" && !wakeLock) {
        wakeLock = await navigator.wakeLock.request("screen");
        wakeLock.addEventListener?.("release", () => { wakeLock = null; });
      } else if (bleState.status !== "ready" && wakeLock) {
        await wakeLock.release();
        wakeLock = null;
      }
    } catch { wakeLock = null; }
  }

  function onBleState(next) {
    bleState = next;
    syncWakeLock();
    if (next.peer &&
        (next.status === "ready" || next.status === "identifying")) {
      const chatId = upsertPeer({ ...next.peer, privateKnown: true });
      // Nearby discovery via relay directory.
      for (const entry of next.peer.directory || []) {
        upsertPeer({
          peerId: entry.peerId, name: entry.name,
          deviceName: `via ${next.peer.name} relay`,
          identified: true, relay: false, viaRelay: true,
          color: entry.color, rssi: entry.rssi,
          distanceM: entry.distanceM,
          private: entry.private, privateKnown: true,
        });
      }
      if (next.status === "ready") {
        if (!activeChatId) {
          activeChatId = chatId;
          els.input.value = state.drafts[chatId] || "";
        }
        persistSoon();
        flushQueue(true);
      }
    }
    renderBle(); renderChat(); renderQueue();
  }

  function onBleMessage({ id, text, peer, from }) {
    const relayed = from && from.peerId !== peer.peerId;
    const chatId = upsertPeer(relayed
      ? { peerId: from.peerId, name: from.name, identified: true,
          viaRelay: true, deviceName: `via ${peer.name} relay` }
      : { ...peer, privateKnown: true });
    const msgs = msgsFor(chatId);
    if (msgs.some((m) => m.id === id)) return;
    msgs.push({
      id, dir: "in", text, status: "delivered",
      via: relayed ? "Bluetooth relay" : "Bluetooth", time: nowTime(),
    });
    if (!activeChatId) activeChatId = chatId;
    log(relayed
      ? `Message via relay from ${from.name}.`
      : `Message from ${peer.name}.`);
    renderBle(); renderChat(); persistSoon();
  }

  function createBle() {
    ble = createTransport({
      bluetooth: navigator.bluetooth,
      identity: state.identity,
      onMessage: onBleMessage,
      onState: onBleState,
      onLog: log,
      getPrivateMode: () => state.privateMode,
      getPeerKey: (peerId) => (state.peerKeys || {})[peerId] || null,
      onPrivateEvent: (ev) => {
        els.privStatus.dataset.sticky = "1";
        els.privStatus.textContent = {
          "needs-key": "That peer is private: paste their share code/key below.",
          authed: "Private mode: your key was accepted.",
          rejected: `Private mode: key rejected${ev.retryAfterMs
            ? ` — cooldown ${Math.ceil(ev.retryAfterMs / 1000)}s` : ""}.`,
          "inbound-authed": "Private mode: peer proved your key.",
          "inbound-rejected":
            "Private mode: dropped a message with wrong/missing key proof.",
        }[ev.kind] || els.privStatus.textContent;
        renderPrivate();
      },
    });
    bleState = ble.state();
  }

  async function ensurePrivateKey(rotate = false, chosenKey = null) {
    const key = chosenKey || generatePrivateKey();
    const salt = randomHex(16);
    const challenge = randomHex(16);
    const verifier = await derivePrivateVerifier(key, salt);
    state.privateMode = { enabled: true, key, salt, verifier, challenge };
    els.privStatus.dataset.sticky = "1";
    els.privStatus.textContent = rotate
      ? `Key rotated. New key ${key} — old share code no longer works.`
      : `Private mode on. Your key is ${key}.`;
    renderPrivate(); persistSoon();
    ble?.refreshPrivateHello().catch(() => {});
  }

  // Photo/video handoff: AirDrop Shortcut / share sheet (Apple),
  // Nearby Share / share sheet elsewhere. Never over Bluetooth,
  // never confirmed delivered. See js/airdrop.js + docs/AIRDROP.md.
  let pendingFile = null;
  const platform = detectPlatform(
    navigator.userAgent, navigator.maxTouchPoints || 0);
  function canShareFile(file) {
    try {
      return !!(navigator.canShare && navigator.share &&
        navigator.canShare({ files: [file] }));
    } catch { return false; }
  }
  function closeHandoff() {
    pendingFile = null;
    els.attachInput.value = "";
    els.handoffPanel.hidden = true;
    els.handoffActions.innerHTML = "";
    els.handoffNote.textContent = "";
  }
  function addHandoffPlaceholder(file, via) {
    if (!activeChatId) {
      log(`Handed off ${file.name} via ${via} (no chat open, ` +
        "no placeholder added). Receipt not confirmed.");
      return;
    }
    msgsFor(activeChatId).push({
      id: makeId("media"), dir: "out", kind: "media-handoff",
      text: placeholderText(file, via), status: "handoff",
      via: via === "shortcut" ? "AirDrop Shortcut" : "Share sheet",
      media: {
        kind: mediaKind(file) || "file",
        name: String(file.name || "").slice(0, 120),
        type: String(file.type || "").slice(0, 64),
        size: Number.isFinite(file.size) ? file.size : 0,
        handoff: via,
      },
      time: nowTime(),
    });
    renderChat(); persistSoon();
  }
  async function runHandoff(actionId) {
    const file = pendingFile;
    if (!file) return;
    if (actionId === "shortcut") {
      const url = buildShortcutUrl(shortcutInputText(file));
      addHandoffPlaceholder(file, "shortcut");
      log("Opening “PlaneChat AirDrop” Shortcut — pick the " +
        "photo/video there and AirDrop it. If nothing opens, " +
        "create the Shortcut first (docs/AIRDROP.md) or use the " +
        "share sheet.");
      closeHandoff();
      // Navigating to shortcuts:// leaves the page in place on
      // iOS/macOS when the Shortcut exists; Bluefy may block the
      // scheme, hence the share-sheet fallback above.
      window.location.href = url;
      return;
    }
    // Share sheet with the exact file (AirDrop on Apple).
    try {
      await navigator.share({
        files: [file],
        title: `PlaneChat ${mediaKind(file) || "file"}`,
        text: shortcutInputText(file),
      });
      addHandoffPlaceholder(file, "share");
      log("Share sheet finished — PlaneChat can't confirm " +
        "whether AirDrop/share was accepted.");
    } catch (err) {
      if (err && err.name === "AbortError") {
        els.handoffNote.textContent =
          "Share cancelled — nothing was handed off.";
        return; // keep panel open so they can retry/cancel
      }
      els.handoffNote.textContent =
        `Share failed (${err.message}). Try the Shortcut, or ` +
        "share the file from Photos/Files/gallery instead.";
      return;
    }
    closeHandoff();
  }
  function openHandoff(file) {
    const kind = mediaKind(file);
    if (!kind) {
      log("That file isn't a photo or video — PlaneChat only " +
        "hands off photos/videos this way.");
      els.attachInput.value = "";
      return;
    }
    pendingFile = file;
    const plan = handoffPlan({
      platform, canShareFiles: canShareFile(file) });
    els.handoffTitle.textContent =
      `${kind === "photo" ? "Photo" : "Video"}: ${file.name}` +
      `${formatBytes(file.size) ? ` (${formatBytes(file.size)})` : ""}`;
    els.handoffActions.innerHTML = plan.actions.map((a) =>
      `<button type="button" data-handoff="${escapeHtml(a.id)}"` +
      `${a.id === plan.primary ? ' class="primary"' : ""}` +
      `${a.disabled ? " disabled" : ""}>${escapeHtml(a.label)}</button>`,
    ).join("");
    els.handoffNote.textContent =
      plan.actions.map((a) => a.note).join(" ");
    els.handoffPanel.hidden = false;
    els.handoffPanel.scrollIntoView?.({ block: "nearest" });
  }

  // Wiring
  els.attach.addEventListener("click", () => els.attachInput.click());
  els.attachInput.addEventListener("change", () => {
    const file = els.attachInput.files?.[0];
    if (file) openHandoff(file);
  });
  els.handoffActions.addEventListener("click", (ev) => {
    const btn = ev.target.closest("button[data-handoff]");
    if (btn && !btn.disabled) runHandoff(btn.dataset.handoff);
  });
  els.handoffCancel.addEventListener("click", closeHandoff);
  els.pair.addEventListener("click", async () => {
    if (!ble) return;
    try { await ble.pair({ acceptAllDevices: els.acceptAll.checked }); }
    catch (err) { log(err.message); renderBle(); }
  });
  els.disconnect.addEventListener("click", async () => {
    await ble?.disconnect();
  });
  els.reconnect.addEventListener("click", async () => {
    try { await ble?.reconnect(); }
    catch (err) { log(err.message); renderBle(); }
  });
  els.granted.addEventListener("click", async (ev) => {
    const btn = ev.target.closest("button[data-granted]");
    const entry = btn && grantedDevices[Number(btn.dataset.granted)];
    if (!entry || !ble) return;
    try { await ble.connectDevice(entry.device); }
    catch (err) { log(err.message); renderBle(); }
  });
  els.peers.addEventListener("click", (ev) => {
    const btn = ev.target.closest("button[data-open]");
    if (btn) openChat(btn.dataset.open);
  });
  els.profileBtn.addEventListener("click", () => openProfile(false));
  els.sheetCancel.addEventListener("click", closeProfile);
  els.sheetSave.addEventListener("click", saveProfile);
  els.sheetName.addEventListener("input", renderSheetPreview);
  els.sheetPrivate.addEventListener("change", renderSheetPreview);
  els.sheetColors.addEventListener("click", (ev) => {
    const btn = ev.target.closest("button[data-color]");
    if (btn) { sheetColor = btn.dataset.color; renderSheetPreview(); }
  });
  els.sheet.addEventListener("click", (ev) => {
    if (ev.target === els.sheet) closeProfile();
  });
  document.addEventListener("keydown", (ev) => {
    if (ev.key === "Escape" && !els.sheet.hidden) closeProfile();
  });
  els.composer.addEventListener("submit", (ev) => {
    ev.preventDefault();
    sendCurrent();
  });
  els.input.addEventListener("input", () => {
    if (!activeChatId) return;
    if (els.input.value) state.drafts[activeChatId] = els.input.value;
    else delete state.drafts[activeChatId];
    persistSoon();
  });
  els.retry.addEventListener("click", () => flushQueue(true));
  els.privToggle.addEventListener("change", async () => {
    try {
      if (els.privToggle.checked) {
        if (state.privateMode) {
          state.privateMode.enabled = true;
          delete els.privStatus.dataset.sticky;
          renderPrivate(); persistSoon();
          ble?.refreshPrivateHello().catch(() => {});
        } else await ensurePrivateKey(false);
      } else if (state.privateMode) {
        state.privateMode.enabled = false;
        delete els.privStatus.dataset.sticky;
        renderPrivate(); persistSoon();
        ble?.refreshPrivateHello().catch(() => {});
      }
    } catch (err) {
      els.privStatus.textContent = `Private mode failed: ${err.message}`;
      els.privToggle.checked = false;
    }
  });
  els.privRotate.addEventListener("click", async () => {
    try { await ensurePrivateKey(true); }
    catch (err) {
      els.privStatus.textContent = `Rotate failed: ${err.message}`;
    }
  });
  els.privCopy.addEventListener("click", async () => {
    const code = els.privShare.value;
    if (!code) return;
    els.privStatus.dataset.sticky = "1";
    try {
      await navigator.clipboard.writeText(code);
      els.privStatus.textContent =
        "Share code copied — it contains your key, share it privately.";
    } catch {
      els.privShare.select();
      els.privStatus.textContent = "Copy failed — copy the code manually.";
    }
  });
  els.peerCodeSave.addEventListener("click", async () => {
    const parsed = parseShareCode(els.peerCode.value);
    els.privStatus.dataset.sticky = "1";
    if (!parsed) {
      els.privStatus.textContent =
        "Not a PlaneChat share code (PLANECHAT1:peer-id:12345) or 5-digit key.";
      return;
    }
    const target = parsed.peerId || peerIdOfChat(activeChatId);
    if (!target) {
      els.privStatus.textContent =
        "Open the private peer's chat first, or paste their full share code.";
      return;
    }
    state.peerKeys ||= {};
    state.peerKeys[target] = parsed.key;
    els.peerCode.value = "";
    els.privStatus.textContent =
      `Key saved for ${target} (encrypted on this device).`;
    persistSoon(); renderAll();
    ble?.authenticate().catch(() => {});
    flushQueue(true);
  });
  els.clear.addEventListener("click", async () => {
    if (!window.confirm(
      "Clear all PlaneChat data on this device? Chats, drafts, " +
      "queue, identity, keys and the encryption key are wiped.")) return;
    epoch += 1;
    clearTimeout(saveTimer);
    saveTimer = null;
    if (ble) { await ble.disconnect(); ble.destroy(); ble = null; }
    await store.clear();
    state = emptyState();
    state.identity = { peerId: makeId("peer"), name: "PlaneChat user" };
    queue = createQueue();
    activeChatId = null;
    logLines.length = 0;
    els.log.innerHTML = "";
    els.input.value = "";
    delete els.privStatus.dataset.sticky;
    createBle();
    renderAll(); renderCrypto(); persistSoon();
    openProfile(true);
  });

  const flushSave = () => {
    if (saveTimer) { clearTimeout(saveTimer); saveTimer = null; persist(); }
  };
  window.addEventListener("pagehide", flushSave);
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "hidden") flushSave();
    else {
      syncWakeLock();
      if (ble && bleState.hasDevice && !bleState.userDisconnected &&
          bleState.status === "disconnected") {
        log("Back in foreground; reconnecting…");
        ble.reconnect().catch((err) => log(err.message));
      }
    }
  });

  // Restore
  const loaded = await store.load();
  state = reconcileState(loaded.state);
  if (!state.identity) {
    state.identity = { peerId: makeId("peer"), name: "PlaneChat user" };
    persistSoon();
  }
  state.peers ||= [];
  state.peerKeys ||= {};
  queue = createQueue(state.queue || []);
  if (loaded.unreadable) {
    log("Saved data couldn't be unlocked; starting fresh.");
  }
  createBle();
  if (support.available) {
    const radio = await ble.availability();
    if (radio === false) log("Bluetooth radio appears to be off.");
    navigator.bluetooth?.addEventListener?.(
      "availabilitychanged", (ev) => {
        log(ev.value ? "Bluetooth radio is on."
          : "Bluetooth radio off — messages queue encrypted.");
      });
    grantedDevices = await ble.listGrantedDevices();
    if (grantedDevices.length) {
      log(`${grantedDevices.length} previously paired device(s) found.`);
    }
  } else {
    log(support.message);
  }
  renderAll(); renderCrypto();
  if (profileNeedsSetup(state.identity)) openProfile(true);
  if (queue.size()) flushQueue(true);
  await wait(0);
}

if (typeof document !== "undefined") {
  init().catch((err) => {
    const el = document.getElementById("bleStatus");
    if (el) el.textContent = `PlaneChat failed to start: ${err.message}`;
  });
}

// PWA service worker where supported (https/localhost, Chrome etc).
// Bluefy/iOS Safari: limited or none — app still works via Bluetooth.
if (typeof navigator !== "undefined" && "serviceWorker" in navigator &&
    typeof location !== "undefined" &&
    (location.protocol === "https:" || location.hostname === "localhost")) {
  navigator.serviceWorker.register("sw.js").catch(() => {});
}
