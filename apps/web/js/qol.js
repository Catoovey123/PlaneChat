// PlaneChat web quality-of-life helpers: pure logic, no DOM.
// QR share codes, last-seen, search, unread, theme, haptics,
// keyboard shortcuts, connection pill, empty states, retry.

// ---- QR code (byte mode, EC level M, versions 1-6) ------------------
// Local encoder, no library, no network. V6-M holds 106 bytes,
// more than the longest share code (PLANECHAT1: + 64-char peer id
// + 10-char key = 87). Mask 0 always: any mask is valid when the
// format bits name it, so penalty scoring is unnecessary size.
const QR_EC_PER_BLOCK = [0, 10, 16, 26, 18, 24, 16];
const QR_BLOCKS = [0, 1, 1, 1, 2, 2, 4];
const QR_TOTAL_CW = [0, 26, 44, 70, 100, 134, 172];
const QR_ALIGN = [[], [], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34]];
const QR_REMAINDER = [0, 0, 7, 7, 7, 7, 7];
export const QR_MAX_BYTES = 106;

const qrGfExp = new Uint8Array(512);
const qrGfLog = new Uint8Array(256);
for (let i = 0, x = 1; i < 255; i += 1) {
  qrGfExp[i] = x; qrGfLog[x] = i;
  x <<= 1; if (x & 0x100) x ^= 0x11d;
}
for (let i = 255; i < 512; i += 1) qrGfExp[i] = qrGfExp[i - 255];
const qrMul = (a, b) =>
  (a && b) ? qrGfExp[qrGfLog[a] + qrGfLog[b]] : 0;

function qrRsDivisor(degree) {
  const result = [...new Array(degree - 1).fill(0), 1];
  let root = 1;
  for (let i = 0; i < degree; i += 1) {
    for (let j = 0; j < result.length; j += 1) {
      result[j] = qrMul(result[j], root);
      if (j + 1 < result.length) result[j] ^= result[j + 1];
    }
    root = qrMul(root, 2);
  }
  return result;
}
function qrRsRemainder(data, divisor) {
  const result = new Array(divisor.length).fill(0);
  for (const b of data) {
    const factor = b ^ result.shift();
    result.push(0);
    divisor.forEach((coef, i) => { result[i] ^= qrMul(coef, factor); });
  }
  return result;
}
function qrDataCodewords(bytes, version) {
  const dataCw = QR_TOTAL_CW[version] -
    QR_EC_PER_BLOCK[version] * QR_BLOCKS[version];
  const bits = [];
  const push = (value, len) => {
    for (let i = len - 1; i >= 0; i -= 1) bits.push((value >>> i) & 1);
  };
  push(4, 4); // byte mode (0100)
  push(bytes.length, 8); // length (versions <= 9)
  for (const b of bytes) push(b, 8);
  const cap = dataCw * 8;
  push(0, Math.min(4, cap - bits.length)); // terminator
  push(0, (8 - bits.length % 8) % 8); // byte align
  for (let pad = 0xec; bits.length < cap; pad ^= 0xec ^ 0x11) {
    push(pad, 8);
  }
  const out = [];
  for (let i = 0; i < bits.length; i += 8) {
    out.push(bits.slice(i, i + 8).reduce((a, b) => (a << 1) | b, 0));
  }
  return out;
}
function qrInterleaved(bytes, version) {
  const data = qrDataCodewords(bytes, version);
  const blocks = QR_BLOCKS[version];
  const per = data.length / blocks; // equal blocks at V1-6 M
  const divisor = qrRsDivisor(QR_EC_PER_BLOCK[version]);
  const parts = [], ecs = [];
  for (let i = 0; i < blocks; i += 1) {
    const block = data.slice(i * per, (i + 1) * per);
    parts.push(block);
    ecs.push(qrRsRemainder(block, divisor));
  }
  const out = [];
  for (let i = 0; i < per; i += 1) {
    for (const block of parts) out.push(block[i]);
  }
  for (let i = 0; i < divisor.length; i += 1) {
    for (const ec of ecs) out.push(ec[i]);
  }
  return out;
}

