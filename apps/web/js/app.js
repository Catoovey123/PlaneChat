// PlaneChat web app — DOM wiring.
// Real Bluetooth only (Bluefy/Chrome central -> native app peripheral).
// No fake peers, no fake transport: if Bluetooth is
// unavailable the app says so and messages queue encrypted.

import {
  generatePrivateKey, randomHex, derivePrivateVerifier,
  formatShareCode, parseShareCode, isHardwareRelayPeer,
  isValidPrivateKey, isLegacyPrivateKey, normalizePrivateKey,
  RELAY_DEVICE_NAME,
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
import {
  qrSvg, lastSeenLabel, recentPeers, matchesChatQuery,
  unreadTotal, badgeLabel, connectionPill, normalizeThemePref,
  resolveTheme, haptic, HAPTIC, shortcutAction, chatListEmpty,
  canRetryMessage,
} from "./qol.js";
import {
  RELAY_SKIP_WARNING, relayGuideSteps, normalizeRelayGuide,
  relayGuideProgress,
} from "./relay-guide.js";

export function escapeHtml(s) {
  return String(s).replace(/[&<>"]/g, (c) => ({
    "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;",
  }[c])).replace(/'/g, "&#39;");
}

export function receiptLabel(msg) {
  if (msg.readAt) return "Read";
  if (msg.status === "delivered" && msg.storedAtRelay) {
    return "Stored at relay — not acked yet";
  }
  return {
    queued: "Queued — sends on reconnect",
    sending: "Sending…",
    sent: "Sent",
    delivered: "Delivered",
    handoff: "Handed off — receipt not confirmed",
  }[msg.status] || msg.status;
}
// Centred day stamp above a run of messages (Messages-style).
export function stampLabel(msg, now = new Date()) {
  const d = Number.isFinite(msg?.ts) ? new Date(msg.ts) : null;
  if (!d || Number.isNaN(d)) return msg?.time || "";
  const day = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const that = new Date(d.getFullYear(), d.getMonth(), d.getDate());
  const diff = Math.round((day - that) / 864e5);
  const label = diff === 0 ? "Today" : diff === 1 ? "Yesterday"
    : diff > 1 && diff < 7
      ? d.toLocaleDateString("en-AU", { weekday: "long" })
      : d.toLocaleDateString("en-AU",
          { day: "numeric", month: "short", year: "numeric" });
  return `${label} ${msg.time || ""}`.trim();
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
// Hardware relay (ESP32/Pi) is infrastructure, not a person: never
// listed in Nearby/conversations, never a chat. People behind it
// arrive via its directory and are messaged as usual.
export const peopleOnly = (peers) =>
  (peers || []).filter((peer) => !isHardwareRelayPeer(peer));
export function relayStatusLabel(bleState) {
  const peer = bleState?.peer;
  const n = peer?.directory?.length || 0;
  const via = `${n} ${n === 1 ? "person" : "people"} via relay`;
  if (bleState?.status === "ready" && peer?.hardwareRelay)
    return `Connected to ${RELAY_DEVICE_NAME} (${peer.peerId}) · ${via}.`;
  if (peer?.hardwareRelay && bleState?.status !== "disconnected" &&
      bleState?.status !== "idle")
    return `Connecting to ${RELAY_DEVICE_NAME}…`;
  if (bleState?.status === "ready" && peer?.relay)
    return `Via ${peer.name} (app relay) · ${via}.`;
  return "Not connected to a relay.";
}
export const BLUEFY_DISMISS_MS = 7 * 24 * 60 * 60 * 1000;
export function shouldShowBluefy(support, dismissedAt, now = Date.now()) {
  return !support?.available &&
    !(dismissedAt > 0 && now - dismissedAt < BLUEFY_DISMISS_MS);
}
export function bluefyCopy(support) {
  if (support?.reason === "insecure-context") return {
    title: "Open over https",
    text: "Web Bluetooth needs https. Copy the link, " +
      "open it in Bluefy or Chrome/Edge." };
  if (support?.reason === "ios-no-web-bluetooth") return {
    title: "Use Bluefy on iPhone",
    text: "Safari can't use Bluetooth. Get Bluefy, " +
      "paste the PlaneChat link in Bluefy." };
  return { title: "Bluetooth isn't available here",
    text: "No Web Bluetooth here. Use Bluefy on " +
      "iPhone or Chrome/Edge; paste the link." };
}
export function validateProfile({ name, color, key } = {}) {
  const cleanName = String(name || "").trim().slice(0, 64);
  if (!cleanName) return { ok: false, error: "Choose a username." };
  // Onboarding/setting an own key: new 10-char format only
  // (a legacy 5-digit key is not accepted here), normalised.
  const cleanKey = String(key || "").trim();
  if (cleanKey && !isValidPrivateKey(cleanKey)) {
    return { ok: false,
             error: "Key must be 10 letters/digits, or blank." };
  }
  return { ok: true, name: cleanName,
           key: cleanKey ? normalizePrivateKey(cleanKey) : null,
           color: isProfileColor(color) ? color.toLowerCase()
             : PROFILE_COLORS[0] };
}
function barsHtml(level) {
  return `<span class="bars" aria-hidden=true>${[1, 2, 3, 4]
    .map((n) => `<i${n <= level ? ' class=on' : ""}></i>`).join("")}</span>`;
}
export function renderPerson({ id, name, color, meta, level, active,
                               index = 0, attr }) {
  const label = `${name || "PlaneChat peer"} — ${meta}`;
  return `<button class="person${active ? " active" : ""}" style="--i:${index}" ${attr}="${escapeHtml(id)}" aria-label="${escapeHtml(label)}"><span class=avatar style="background:${colorForPeer({ id, name, color })}" aria-hidden=true>${escapeHtml(initialsFor(name))}</span><span class=person-name>${escapeHtml(name || "PlaneChat peer")}</span><span class=person-meta>${barsHtml(level)}${escapeHtml(meta)}</span></button>`;
}
// Nearby people as AirDrop-style avatar circles; tap to message.
// No code needed unless that person is private (gated in openChat).
export function renderPeers(peers, liveId, activeId, now = Date.now()) {
  return peopleOnly(peers).map((peer, i) => {
    const live = peer.id === liveId;
    const seen = !live && peer.lastSeen && now - peer.lastSeen > 120e3
      ? `seen ${lastSeenLabel(peer.lastSeen, now)}` : null;
    const meta = [distanceLabel(peer, live), seen,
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
  const lastOut = messages.map((m, i) => m.dir === "out" ? i : -1)
    .filter((i) => i >= 0).pop();
  let prevStamp = "";
  return messages.map((m, i) => {
    const prev = messages[i - 1], next = messages[i + 1];
    const first = !prev || prev.dir !== m.dir;
    const last = !next || next.dir !== m.dir;
    const grp = first && last ? "single" : first ? "first"
      : last ? "last" : "mid";
    const stamp = stampLabel(m);
    const head = stamp && stamp !== prevStamp
      ? `<div class=stamp><b>${escapeHtml(stamp.split(" ")[0])}</b>` +
        `${escapeHtml(stamp.slice(stamp.split(" ")[0].length))}</div>`
      : "";
    prevStamp = stamp || prevStamp;
    const kind = m.kind === "media-handoff" || m.status === "handoff"
      ? " handoff-msg" : "";
    const retry = canRetryMessage(m) && m.id
      ? `<button class=retry-msg data-retry-msg="${escapeHtml(m.id)}">Retry now</button>`
      : "";
    const receipt = i === lastOut || (m.dir === "out" &&
        ["queued", "sending", "handoff"].includes(m.status))
      ? `<div class="receipt">${escapeHtml(receiptLabel(m))}${retry}</div>` : "";
    return `${head}<div class="mrow ${m.dir} ${grp}">` +
      `<div class="msg ${m.dir} ${grp}${kind}">${escapeHtml(m.text)}</div>` +
      `<span class="stime">${escapeHtml(m.time || "")}</span></div>${receipt}`;
  }).join("");
}
// Conversation list rows (Messages-style): avatar, name, preview,
// time + chevron, unread dot. Sorted newest first; search filters.
export function renderChats(peers, messages, activeId, query = "",
                            now = Date.now()) {
  return peopleOnly(peers).map((peer) => {
    const msgs = messages?.[peer.id] || [];
    const last = msgs[msgs.length - 1];
    const seen = lastSeenLabel(peer.lastSeen, now);
    return { peer, last, msgs,
      sort: last?.ts || peer.lastSeen || 0,
      preview: last ? `${last.dir === "out" ? "You: " : ""}${last.text}`
        : peer.private ? "Private · key required"
        : seen && seen !== "Active now"
          ? `Last seen ${seen} · tap to message`
          : "Nearby · tap to message" };
  }).filter(({ peer, preview, msgs }) =>
      matchesChatQuery(peer, msgs, query, preview))
    .sort((a, b) => b.sort - a.sort)
    .map(({ peer, last, preview }) =>
      `<div class="crow${peer.id === activeId ? " active" : ""}" data-row="${escapeHtml(peer.id)}">` +
      `<div class=crow-actions>` +
      `<button class=mute data-mute="${escapeHtml(peer.id)}">${peer.muted ? "Unmute" : "Mute"}</button>` +
      `<button class=del data-del="${escapeHtml(peer.id)}">Delete</button></div>` +
      `<button class=crow-main data-open="${escapeHtml(peer.id)}" ` +
      `aria-label="${escapeHtml(peer.name || "PlaneChat peer")}` +
      `${peer.unread ? `, ${peer.unread} unread` : ""}">` +
      (peer.unread
        ? `<span class="dot badge" aria-hidden=true>${badgeLabel(peer.unread)}</span>`
        : "") +
      `<span class=minus aria-hidden=true>−</span>` +
      `<span class=avatar style="background:${colorForPeer(peer)}" aria-hidden=true>${escapeHtml(initialsFor(peer.name))}</span>` +
      `<span class=crow-body><span class=crow-top>` +
      `<span class=crow-name>${escapeHtml(peer.name || "PlaneChat peer")}${peer.muted ? " 🔕" : ""}</span>` +
      `<span class=crow-time>${escapeHtml(last?.time || "")}</span></span>` +
      `<span class=crow-preview>${escapeHtml(preview)}</span></span>` +
      `</button></div>`).join("");
}

// Recent people (Settings): last-seen order, tap to open the chat.
export function renderRecent(peers, liveId, now = Date.now()) {
  return recentPeers(peopleOnly(peers)).map((peer) => {
    const live = peer.id === liveId;
    const meta = live ? "Connected now"
      : `Last seen ${lastSeenLabel(peer.lastSeen, now)}` +
        `${peer.private ? " · private" : ""}`;
    return `<button class=recent-row data-open="${escapeHtml(peer.id)}">` +
      `<span class=avatar style="background:${colorForPeer(peer)}" aria-hidden=true>${escapeHtml(initialsFor(peer.name))}</span>` +
      `<span class=recent-body><span class=recent-name>${escapeHtml(peer.name || "PlaneChat peer")}</span>` +
      `<span class=recent-meta>${escapeHtml(meta)}</span></span>` +
      (peer.unread
        ? `<span class=recent-unread aria-label="${peer.unread} unread">${badgeLabel(peer.unread)}</span>`
        : "") +
      `</button>`;
  }).join("");
}

const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const nowTime = () => new Date().toLocaleTimeString("en-AU",
  { hour: "numeric", minute: "2-digit" });
export const chatIdFor = (peerId) => `pc:${peerId}`;
export const peerIdOfChat = (chatId) =>
  typeof chatId === "string" && chatId.startsWith("pc:")
    ? chatId.slice(3) : null;

const on = (el, ev, fn) => el.addEventListener(ev, fn);
async function init() {
  const $ = (id) => document.getElementById(id);
  const e = {};
  for (const [k, id] of Object.entries({
    support: "bleSupport", profileBtn: "profileBtn",
    profileBtnAvatar: "profileBtnAvatar", sheet: "profileSheet",
    sheetTitle: "profileTitle", sheetAvatar: "profileAvatar",
    sheetName: "profileName", sheetColors: "profileColors",
    sheetPrivate: "profilePrivate", sheetKey: "profileKey",
    sheetHint: "profileHint", sheetCancel: "profileCancel",
    sheetSave: "profileSave", radar: "radar", radarHint: "radarHint",
    pair: "pairBtn", acceptAll: "acceptAllToggle", status: "bleStatus",
    disconnect: "disconnectBtn", reconnect: "reconnectBtn",
    granted: "grantedList", peers: "peerList", log: "bleLog",
    privToggle: "privateToggle", privKey: "privateKeyDisplay",
    privRotate: "privateRotateBtn", privShare: "privateShareCode",
    privCopy: "privateCopyBtn", privStatus: "privateStatus",
    peerCode: "peerCodeInput", peerCodeSave: "peerCodeSaveBtn",
    queue: "queueStatus", retry: "retryBtn", clear: "clearBtn",
    crypto: "cryptoStatus", chatTitle: "chatTitle",
    chatMeta: "chatMeta", messages: "messages", composer: "composer",
    input: "composerInput", send: "sendBtn", attach: "attachBtn",
    attachInput: "attachInput", handoffPanel: "handoffPanel",
    handoffTitle: "handoffTitle", handoffActions: "handoffActions",
    handoffNote: "handoffNote", handoffCancel: "handoffCancelBtn",
    bluefy: "bluefySheet", bluefyTitle: "bluefyTitle",
    bluefyText: "bluefyText", bluefyStore: "bluefyStore",
    bluefyCopy: "bluefyCopy", bluefyContinue: "bluefyContinue",
    bluefyNote: "bluefyNote", profileSub: "profileSub",
    profileStep: "profileStep", pairStep: "pairStep",
    pairStatus: "pairStatus", onboardPair: "onboardPairBtn",
    onboardDone: "onboardDoneBtn", profileActions: "profileActions",
    editProfile: "editProfileBtn", search: "searchInput",
    chatList: "chatList", chatEmpty: "chatEmpty", back: "backBtn",
    backCount: "backCount", compose: "composeBtn", edit: "editBtn",
    threadAvatar: "threadAvatar", mic: "micBtn", camera: "cameraBtn",
    cameraInput: "cameraInput", attachMenu: "attachMenu",
    attachPhoto: "attachPhotoBtn", attachCamera: "attachCameraBtn",
    airdrop: "airdropBtn", settingsDone: "settingsDoneBtn",
    typing: "typing", relayStatus: "relayStatus",
    relayConnect: "relayConnectBtn",
    relayDisconnect: "relayDisconnectBtn",
    searchClear: "searchClearBtn", connPill: "connPill",
    connPillText: "connPillText", chatEmptyTitle: "chatEmptyTitle",
    chatEmptyBody: "chatEmptyBody", recentList: "recentList",
    recentEmpty: "recentEmpty", hapticsToggle: "hapticsToggle",
    privQrBtn: "privateQrBtn", privQrWrap: "privateQrWrap",
    privQr: "privateQr", guideStep: "guideStep",
    guideList: "guideList", guideBar: "guideBar",
    guideProgress: "guideProgress",
    guideProgressText: "guideProgressText",
    guideStatus: "guideStatus", guideWarn: "guideWarn",
    guideWarnText: "guideWarnText",
    guideSkipConfirm: "guideSkipConfirm",
    guideSkipBack: "guideSkipBack", guideActions: "guideActions",
    guideConnect: "guideConnectBtn", guideDone: "guideDoneBtn",
    guideSkip: "guideSkipBtn", relayGuideBtn: "relayGuideBtn",
    relaySkippedWarn: "relaySkippedWarn",
  })) e[k] = $(id);
  const themeBtns = [...document.querySelectorAll("[data-theme-pref]")];
  const systemDark = window.matchMedia?.("(prefers-color-scheme: dark)");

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

  const coarse = () => matchMedia("(pointer:coarse)").matches;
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

  const buzz = (pattern) =>
    haptic(navigator, pattern, state.prefs?.haptics !== false);
  function applyTheme() {
    const pref = normalizeThemePref(state.prefs?.theme);
    const resolved = resolveTheme(pref, !!systemDark?.matches);
    document.documentElement.dataset.theme = resolved;
    for (const meta of document.querySelectorAll(
        'meta[name="theme-color"]')) {
      meta.content = resolved === "dark" ? "#000000" : "#ffffff";
    }
    for (const btn of themeBtns) {
      btn.setAttribute("aria-pressed",
        String(btn.dataset.themePref === pref));
    }
    e.hapticsToggle.checked = state.prefs?.haptics !== false;
  }
  systemDark?.addEventListener?.("change", () => {
    if (normalizeThemePref(state.prefs?.theme) === "system") applyTheme();
  });

  function renderCrypto(saveRes) {
    const s = deviceCrypto.status();
    if (saveRes && !saveRes.saved &&
        saveRes.reason === "storage-unavailable") {
      e.crypto.textContent =
        "Storage unavailable — NOT saved.";
      return;
    }
    if (!s.available || (saveRes && !saveRes.saved)) {
      e.crypto.textContent =
        "WebCrypto unavailable — NOT saving.";
      return;
    }
    e.crypto.textContent = "AES-256-GCM encrypted on device" +
      (s.mode === "memory" ? " (session key only)." : ".");
  }
  function renderQueue() {
    const n = queue.size();
    e.queue.textContent = n
      ? `Queue: ${n} waiting`
      : "Queue: 0 waiting";
    e.retry.disabled = n === 0 || queue.isFlushing();
  }
  function log(line) {
    logLines.push(`${nowTime()} ${line}`);
    while (logLines.length > 30) logLines.shift();
    e.log.innerHTML = logLines
      .map((l) => `<li>${escapeHtml(l)}</li>`).join("");
    e.log.scrollTop = e.log.scrollHeight;
  }
  function renderBle() {
    e.support.textContent = support.message;
    const busy = ["pairing", "connecting", "identifying", "reconnecting"]
      .includes(bleState.status);
    e.pair.disabled = e.onboardPair.disabled =
      !support.available || !ble || busy;
    e.relayConnect.disabled = !support.available || !ble || busy ||
      !!(bleState.connected && bleState.peer?.hardwareRelay);
    e.relayConnect.textContent = bleState.peer?.hardwareRelay &&
        bleState.connected
      ? "Connected to relay" : "Connect to relay";
    e.guideConnect.disabled = e.relayConnect.disabled;
    e.relayDisconnect.disabled =
      !(bleState.peer?.hardwareRelay &&
        (bleState.connected || bleState.status === "reconnecting"));
    e.relayStatus.textContent = relayStatusLabel(bleState);
    updateGuideStatus();
    e.pair.textContent = bleState.hasDevice
      ? "Find different people" : "Find nearby people";
    e.disconnect.disabled =
      !(bleState.connected || bleState.status === "reconnecting");
    e.reconnect.disabled = !bleState.hasDevice || bleState.connected || busy;
    const p = bleState.peer;
    e.status.textContent = {
      idle: "Not paired yet.",
      pairing: "Pick a device…",
      connecting: `Connecting to ${bleState.deviceName || "device"}…`,
      identifying: "Exchanging hello…",
      ready: p
        ? `Connected to ${p.name} · ${bleState.frameBytes}-byte frames` +
          `${p.relay ? " · relay" : ""}` +
          `${bleState.authStatus && bleState.authStatus !== "not-required"
            ? ` · private: ${bleState.authStatus}` : ""}` +
          "."
        : "Connected.",
      reconnecting: "Reconnecting… queue is safe.",
      disconnected: "Disconnected. Queue is encrypted.",
      error: "Failed — see log.",
    }[bleState.status] || bleState.status;
    const seen = new Set([...e.peers.querySelectorAll("[data-open]")]
      .map((el) => el.dataset.open));
    e.peers.innerHTML = renderPeers(
      state.peers || [],
      bleState.status === "ready" ? liveChatId() : null, activeChatId);
    for (const el of e.peers.querySelectorAll("[data-open]")) {
      if (seen.has(el.dataset.open)) el.style.animation = "none";
    }
    e.granted.innerHTML = grantedDevices.map((g, i) =>
      renderPerson({ id: String(i), name: g.name,
        meta: "Paired · tap to connect", level: 1, index: i,
        attr: "data-granted" })).join("");
    renderChatList();
    const pill = connectionPill(bleState, support.available);
    e.connPill.className = `conn-pill ${pill.tone}`;
    e.connPillText.textContent = pill.label;
    const recentHtml = renderRecent(state.peers || [],
      bleState.status === "ready" ? liveChatId() : null);
    e.recentList.innerHTML = recentHtml;
    e.recentEmpty.hidden = !!recentHtml;
    const searching = busy || bleState.status !== "ready";
    e.radar.classList.toggle("searching", searching);
    e.radarHint.textContent = busy
      ? "Searching for nearby people…"
      : peopleOnly(state.peers).length
        ? "Tap a person to message them."
        : "No one nearby yet.";
  }
  function syncComposer() {
    const has = !!e.input.value.trim() && !e.input.disabled;
    e.composer.classList.toggle("has-text", has);
    e.send.disabled = !has;
  }
  function renderChatList() {
    const html = renderChats(state.peers || [], state.messages,
      activeChatId, e.search.value);
    e.chatList.innerHTML = html;
    e.chatEmpty.hidden = !!html;
    if (!html) {
      const empty = chatListEmpty(e.search.value,
        peopleOnly(state.peers).length);
      e.chatEmptyTitle.textContent = empty.title;
      e.chatEmptyBody.textContent = empty.body;
    }
    e.searchClear.hidden = !e.search.value;
    const unread = unreadTotal(state.peers);
    e.backCount.textContent = badgeLabel(unread);
    document.title = unread ? `(${badgeLabel(unread)}) PlaneChat`
      : "PlaneChat";
  }
  function setSettings(open) {
    document.body.classList.toggle("settings", open);
    e.profileBtn.setAttribute("aria-expanded", String(open));
  }
  let renderedChatId = null;
  function renderChat() {
    const record = peerRecord(activeChatId);
    const m = e.messages, keepScroll = m.scrollTop;
    const nearBottom = m.scrollHeight - keepScroll - m.clientHeight < 90;
    if (!record) {
      e.chatTitle.textContent = "Messages";
      e.chatMeta.textContent = "";
      e.threadAvatar.textContent = "P";
      e.input.disabled = true;
      e.send.disabled = true;
      for (const b of [e.mic, e.attach, e.camera, e.airdrop])
        b.disabled = true;
      renderedChatId = null;
      e.messages.innerHTML =
        `<p class="muted empty">Tap compose or your avatar, ` +
        `find a nearby person, and tap them to message.</p>`;
      return;
    }
    e.chatTitle.textContent = record.name;
    e.threadAvatar.textContent = initialsFor(record.name);
    const live = activeChatId === liveChatId() &&
      bleState.status === "ready";
    e.chatMeta.textContent = live
      ? "Connected · Delivered = ack"
      : relayTargetFor(activeChatId)
        ? "Via relay · not on their phone yet"
        : "Not connected · queue encrypted";
    if (record.private) {
      e.chatMeta.textContent += " · private (key required)";
    }
    m.innerHTML = renderMessages(msgsFor(activeChatId));
    m.scrollTop = renderedChatId !== activeChatId || nearBottom
      ? m.scrollHeight : keepScroll;
    renderedChatId = activeChatId;
    // Private people stay gated: no composing until their key is saved.
    const locked = !!record.private &&
      !(state.peerKeys || {})[peerIdOfChat(activeChatId)];
    e.input.disabled = locked;
    e.send.disabled = locked;
    for (const b of [e.mic, e.attach, e.camera, e.airdrop])
      b.disabled = locked;
    e.input.placeholder = locked
      ? "Private — enter their key in Settings" : "Message";
    syncComposer();
  }
  function renderPrivate() {
    const m = state.privateMode;
    e.privToggle.checked = !!(m?.enabled);
    e.privKey.textContent = m
      ? normalizePrivateKey(m.key) || m.key : "—";
    e.privShare.value = m
      ? formatShareCode(state.identity.peerId, m.key) || "" : "";
    e.privRotate.disabled = !m;
    e.privCopy.disabled = !m;
    e.privQrBtn.disabled = !m;
    if (!m) {
      e.privQrWrap.hidden = true;
      e.privQrBtn.textContent = "Show QR";
      e.privQrBtn.setAttribute("aria-expanded", "false");
      e.privQr.innerHTML = "";
    } else if (!e.privQrWrap.hidden) {
      e.privQr.innerHTML = qrSvg(e.privShare.value,
        "PlaneChat share code QR — contains your private key");
    }
    if (!e.privStatus.dataset.sticky) {
      e.privStatus.textContent = m?.enabled
        ? isLegacyPrivateKey(m.key)
          ? "Private: legacy 5-digit key required. " +
            "Rotate for a 10-character key."
          : "Private: 10-character key required."
        : "Private off: anyone nearby can message you.";
    }
  }
  function renderAll() {
    applyTheme();
    if (e.pairStatus) e.pairStatus.textContent = e.status.textContent;
    renderQueue(); renderBle(); renderChat();
    renderPrivate(); renderProfileBtn();
  }
  function renderProfileBtn() {
    const id = state.identity || {};
    e.profileBtnAvatar.textContent = initialsFor(id.name);
    e.profileBtnAvatar.style.background = colorForPeer(
      { id: id.peerId, name: id.name, color: id.color });
  }

  // Liquid Glass profile sheet: first open chooses the username,
  // avatar colour and private mode; Profile button reopens it as
  // settings. First open has no Cancel — Save is the way in.
  let sheetColor = PROFILE_COLORS[0];
  let sheetFirst = false;
  function renderSheetPreview() {
    e.sheetAvatar.textContent = initialsFor(e.sheetName.value);
    e.sheetAvatar.style.background = sheetColor;
    e.sheetColors.innerHTML = PROFILE_COLORS.map((c) =>
      `<button class=swatch data-color="${c}" ` +
      `style="background:${c}" aria-label="Avatar colour ${c}" ` +
      `aria-pressed="${c === sheetColor}"></button>`).join("");
    e.sheetKey.disabled = !e.sheetPrivate.checked;
  }
  const BLUEFY_KEY = "planechat.bluefyDismissedAt";
  function openBluefy() {
    const copy = bluefyCopy(support);
    e.bluefyTitle.textContent = copy.title;
    e.bluefyText.textContent = copy.text;
    e.bluefy.hidden = false;
    requestAnimationFrame(() => e.bluefy.classList.add("open"));
    setTimeout(() => e.bluefyStore.focus(), 60);
  }
  function closeBluefy() {
    try { localStorage.setItem(BLUEFY_KEY, String(Date.now())); }
    catch { /* private mode storage may refuse */ }
    e.bluefy.classList.remove("open");
    setTimeout(() => { e.bluefy.hidden = true; }, 180);
    if (profileNeedsSetup(state.identity)) openProfile(true);
  }
  const GUIDE_KEY = "planechat.relayGuide";
  let guide = normalizeRelayGuide(null);
  try { guide = normalizeRelayGuide(
    JSON.parse(localStorage.getItem(GUIDE_KEY))); } catch { /* ignore */ }
  let guideMode = "onboard";
  function saveGuide() {
    try { localStorage.setItem(GUIDE_KEY, JSON.stringify(guide)); }
    catch { /* ignore */ }
    e.relaySkippedWarn.hidden = !(guide.skipped && !guide.completed);
  }
  function renderGuide() {
    for (const b of document.querySelectorAll("[data-guide-device]"))
      b.setAttribute("aria-pressed",
        String(b.dataset.guideDevice === guide.device));
    e.guideList.innerHTML = relayGuideSteps(guide.device).map((st) =>
      `<label class="guide-item${guide.done[st.id] ? " done" : ""}">` +
      `<input type="checkbox" data-guide-step="${st.id}"` +
      `${guide.done[st.id] ? " checked" : ""}>` +
      `<span><b>${escapeHtml(st.title)}</b>` +
      `<span>${escapeHtml(st.body)}</span></span></label>`).join("");
    const prog = relayGuideProgress(guide);
    e.guideBar.style.width = `${prog.percent}%`;
    e.guideProgress.setAttribute("aria-valuenow", prog.percent);
    e.guideProgressText.textContent =
      `${prog.count} of ${prog.total} done · ${prog.percent}%`;
    e.guideDone.disabled = !prog.complete;
    e.guideDone.textContent = prog.complete
      ? (guideMode === "onboard" ? "Continue" : "Done")
      : "Tick every step to continue";
    updateGuideStatus();
  }
  function updateGuideStatus() {
    if (!e.guideStatus) return;
    const ready = bleState?.status === "ready" &&
      bleState.peer?.hardwareRelay;
    if (ready && (!guide.done.connect || guide.skipped)) {
      guide.done.connect = true; guide.skipped = false; saveGuide();
      if (!e.guideStep.hidden) renderGuide();
    }
    e.guideStatus.textContent = ready
      ? `Connected to relay ✓ — now test with a friend.`
      : relayStatusLabel(bleState);
    e.relaySkippedWarn.hidden = !(guide.skipped && !guide.completed);
  }
  function showGuide(mode) {
    guideMode = mode;
    e.profileStep.hidden = true; e.pairStep.hidden = true;
    e.profileActions.hidden = true; e.guideStep.hidden = false;
    e.guideWarn.hidden = true; e.guideActions.hidden = false;
    e.sheetTitle.textContent = "Relay setup";
    e.profileSub.textContent = mode === "onboard"
      ? "Step 2 of 3 · ESP32/Pi relay"
      : "ESP32/Pi relay · needed for web-to-web";
    renderGuide();
    e.sheet.hidden = false;
    requestAnimationFrame(() => e.sheet.classList.add("open"));
  }
  function finishGuide() {
    if (guideMode === "onboard") {
      e.guideStep.hidden = true; e.pairStep.hidden = false;
      e.sheetTitle.textContent = "Pair nearby";
      e.profileSub.textContent = support.available
        ? "Step 3 of 3 · Bluetooth pairing" : support.message;
      e.pairStatus.textContent = e.status.textContent;
      e.onboardPair.focus();
    } else closeProfile();
  }
  function openProfile(first = false) {
    sheetFirst = first;
    const id = state.identity || {};
    e.sheetTitle.textContent = first
      ? "Username" : "Profile & settings";
    e.sheetName.value = first && id.name === "PlaneChat user"
      ? "" : id.name || "";
    sheetColor = isProfileColor(id.color) ? id.color
      : colorForPeer({ id: id.peerId, name: id.name });
    e.sheetPrivate.checked = !!state.privateMode?.enabled;
    e.sheetKey.value = "";
    e.sheetKey.placeholder = state.privateMode
      ? `Keep key ${normalizePrivateKey(state.privateMode.key) ||
          state.privateMode.key}, or type a new one`
      : "Leave blank to generate one";
    e.sheetHint.textContent = first
      ? "Nearby people can message you."
      : "";
    e.sheetCancel.hidden = first;
    e.profileStep.hidden = false; e.pairStep.hidden = true;
    e.guideStep.hidden = true;
    e.profileActions.hidden = false;
    e.sheetSave.textContent = first ? "Continue" : "Save";
    e.profileSub.textContent = first
      ? "Step 1 of 3 · How nearby people see you."
      : "How nearby people see you.";
    renderSheetPreview();
    e.sheet.hidden = false;
    requestAnimationFrame(() => e.sheet.classList.add("open"));
    setTimeout(() => e.sheetName.focus(), 60);
  }
  function closeProfile() {
    if (sheetFirst) return; // onboarding: finish via Skip/Done
    sheetFirst = false;
    e.profileBtn.focus();
    e.sheet.classList.remove("open");
    setTimeout(() => { e.sheet.hidden = true; }, 180);
  }
  async function saveProfile() {
    const check = validateProfile({ name: e.sheetName.value,
      color: sheetColor,
      key: e.sheetPrivate.checked ? e.sheetKey.value : "" });
    if (!check.ok) {
      e.sheetHint.textContent = check.error;
      (/key/i.test(check.error) ? e.sheetKey : e.sheetName).focus();
      return;
    }
    try {
      if (e.sheetPrivate.checked) {
        if (check.key && check.key !== state.privateMode?.key) {
          await ensurePrivateKey(!!state.privateMode, check.key);
        } else if (!state.privateMode) await ensurePrivateKey(false);
        else if (!state.privateMode.enabled) {
          state.privateMode.enabled = true;
          delete e.privStatus.dataset.sticky;
          ble?.refreshPrivateHello().catch(() => {});
        }
      } else if (state.privateMode?.enabled) {
        state.privateMode.enabled = false;
        delete e.privStatus.dataset.sticky;
        ble?.refreshPrivateHello().catch(() => {});
      }
    } catch (err) {
      e.sheetHint.textContent = `Private mode failed: ${err.message}`;
      return;
    }
    const wasFirst = sheetFirst;
    state.identity = { ...state.identity, name: check.name,
                       color: check.color, setup: true };
    ble?.setIdentity(state.identity);
    ble?.refreshPrivateHello().catch(() => {}); // broadcast new name
    if (wasFirst) showGuide("onboard");
    else closeProfile();
    if (!wasFirst) sheetFirst = false;
    log(`Profile saved: ${check.name}` +
      `${state.privateMode?.enabled
        ? `, private (key ${state.privateMode.key})` : ""}.`);
    renderAll(); persist(); // username cached on-device now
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
    const text = e.input.value.trim().slice(0, 4000);
    if (!text || !activeChatId) return;
    const chatId = activeChatId;
    const msg = { id: makeId("out"), dir: "out", text,
                  status: "queued", via: null, time: nowTime(), ts: Date.now() };
    msgsFor(chatId).push(msg);
    buzz(HAPTIC.send);
    e.input.value = ""; syncComposer();
    delete state.drafts[chatId];
    const via = reachableVia(chatId);
    const queuedAhead = queue.list().some((e) => e.peerId === chatId);
    if (via && !queuedAhead) {
      renderChat(); persistSoon();
      deliver(msg, chatId, via);
    } else {
      if (!queue.enqueue({ qid: msg.id, peerId: chatId,
                           msgId: msg.id, text }) && !queue.has(msg.id)) {
        e.queue.textContent =
          "Queue full — reconnect, then resend.";
      }
      renderChat(); renderQueue(); persistSoon();
      if (via) flushQueue(true);
    }
  }

  function openChat(chatId) {
    buzz(HAPTIC.tap);
    activeChatId = chatId;
    const rec = peerRecord(chatId);
    if (rec) rec.unread = 0;
    document.body.classList.add("thread-open");
    setSettings(false);
    e.input.value = state.drafts[chatId] || "";
    renderBle(); renderChat(); persistSoon();
    const record = peerRecord(chatId);
    if (record?.private &&
        !(state.peerKeys || {})[peerIdOfChat(chatId)]) {
      e.privStatus.dataset.sticky = "1";
      e.privStatus.textContent =
        `${record.name} is private — enter their key ` +
        "or share code to message them.";
      renderPrivate(); setSettings(true);
      e.peerCode.scrollIntoView?.({ block: "center" });
      if (!coarse()) e.peerCode.focus();
    } else if (!coarse()) e.input.focus();
  }

  function upsertPeer({ peerId, name, deviceName, identified, relay,
                        viaRelay, color, rssi, distanceM, app,
                        private: priv, privateKnown }) {
    const chatId = chatIdFor(peerId);
    const list = state.peers || (state.peers = []);
    const existing = list.find((p) => p.id === chatId);
    const record = {
      id: chatId, name, deviceName: deviceName || "",
      identified: !!identified, relay: !!relay, viaRelay: !!viaRelay,
      ...(app ? { app } : {}),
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
      // Hardware relay is not a person: no peer record, no chat
      // auto-open. Its directory people are upserted below.
      const chatId = next.peer.hardwareRelay
        ? null
        : upsertPeer({ ...next.peer, privateKnown: true });
      if (next.peer.hardwareRelay &&
          isHardwareRelayPeer(peerRecord(activeChatId))) {
        activeChatId = null;
      }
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
        if (!activeChatId && chatId) {
          activeChatId = chatId;
          e.input.value = state.drafts[chatId] || "";
        }
        persistSoon();
        flushQueue(true);
      }
    }
    renderBle(); renderChat(); renderQueue();
  }

  function onBleMessage({ id, text, peer, from }) {
    if (from && isHardwareRelayPeer(from)) {
      return;
    }
    const relayed = from && from.peerId !== peer.peerId;
    const chatId = upsertPeer(relayed
      ? { peerId: from.peerId, name: from.name, identified: true,
          viaRelay: true, deviceName: `via ${peer.name} relay` }
      : { ...peer, privateKnown: true });
    const msgs = msgsFor(chatId);
    if (msgs.some((m) => m.id === id)) return;
    msgs.push({
      id, dir: "in", text, status: "delivered",
      via: relayed ? "Bluetooth relay" : "Bluetooth",
      time: nowTime(), ts: Date.now(),
    });
    if (!activeChatId) activeChatId = chatId;
    const viewing = chatId === activeChatId &&
      document.body.classList.contains("thread-open");
    if (!viewing) {
      const rec = peerRecord(chatId);
      if (rec && !rec.muted) {
        rec.unread = (rec.unread || 0) + 1;
        buzz(HAPTIC.received);
      }
    }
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
        e.privStatus.dataset.sticky = "1";
        e.privStatus.textContent = {
          "needs-key": "Private peer: paste their code/key.",
          authed: "Private mode: your key was accepted.",
          rejected: `Private mode: key rejected${ev.retryAfterMs
            ? ` — cooldown ${Math.ceil(ev.retryAfterMs / 1000)}s` : ""}.`,
          "inbound-authed": "Private mode: peer proved your key.",
          "inbound-rejected":
            "Private: dropped bad-key message.",
        }[ev.kind] || e.privStatus.textContent;
        renderPrivate();
      },
    });
    bleState = ble.state();
  }

  async function ensurePrivateKey(rotate = false, chosenKey = null) {
    // Setting/rotating an own key: new format only, normalised
    // before PBKDF2/storage/display (legacy keys are peer-only).
    const key = normalizePrivateKey(chosenKey || generatePrivateKey());
    if (!isValidPrivateKey(key)) {
      throw new Error("key must be 10 letters/digits");
    }
    const salt = randomHex(16);
    const challenge = randomHex(16);
    const verifier = await derivePrivateVerifier(key, salt);
    state.privateMode = { enabled: true, key, salt, verifier, challenge };
    e.privStatus.dataset.sticky = "1";
    e.privStatus.textContent = rotate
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
    e.attachInput.value = ""; e.cameraInput.value = "";
    e.handoffPanel.hidden = true;
    e.handoffActions.innerHTML = "";
    e.handoffNote.textContent = "";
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
      time: nowTime(), ts: Date.now(),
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
        e.handoffNote.textContent =
          "Share cancelled — nothing was handed off.";
        return; // keep panel open so they can retry/cancel
      }
      e.handoffNote.textContent =
        `Share failed (${err.message}). Try the Shortcut, or ` +
        "share the file from Photos/Files/gallery instead.";
      return;
    }
    closeHandoff();
  }
  function openHandoff(file) {
    const kind = mediaKind(file);
    if (!kind) {
      log("Not a photo/video — PlaneChat only " +
        "hands off photos/videos this way.");
      e.attachInput.value = ""; e.cameraInput.value = "";
      return;
    }
    pendingFile = file;
    const plan = handoffPlan({
      platform, canShareFiles: canShareFile(file) });
    e.handoffTitle.textContent =
      `${kind === "photo" ? "Photo" : "Video"}: ${file.name}` +
      `${formatBytes(file.size) ? ` (${formatBytes(file.size)})` : ""}`;
    e.handoffActions.innerHTML = plan.actions.map((a) =>
      `<button data-handoff="${escapeHtml(a.id)}"` +
      `${a.id === plan.primary ? ' class=primary' : ""}` +
      `${a.disabled ? " disabled" : ""}>${escapeHtml(a.label)}</button>`,
    ).join("");
    e.handoffNote.textContent =
      plan.actions.map((a) => a.note).join(" ");
    e.handoffPanel.hidden = false;
    e.handoffPanel.scrollIntoView?.({ block: "nearest" });
  }

  // Wiring
  on(e.attach,"click", () => {
    const open = e.attachMenu.hidden;
    e.attachMenu.hidden = !open;
    e.attach.setAttribute("aria-expanded", String(open));
  });
  const closeAttach = () => { e.attachMenu.hidden = true;
    e.attach.setAttribute("aria-expanded", "false"); };
  const pickFile = (input) => { closeAttach(); input.click(); };
  on(document,"pointerdown", (ev) => {
    if (!e.attachMenu.hidden &&
        !ev.target.closest("#attachMenu,#attachBtn")) closeAttach();
    if (document.body.classList.contains("settings") && e.sheet.hidden &&
        e.bluefy.hidden &&
        !ev.target.closest(".settings-only,#profileBtn,#composeBtn"))
      setSettings(false);
  });
  on(e.attachPhoto,"click", () => pickFile(e.attachInput));
  on(e.attachCamera,"click", () => pickFile(e.cameraInput));
  on(e.camera,"click", () => pickFile(e.cameraInput));
  on(e.airdrop,"click", () => pickFile(e.attachInput));
  for (const input of [e.attachInput, e.cameraInput]) {
    on(input,"change", () => {
      const file = input.files?.[0];
      if (file) openHandoff(file);
    });
  }
  on(e.mic,"click", () => {
    const SR = window.SpeechRecognition || window.webkitSpeechRecognition;
    if (!SR) {
      e.chatMeta.textContent =
        "Dictation unavailable here.";
      return;
    }
    const rec = new SR();
    rec.lang = "en-AU";
    rec.onresult = (ev) => {
      e.input.value = [...ev.results].map((r) => r[0].transcript).join(" ");
      e.input.dispatchEvent(new Event("input"));
    };
    rec.start();
  });
  on(e.handoffActions,"click", (ev) => {
    const btn = ev.target.closest("button[data-handoff]");
    if (btn && !btn.disabled) runHandoff(btn.dataset.handoff);
  });
  on(e.handoffCancel,"click", closeHandoff);
  on(e.pair,"click", async () => {
    if (!ble) return;
    try { await ble.pair({ acceptAllDevices: e.acceptAll.checked }); }
    catch (err) { log(err.message); renderBle(); }
  });
  on(e.disconnect,"click", async () => {
    await ble?.disconnect();
  });
  on(e.relayConnect,"click", async () => {
    if (!ble) return;
    try { await ble.pair({ relayOnly: true }); }
    catch (err) { log(err.message); renderBle(); }
  });
  on(e.relayDisconnect,"click", async () => {
    if (bleState.peer?.hardwareRelay) await ble?.disconnect();
  });
  on(e.reconnect,"click", async () => {
    try { await ble?.reconnect(); }
    catch (err) { log(err.message); renderBle(); }
  });
  on(e.granted,"click", async (ev) => {
    const btn = ev.target.closest("button[data-granted]");
    const entry = btn && grantedDevices[Number(btn.dataset.granted)];
    if (!entry || !ble) return;
    try { await ble.connectDevice(entry.device); }
    catch (err) { log(err.message); renderBle(); }
  });
  on(e.peers,"click", (ev) => {
    const btn = ev.target.closest("button[data-open]");
    if (btn) openChat(btn.dataset.open);
  });
  on(e.bluefyContinue,"click", closeBluefy);
  on(e.bluefyStore,"click", () => {
    try { localStorage.setItem(BLUEFY_KEY, String(Date.now())); }
    catch { /* ignore */ }
    e.bluefyNote.textContent =
      "Copy the link below, paste in Bluefy.";
  });
  on(e.bluefyCopy,"click", async () => {
    const link = location.href;
    try { await navigator.clipboard.writeText(link); }
    catch {
      const t = document.createElement("textarea");
      t.value = link; document.body.append(t); t.select();
      document.execCommand("copy"); t.remove();
    }
    e.bluefyNote.textContent = "Copied — paste in Bluefy.";
    e.bluefyCopy.textContent = "Link copied ✓";
  });
  on(e.bluefy,"click", (ev) => {
    if (ev.target === e.bluefy) closeBluefy();
  });
  on(e.profileBtn,"click", () =>
    setSettings(!document.body.classList.contains("settings")));
  on(e.compose,"click", () => { setSettings(true);
    e.radar.scrollIntoView?.({ block: "center" }); });
  on(e.settingsDone,"click", () => { setSettings(false); e.profileBtn.focus(); });
  on(e.back,"click", () => {
    document.body.classList.remove("thread-open"); renderChatList();
  });
  on(e.edit,"click", () => {
    const onEdit = document.body.classList.toggle("editing");
    e.edit.textContent = onEdit ? "Done" : "Edit";
    e.edit.setAttribute("aria-pressed", String(onEdit));
  });
  on(e.search,"input", renderChatList);
  on(e.searchClear,"click", () => {
    e.search.value = ""; renderChatList(); e.search.focus();
  });
  on(e.recentList,"click", (ev) => {
    const btn = ev.target.closest("button[data-open]");
    if (btn) openChat(btn.dataset.open);
  });
  for (const btn of themeBtns) {
    on(btn,"click", () => {
      state.prefs = { ...state.prefs,
        theme: normalizeThemePref(btn.dataset.themePref) };
      buzz(HAPTIC.tap);
      applyTheme(); persistSoon();
    });
  }
  on(e.hapticsToggle,"change", () => {
    state.prefs = { ...state.prefs, haptics: e.hapticsToggle.checked };
    buzz(HAPTIC.success); // confirms if just turned on
    persistSoon();
  });
  on(e.privQrBtn,"click", () => {
    const show = e.privQrWrap.hidden;
    e.privQrWrap.hidden = !show;
    e.privQrBtn.textContent = show ? "Hide QR" : "Show QR";
    e.privQrBtn.setAttribute("aria-expanded", String(show));
    if (show) {
      e.privQr.innerHTML = qrSvg(e.privShare.value,
        "PlaneChat share code QR — contains your private key");
      e.privQrWrap.scrollIntoView?.({ block: "nearest" });
    }
  });
  // Per-message retry for queued messages.
  on(e.messages,"click", (ev) => {
    const btn = ev.target.closest("button[data-retry-msg]");
    if (!btn || !activeChatId) return;
    const msg = msgsFor(activeChatId)
      .find((m) => m.id === btn.dataset.retryMsg);
    if (!canRetryMessage(msg)) return;
    buzz(HAPTIC.tap);
    if (!queue.has(msg.id)) {
      queue.enqueue({ qid: msg.id, peerId: activeChatId,
                      msgId: msg.id, text: msg.text });
    }
    renderQueue(); persistSoon();
    flushQueue(true); // force: ignore backoff for a manual retry
  });
  // List swipe: left reveals Mute/Delete, right toggles unread.
  // Edit-mode tap deletes the conversation (peer stays Nearby).
  let swipe = null, suppressClick = 0;
  on(e.chatList,"pointerdown", (ev) => {
    swipe = { x: ev.clientX, y: ev.clientY,
              row: ev.target.closest(".crow") };
  });
  on(e.chatList,"pointermove", (ev) => {
    if (!swipe?.row) return;
    const dx = ev.clientX - swipe.x;
    if (Math.abs(dx) < 8 || Math.abs(ev.clientY - swipe.y) > Math.abs(dx))
      return;
    const main = swipe.row.querySelector(".crow-main");
    main.classList.add("dragging");
    const base = swipe.row.classList.contains("swiped") ? -164 : 0;
    main.style.transform =
      `translateX(${Math.max(-164, Math.min(72, base + dx))}px)`;
  });
  const endSwipe = (ev) => {
    if (!swipe?.row) return;
    const dx = ev.clientX - swipe.x, dy = ev.clientY - swipe.y;
    const row = swipe.row; swipe = null;
    const main = row.querySelector(".crow-main");
    main.classList.remove("dragging"); main.style.transform = "";
    if (Math.abs(dy) > Math.abs(dx) || Math.abs(dx) < 48) return;
    suppressClick = Date.now() + 350;
    if (dx < -48) { row.classList.add("swiped"); buzz(HAPTIC.tap); }
    else {
      row.classList.remove("swiped");
      const rec = peerRecord(row.dataset.row);
      if (rec) { rec.unread = rec.unread ? 0 : 1; buzz(HAPTIC.tap);
        renderChatList(); persistSoon(); }
    }
  };
  on(e.chatList,"pointerup", endSwipe);
  on(e.chatList,"pointercancel", endSwipe);
  on(e.chatList,"click", (ev) => {
    if (Date.now() < suppressClick) return;
    const del = ev.target.closest("[data-del]");
    const mute = ev.target.closest("[data-mute]");
    const open = ev.target.closest("[data-open]");
    if (mute) {
      const rec = peerRecord(mute.dataset.mute);
      if (rec) { rec.muted = !rec.muted; if (rec.muted) rec.unread = 0; }
      renderChatList(); persistSoon(); return;
    }
    if (del || (open && document.body.classList.contains("editing"))) {
      const id = (del || open).dataset.del || open.dataset.open;
      delete state.messages[id]; delete state.drafts[id];
      const rec = peerRecord(id);
      if (rec) rec.unread = 0;
      if (activeChatId === id) {
        activeChatId = null;
        document.body.classList.remove("thread-open");
      }
      renderAll(); persistSoon(); return;
    }
    if (open) {
      if (open.closest(".crow")?.classList.contains("swiped")) {
        open.closest(".crow").classList.remove("swiped"); return;
      }
      openChat(open.dataset.open);
    }
  });
  // Thread swipe-left reveals per-message times (Messages-style).
  let tx = null, revealTimer = null;
  const chatPanel = document.querySelector(".chat");
  on(e.messages,"pointerdown", (ev) => { tx = ev.clientX;
    clearTimeout(revealTimer); });
  on(e.messages,"pointermove", (ev) => {
    if (tx === null) return;
    if (tx < 28 && ev.clientX > tx) { // edge swipe-back drag
      chatPanel.style.transition = "none";
      chatPanel.style.transform =
        `translateX(${Math.max(0, ev.clientX - tx)}px)`; }
    else if (tx - ev.clientX > 24)
      e.messages.classList.add("reveal");
  });
  const unreveal = (ev) => {
    const back = tx !== null && tx < 28 && ev.clientX - tx > 80 &&
      innerWidth < 760;
    tx = null; chatPanel.style.transform = "";
    chatPanel.style.transition = "";
    if (back) { document.body.classList.remove("thread-open");
      renderChatList(); }
    revealTimer = setTimeout(() =>
      e.messages.classList.remove("reveal"), 1200);
  };
  on(e.messages,"pointerup", unreveal);
  on(e.messages,"pointercancel", unreveal);
  on(e.editProfile,"click", () => { setSettings(false); openProfile(false); });
  on(e.onboardPair,"click", () => e.pair.click());
  on(e.onboardDone,"click", () => { sheetFirst = false; closeProfile(); });
  on(e.relayGuideBtn,"click", () => { setSettings(false); showGuide("settings"); });
  on(e.guideList,"change", (ev) => {
    const id = ev.target.dataset?.guideStep;
    if (!id) return;
    guide.done[id] = ev.target.checked;
    if (relayGuideProgress(guide).complete) {
      guide.completed = true; guide.skipped = false;
    }
    saveGuide(); renderGuide();
  });
  for (const b of document.querySelectorAll("[data-guide-device]"))
    on(b,"click", () => {
      if (guide.device !== b.dataset.guideDevice) guide.done.install = false;
      guide.device = b.dataset.guideDevice;
      guide.done.choose = true; saveGuide(); renderGuide();
    });
  on(e.guideConnect,"click", () => e.relayConnect.click());
  on(e.guideDone,"click", () => {
    guide.completed = true; guide.skipped = false;
    saveGuide(); finishGuide();
  });
  on(e.guideSkip,"click", () => {
    e.guideWarnText.textContent = "⚠️ " + RELAY_SKIP_WARNING;
    e.guideWarn.hidden = false; e.guideActions.hidden = true;
    e.guideSkipBack.focus();
  });
  on(e.guideSkipBack,"click", () => {
    e.guideWarn.hidden = true; e.guideActions.hidden = false;
  });
  on(e.guideSkipConfirm,"click", () => {
    guide.skipped = true; guide.completed = false;
    saveGuide(); finishGuide();
  });
  on(e.sheetCancel,"click", closeProfile);
  on(e.sheetSave,"click", saveProfile);
  on(e.sheetName,"input", renderSheetPreview);
  on(e.sheetPrivate,"change", renderSheetPreview);
  on(e.sheetColors,"click", (ev) => {
    const btn = ev.target.closest("button[data-color]");
    if (btn) { sheetColor = btn.dataset.color; renderSheetPreview(); }
  });
  on(e.sheet,"click", (ev) => {
    if (ev.target === e.sheet) closeProfile();
  });
  on(document,"keydown", (ev) => {
    if (ev.key === "Tab" && (!e.sheet.hidden || !e.bluefy.hidden)) {
      const f = [...(e.bluefy.hidden ? e.sheet : e.bluefy)
        .querySelectorAll("button,input,a")]
        .filter((x) => !x.disabled && x.getClientRects().length);
      const a = document.activeElement;
      if (f.length && (ev.shiftKey ? a === f[0]
          : a === f.at(-1) || !f.includes(a))) {
        ev.preventDefault(); (ev.shiftKey ? f.at(-1) : f[0]).focus();
      }
    }
    const action = shortcutAction(ev, {
      bluefyOpen: !e.bluefy.hidden,
      sheetOpen: !e.sheet.hidden,
      attachOpen: !e.attachMenu.hidden,
      settingsOpen: document.body.classList.contains("settings"),
      threadOpen: document.body.classList.contains("thread-open"),
      searchActive: document.activeElement === e.search ||
        !!e.search.value,
    });
    if (!action) return;
    ev.preventDefault();
    if (action === "search") {
      setSettings(false);
      document.body.classList.remove("thread-open");
      e.search.focus(); e.search.select();
    } else if (action === "close-bluefy") closeBluefy();
    else if (action === "close-sheet") {
      if (!e.guideWarn.hidden) { e.guideWarn.hidden = true;
        e.guideActions.hidden = false; e.guideSkip.focus(); }
      else closeProfile();
    }
    else if (action === "close-attach") { closeAttach(); e.attach.focus(); } else if (action === "close-settings") setSettings(false);
    else if (action === "back") {
      document.body.classList.remove("thread-open");
      renderChatList();
    } else if (action === "clear-search") {
      e.search.value = ""; renderChatList(); e.search.blur();
    }
  });
  on(e.composer,"submit", (ev) => {
    ev.preventDefault();
    sendCurrent();
  });
  on(e.input,"input", () => {
    syncComposer();
    if (!activeChatId) return;
    if (e.input.value) state.drafts[activeChatId] = e.input.value;
    else delete state.drafts[activeChatId];
    persistSoon();
  });
  on(e.retry,"click", () => flushQueue(true));
  on(e.privToggle,"change", async () => {
    try {
      if (e.privToggle.checked) {
        if (state.privateMode) {
          state.privateMode.enabled = true;
          delete e.privStatus.dataset.sticky;
          renderPrivate(); persistSoon();
          ble?.refreshPrivateHello().catch(() => {});
        } else await ensurePrivateKey(false);
      } else if (state.privateMode) {
        state.privateMode.enabled = false;
        delete e.privStatus.dataset.sticky;
        renderPrivate(); persistSoon();
        ble?.refreshPrivateHello().catch(() => {});
      }
    } catch (err) {
      e.privStatus.textContent = `Private mode failed: ${err.message}`;
      e.privToggle.checked = false;
    }
  });
  on(e.privRotate,"click", async () => {
    try { await ensurePrivateKey(true); }
    catch (err) {
      e.privStatus.textContent = `Rotate failed: ${err.message}`;
    }
  });
  on(e.privCopy,"click", async () => {
    const code = e.privShare.value;
    if (!code) return;
    e.privStatus.dataset.sticky = "1";
    let copied = false;
    try {
      await navigator.clipboard.writeText(code);
      copied = true;
    } catch {
      e.privShare.select();
      try { copied = document.execCommand("copy"); } catch { /* manual */ }
    }
    if (copied) {
      buzz(HAPTIC.success);
      e.privStatus.textContent =
        "Share code copied — contains your key.";
      e.privCopy.textContent = "Copied ✓";
      setTimeout(() => { e.privCopy.textContent = "Copy share code"; },
        1600);
    } else {
      e.privStatus.textContent = "Copy failed — copy the code manually.";
    }
  });
  on(e.peerCodeSave,"click", async () => {
    const parsed = parseShareCode(e.peerCode.value);
    e.privStatus.dataset.sticky = "1";
    if (!parsed) {
      e.privStatus.textContent =
        "Not a share code, 10-character key, or legacy 5-digit key.";
      return;
    }
    const target = parsed.peerId || peerIdOfChat(activeChatId);
    if (!target) {
      e.privStatus.textContent =
        "Open their chat, or paste full code.";
      return;
    }
    state.peerKeys ||= {};
    state.peerKeys[target] = parsed.key;
    e.peerCode.value = "";
    e.privStatus.textContent =
      `Key saved for ${target} (encrypted on this device).`;
    persistSoon(); renderAll();
    ble?.authenticate().catch(() => {});
    flushQueue(true);
  });
  on(e.clear,"click", async () => {
    if (!window.confirm(
      "Clear all PlaneChat data? Chats, drafts, " +
      "queue, identity and keys are wiped.")) return;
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
    e.log.innerHTML = "";
    e.input.value = "";
    delete e.privStatus.dataset.sticky;
    createBle();
    renderAll(); renderCrypto(); persistSoon();
    openProfile(true);
  });

  const fitViewport = () => visualViewport && // keyboard vs dvh on iOS
    document.documentElement.style.setProperty(
      "--app-h", `${visualViewport.height}px`);
  visualViewport?.addEventListener("resize", fitViewport);
  fitViewport();
  const flushSave = () => {
    if (saveTimer) { clearTimeout(saveTimer); saveTimer = null; persist(); }
  };
  on(window,"pagehide", flushSave);
  on(document,"visibilitychange", () => {
    if (document.visibilityState === "hidden") flushSave();
    else {
      syncWakeLock();
      if (ble && bleState.hasDevice && !bleState.userDisconnected &&
          bleState.status === "disconnected") {
        log("Reconnecting…");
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
    log("Saved data unreadable; starting fresh.");
  }
  createBle();
  if (support.available) {
    const radio = await ble.availability();
    if (radio === false) log("Bluetooth appears off.");
    navigator.bluetooth?.addEventListener?.(
      "availabilitychanged", (ev) => {
        log(ev.value ? "Bluetooth radio is on."
          : "Bluetooth off — queue encrypted.");
      });
    grantedDevices = await ble.listGrantedDevices();
    if (grantedDevices.length) {
      log(`${grantedDevices.length} paired device(s) found.`);
    }
  } else {
    log(support.message);
  }
  renderAll(); renderCrypto();
  let bluefyDismissed = 0;
  try { bluefyDismissed = Number(localStorage.getItem(BLUEFY_KEY)) || 0; }
  catch { /* ignore */ }
  if (shouldShowBluefy(support, bluefyDismissed)) openBluefy();
  else if (profileNeedsSetup(state.identity)) openProfile(true);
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
