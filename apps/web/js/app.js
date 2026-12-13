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
    return "Stored at relay — their phone hasn't acked yet";
  }
  return {
    queued: "Queued — will send on reconnect",
    sending: "Sending…",
    sent: "Sent (Bluetooth)",
    delivered: "Delivered (Bluetooth ack)",
    handoff: "Handed off — receipt not confirmed",
  }[msg.status] || msg.status;
}

export function renderPeers(peers, liveId, activeId) {
  if (!peers.length) return "";
  return peers.map((p) => {
    const live = p.id === liveId;
    const pid = escapeHtml(p.id);
    const meta = [
      p.relay ? "relay (native app)" : "peer",
      p.private ? "private · key required" : null,
      p.identified ? "identified" : "unidentified",
      live ? "connected" : "not connected · queues encrypted",
    ].filter(Boolean).join(" · ");
    return `<li class="peer${p.id === activeId ? " active" : ""}">
      <div>
        <div class="who"><span class="dot${live ? " on" : ""}"></span>${escapeHtml(p.name)}</div>
        <div class="meta">${escapeHtml(meta)}</div>
      </div>
      <button type="button" data-open="${pid}">Chat</button>
    </li>`;
  }).join("");
}

export function renderMessages(messages) {
  if (!messages.length) {
    return `<p class="muted empty">No messages yet. Say hello — if
      this peer is unreachable it queues encrypted and flushes on
      reconnect.</p>`;
  }
  return messages.map((m) => {
    if (m.kind === "media-handoff" || m.status === "handoff") {
      return `<div class="msg out handoff-msg">${escapeHtml(m.text)}
        <span class="receipt">${escapeHtml(receiptLabel(m))} · ${escapeHtml(m.time || "")}</span></div>`;
    }
    if (m.dir === "in") {
      return `<div class="msg in">${escapeHtml(m.text)}
        <span class="via">${escapeHtml(m.via || "Bluetooth")} · ${escapeHtml(m.time || "")}</span></div>`;
    }
    return `<div class="msg out">${escapeHtml(m.text)}
      ${m.via ? `<span class="via">via ${escapeHtml(m.via)}</span>` : ""}
      <span class="receipt">${escapeHtml(receiptLabel(m))} · ${escapeHtml(m.time || "")}</span></div>`;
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
    pill: $("netPill"), support: $("bleSupport"), name: $("nameInput"),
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
        "Encryption on, but storage is full/unavailable — changes NOT saved.";
      return;
    }
    if (!s.available || (saveRes && !saveRes.saved)) {
      els.crypto.textContent =
        "WebCrypto unavailable — data is NOT being saved. Open over https.";
      return;
    }
    els.crypto.textContent = "AES-256-GCM encrypted on this device" +
      (s.mode === "memory" ? " (in-memory key, this session only)." : ".");
  }
  function renderNet() {
    const online = navigator.onLine;
    els.pill.textContent = online ? "Online" : "Offline";
    els.pill.className = `pill ${online ? "online" : "offline"}`;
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
      ? "Find a different PlaneChat app" : "Find nearby PlaneChat app";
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
          " · works offline, keep page in foreground."
        : "Connected.",
      reconnecting: "Connection lost, auto-reconnecting… queue is safe.",
      disconnected: "Disconnected. Messages queue encrypted.",
      error: "Last attempt failed — see log.",
    }[bleState.status] || bleState.status;
    els.peers.innerHTML = renderPeers(
      state.peers || [],
      bleState.status === "ready" ? liveChatId() : null, activeChatId);
    els.granted.innerHTML = grantedDevices.map((g, i) =>
      `<li class="peer"><div><div class="who">${escapeHtml(g.name)}</div>` +
      `<div class="meta">previously paired in this browser</div></div>` +
      `<button type="button" data-granted="${i}">Reconnect</button></li>`,
    ).join("");
  }
  function renderChat() {
    const record = peerRecord(activeChatId);
    if (!record) {
      els.chatTitle.textContent = "Pick a nearby peer";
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
    els.input.disabled = false;
    els.send.disabled = false;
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
    renderNet(); renderQueue(); renderBle(); renderChat(); renderPrivate();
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
    els.input.focus();
  }

  function upsertPeer({ peerId, name, deviceName, identified, relay,
                        private: priv }) {
    const chatId = chatIdFor(peerId);
    const list = state.peers || (state.peers = []);
    const existing = list.find((p) => p.id === chatId);
    const record = {
      id: chatId, name, deviceName: deviceName || "",
      identified: !!identified, relay: !!relay,
      ...(priv ? { private: priv } : {}),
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
      const chatId = upsertPeer(next.peer);
      // Nearby discovery via relay directory.
      for (const entry of next.peer.directory || []) {
        upsertPeer({
          peerId: entry.peerId, name: entry.name,
          deviceName: `via ${next.peer.name} relay`,
          identified: true, relay: false, private: entry.private,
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
          deviceName: `via ${peer.name} relay` }
      : peer);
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

  async function ensurePrivateKey(rotate = false) {
    const key = generatePrivateKey();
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
  els.name.addEventListener("change", () => {
    if (!state.identity) return;
    const name = els.name.value.trim().slice(0, 64) || "PlaneChat user";
    els.name.value = name;
    state.identity = { ...state.identity, name };
    ble?.setIdentity(state.identity);
    log(`Your name is now “${name}” (sent in next hello).`);
    persistSoon();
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
    els.name.value = state.identity.name;
    delete els.privStatus.dataset.sticky;
    createBle();
    renderAll(); renderCrypto(); persistSoon();
  });

  window.addEventListener("online", renderNet);
  window.addEventListener("offline", renderNet);
  const flushSave = () => {
    if (saveTimer) { clearTimeout(saveTimer); saveTimer = null; persist(); }
  };
  window.addEventListener("pagehide", flushSave);
  document.addEventListener("visibilitychange", () => {
    if (document.visibilityState === "hidden") flushSave();
    else {
      renderNet();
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
  els.name.value = state.identity.name;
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