// Returns { version, size, modules } (modules[y][x] booleans,
// no quiet zone) or null when the text does not fit V6-M.
export function qrMatrix(text) {
  const bytes = [...new TextEncoder().encode(String(text ?? ""))];
  if (!bytes.length || bytes.length > QR_MAX_BYTES) return null;
  let version = 1;
  while (version <= 6 &&
      12 + bytes.length * 8 >
        (QR_TOTAL_CW[version] -
          QR_EC_PER_BLOCK[version] * QR_BLOCKS[version]) * 8) {
    version += 1;
  }
  if (version > 6) return null;
  const size = 17 + version * 4;
  const modules = Array.from({ length: size },
    () => new Array(size).fill(false));
  const isFunc = Array.from({ length: size },
    () => new Array(size).fill(false));
  const set = (x, y, dark) => {
    if (x >= 0 && x < size && y >= 0 && y < size) {
      modules[y][x] = !!dark; isFunc[y][x] = true;
    }
  };
  for (let i = 0; i < size; i += 1) { // timing
    set(6, i, i % 2 === 0); set(i, 6, i % 2 === 0);
  }
  const finder = (cx, cy) => {
    for (let dy = -4; dy <= 4; dy += 1) {
      for (let dx = -4; dx <= 4; dx += 1) {
        const dist = Math.max(Math.abs(dx), Math.abs(dy));
        set(cx + dx, cy + dy, dist !== 2 && dist !== 4);
      }
    }
  };
  finder(3, 3); finder(size - 4, 3); finder(3, size - 4);
  const align = QR_ALIGN[version];
  for (const cy of align) for (const cx of align) {
    if ((cx === 6 && cy === 6) || (cx === 6 && cy === size - 7) ||
        (cx === size - 7 && cy === 6)) continue;
    for (let dy = -2; dy <= 2; dy += 1) {
      for (let dx = -2; dx <= 2; dx += 1) {
        set(cx + dx, cy + dy,
          Math.max(Math.abs(dx), Math.abs(dy)) !== 1);
      }
    }
  }
  const formatBits = () => { // EC level M (=00), mask 0
    const data = 0;
    let rem = data;
    for (let i = 0; i < 10; i += 1) {
      rem = (rem << 1) ^ ((rem >>> 9) * 0x537);
    }
    const bits = ((data << 10) | rem) ^ 0x5412;
    const bit = (i) => ((bits >>> i) & 1) !== 0;
    for (let i = 0; i <= 5; i += 1) set(8, i, bit(i));
    set(8, 7, bit(6)); set(8, 8, bit(7)); set(7, 8, bit(8));
    for (let i = 9; i < 15; i += 1) set(14 - i, 8, bit(i));
    for (let i = 0; i < 8; i += 1) set(size - 1 - i, 8, bit(i));
    for (let i = 8; i < 15; i += 1) set(8, size - 15 + i, bit(i));
    set(8, size - 8, true); // dark module
  };
  formatBits(); // reserve format modules before data placement
  const codewords = qrInterleaved(bytes, version);
  const totalBits = codewords.length * 8 + QR_REMAINDER[version];
  let bitIndex = 0;
  for (let right = size - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    for (let vert = 0; vert < size; vert += 1) {
      for (let j = 0; j < 2; j += 1) {
        const x = right - j;
        const upward = ((right + 1) & 2) === 0;
        const y = upward ? size - 1 - vert : vert;
        if (!isFunc[y][x] && bitIndex < totalBits) {
          let dark = bitIndex < codewords.length * 8 &&
            ((codewords[bitIndex >>> 3] >>> (7 - (bitIndex & 7))) & 1) !== 0;
          if ((x + y) % 2 === 0) dark = !dark; // mask 0
          modules[y][x] = dark;
          bitIndex += 1;
        }
      }
    }
  }
  formatBits();
  return { version, size, modules };
}

// Inline SVG (quiet zone included, always black on white so it
// scans in dark mode too). "" when the text does not fit.
export function qrSvg(text, label = "Share code QR") {
  const qr = qrMatrix(text);
  if (!qr) return "";
  const quiet = 4, total = qr.size + quiet * 2;
  let path = "";
  qr.modules.forEach((row, y) => {
    for (let x = 0; x < qr.size;) {
      if (!row[x]) { x += 1; continue; }
      let run = 1;
      while (x + run < qr.size && row[x + run]) run += 1;
      path += `M${x + quiet} ${y + quiet}h${run}v1h-${run}z`;
      x += run;
    }
  });
  const esc = String(label).replace(/[&<>"]/g, "");
  return `<svg class="qr" viewBox="0 0 ${total} ${total}" ` +
    `role="img" aria-label="${esc}">` +
    `<rect width="${total}" height="${total}" fill="#fff"/>` +
    `<path d="${path}" fill="#000"/></svg>`;
}

// ---- Last seen / recent peers ---------------------------------------
export function lastSeenLabel(ts, now = Date.now()) {
  if (!Number.isFinite(ts) || ts <= 0) return "";
  const diff = now - ts;
  if (diff < 90e3) return "Active now";
  if (diff < 3600e3) return `${Math.max(1, Math.round(diff / 60e3))}m ago`;
  if (diff < 86400e3) return `${Math.round(diff / 3600e3)}h ago`;
  const d = new Date(ts), today = new Date(now);
  const days = Math.round(
    (new Date(today.getFullYear(), today.getMonth(), today.getDate()) -
     new Date(d.getFullYear(), d.getMonth(), d.getDate())) / 864e5);
  if (days === 1) return "Yesterday";
  if (days > 1 && days < 7) {
    return d.toLocaleDateString("en-AU", { weekday: "long" });
  }
  return d.toLocaleDateString("en-AU",
    { day: "numeric", month: "short" });
}
// Most recently seen first; never-seen (lastSeen 0) excluded.
export function recentPeers(peers, limit = 5) {
  return (peers || [])
    .filter((p) => Number.isFinite(p?.lastSeen) && p.lastSeen > 0)
    .sort((a, b) => b.lastSeen - a.lastSeen)
    .slice(0, Math.max(0, limit));
}

// ---- Chat search: every word must match name or any message --------
export function matchesChatQuery(peer, messages, query, extra = "") {
  const tokens = String(query || "").trim().toLowerCase()
    .split(/\s+/).filter(Boolean);
  if (!tokens.length) return true;
  const hay = [peer?.name || "", extra,
    ...(messages || []).map((m) => m?.text || "")]
    .join("\n").toLowerCase();
  return tokens.every((t) => hay.includes(t));
}

// ---- Unread badges ----------------------------------------------------
export const unreadTotal = (peers) =>
  (peers || []).reduce((n, p) =>
    n + (Number.isFinite(p?.unread) && p.unread > 0 ? p.unread : 0), 0);
export const badgeLabel = (n) =>
  !Number.isFinite(n) || n <= 0 ? "" : n > 99 ? "99+" : String(n);

// ---- Connection status pill ------------------------------------------
export function connectionPill(bleState, bluetoothAvailable = true) {
  if (!bluetoothAvailable) {
    return { label: "Bluetooth unavailable", tone: "off" };
  }
  const peer = bleState?.peer;
  switch (bleState?.status) {
    case "ready":
      return peer?.hardwareRelay
        ? { label: "Connected · relay", tone: "on" }
        : { label: `Connected${peer?.name ? ` · ${peer.name}` : ""}`,
            tone: "on" };
    case "pairing": return { label: "Pick a device…", tone: "busy" };
    case "connecting": case "identifying":
      return { label: "Connecting…", tone: "busy" };
    case "reconnecting":
      return { label: "Reconnecting…", tone: "busy" };
    case "error": return { label: "Connection failed", tone: "off" };
    case "disconnected":
      return { label: "Disconnected · queue safe", tone: "off" };
    default: return { label: "Not connected", tone: "off" };
  }
}

// ---- Theme: system (default) / light / dark --------------------------
export const THEME_PREFS = ["system", "light", "dark"];
export const normalizeThemePref = (v) =>
  THEME_PREFS.includes(v) ? v : "system";
export const resolveTheme = (pref, systemDark) =>
  normalizeThemePref(pref) === "system"
    ? (systemDark ? "dark" : "light") : pref;

// ---- Haptics: guarded, silent no-op where unsupported (iOS Safari
// and Bluefy expose no navigator.vibrate; Android Chrome does). ----
export const HAPTIC = { tap: 10, send: 15, received: [20, 40, 20],
                        success: [12, 30, 12] };
export function haptic(nav, pattern, enabled = true) {
  if (!enabled || typeof nav?.vibrate !== "function") return false;
  try { return nav.vibrate(pattern) !== false; } catch { return false; }
}

// ---- Keyboard shortcuts ----------------------------------------------
// Enter-to-send is the composer form's native submit. This covers
// Cmd/Ctrl+K (search) and Escape layering. Returns an action name
// or null; the caller performs it.
export function shortcutAction(ev, ctx = {}) {
  if (!ev) return null;
  const key = String(ev.key || "");
  if ((ev.metaKey || ev.ctrlKey) && !ev.altKey &&
      key.toLowerCase() === "k") {
    return (ctx.sheetOpen || ctx.bluefyOpen) ? null : "search";
  }
  if (key !== "Escape") return null;
  if (ctx.bluefyOpen) return "close-bluefy";
  if (ctx.sheetOpen) return "close-sheet";
  if (ctx.attachOpen) return "close-attach";
  if (ctx.settingsOpen) return "close-settings";
  if (ctx.threadOpen) return "back";
  if (ctx.searchActive) return "clear-search";
  return null;
}

// ---- Empty states ------------------------------------------------------
export function chatListEmpty(query, peerCount) {
  if (String(query || "").trim()) {
    return { title: "No results",
      body: `Nothing matches “${String(query).trim()}”. ` +
        "Search checks names and message text." };
  }
  return peerCount
    ? { title: "No conversations", body: "Tap compose to find people." }
    : { title: "No conversations yet",
        body: "Tap compose, find a nearby person, and tap them " +
          "to start messaging." };
}

// ---- Per-message retry -------------------------------------------------
export const canRetryMessage = (msg) =>
  !!msg && msg.dir === "out" && msg.status === "queued";
