import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  qrMatrix, qrSvg, QR_MAX_BYTES, lastSeenLabel, recentPeers,
  matchesChatQuery, unreadTotal, badgeLabel, connectionPill,
  normalizeThemePref, resolveTheme, haptic, shortcutAction,
  chatListEmpty, canRetryMessage,
} from "../apps/web/js/qol.js";
import { renderChats, renderMessages, renderRecent } from
  "../apps/web/js/app.js";
import { sanitizeState, emptyState } from "../apps/web/js/storage.js";

const web = new URL("../apps/web/", import.meta.url).pathname;
const index = readFileSync(web + "index.html", "utf8");
const css = readFileSync(web + "css/app.css", "utf8");

// Independent QR decode: rebuild the function-module map, read the
// zigzag, unmask (mask 0), deinterleave, require zero Reed-Solomon
// syndrome per block, and parse the byte-mode payload back out.
const QR_EC = [0, 10, 16, 26, 18, 24, 16];
const QR_BL = [0, 1, 1, 1, 2, 2, 4];
const QR_TOT = [0, 26, 44, 70, 100, 134, 172];
const QR_AL = [[], [], [6, 18], [6, 22], [6, 26], [6, 30], [6, 34]];
function qrDecode(text) {
  const qr = qrMatrix(text);
  assert.ok(qr, `matrix for ${text.slice(0, 24)}`);
  const { version: v, size, modules: m } = qr;
  assert.equal(size, 17 + 4 * v);
  const func = Array.from({ length: size }, () => Array(size).fill(false));
  const mark = (x, y) => {
    if (x >= 0 && x < size && y >= 0 && y < size) func[y][x] = true;
  };
  for (let i = 0; i < size; i += 1) { mark(6, i); mark(i, 6); }
  for (const [cx, cy] of [[3, 3], [size - 4, 3], [3, size - 4]]) {
    for (let dy = -4; dy <= 4; dy += 1) {
      for (let dx = -4; dx <= 4; dx += 1) mark(cx + dx, cy + dy);
    }
  }
  for (const cy of QR_AL[v]) for (const cx of QR_AL[v]) {
    if ((cx === 6 && cy === 6) || (cx === 6 && cy === size - 7) ||
        (cx === size - 7 && cy === 6)) continue;
    for (let dy = -2; dy <= 2; dy += 1) {
      for (let dx = -2; dx <= 2; dx += 1) mark(cx + dx, cy + dy);
    }
  }
  for (let i = 0; i <= 5; i += 1) mark(8, i);
  mark(8, 7); mark(8, 8); mark(7, 8);
  for (let i = 9; i < 15; i += 1) mark(14 - i, 8);
  for (let i = 0; i < 8; i += 1) mark(size - 1 - i, 8);
  for (let i = 8; i < 15; i += 1) mark(8, size - 15 + i);
  mark(8, size - 8); // dark module
  const bits = [];
  for (let right = size - 1; right >= 1; right -= 2) {
    if (right === 6) right = 5;
    for (let vert = 0; vert < size; vert += 1) {
      for (let j = 0; j < 2; j += 1) {
        const x = right - j;
        const y = ((right + 1) & 2) === 0 ? size - 1 - vert : vert;
        if (!func[y][x]) {
          let dark = m[y][x];
          if ((x + y) % 2 === 0) dark = !dark;
          bits.push(dark ? 1 : 0);
        }
      }
    }
  }
  const cw = [];
  for (let i = 0; i + 8 <= bits.length; i += 8) {
    cw.push(bits.slice(i, i + 8).reduce((a, b) => (a << 1) | b, 0));
  }
  assert.equal(cw.length, QR_TOT[v], "codeword count");
  const dataCw = QR_TOT[v] - QR_EC[v] * QR_BL[v];
  const blocks = Array.from({ length: QR_BL[v] }, () => []);
  const ecs = Array.from({ length: QR_BL[v] }, () => []);
  cw.slice(0, dataCw).forEach((c, i) => blocks[i % QR_BL[v]].push(c));
  cw.slice(dataCw).forEach((c, i) => ecs[i % QR_BL[v]].push(c));
  // Reed-Solomon syndrome must be zero for data+EC of every block.
  const exp = new Uint8Array(512), log = new Uint8Array(256);
  for (let i = 0, x = 1; i < 255; i += 1) {
    exp[i] = x; log[x] = i; x <<= 1; if (x & 0x100) x ^= 0x11d;
  }
  for (let i = 255; i < 512; i += 1) exp[i] = exp[i - 255];
  const mul = (a, b) => (a && b) ? exp[log[a] + log[b]] : 0;
  const divisor = [...Array(QR_EC[v] - 1).fill(0), 1];
  let root = 1;
  for (let i = 0; i < QR_EC[v]; i += 1) {
    for (let j = 0; j < divisor.length; j += 1) {
      divisor[j] = mul(divisor[j], root);
      if (j + 1 < divisor.length) divisor[j] ^= divisor[j + 1];
    }
    root = mul(root, 2);
  }
  blocks.forEach((block, b) => {
    const rem = Array(divisor.length).fill(0);
    for (const byte of [...block, ...ecs[b]]) {
      const factor = byte ^ rem.shift();
      rem.push(0);
      divisor.forEach((coef, i) => { rem[i] ^= mul(coef, factor); });
    }
    assert.deepEqual(rem, Array(divisor.length).fill(0),
      `RS syndrome block ${b}`);
  });
  const dbits = blocks.flat()
    .flatMap((c) => [...Array(8)].map((_, i) => (c >> (7 - i)) & 1));
  const take = (n) => {
    let x = 0;
    for (let i = 0; i < n; i += 1) x = (x << 1) | dbits.shift();
    return x;
  };
  assert.equal(take(4), 0b0100, "byte mode");
  const len = take(8);
  const payload = String.fromCharCode(
    ...Array.from({ length: len }, () => take(8)));
  assert.equal(payload, text, "payload round-trips");
  return qr;
}

test("QR share code: valid matrix, format bits, payload, limits", () => {
  const qr = qrDecode("PLANECHAT1:peer-abc123XYZ9:A7K9QX2M4P");
  // Format info for EC level M, mask 0 is a known constant.
  const pos = [[8, 0], [8, 1], [8, 2], [8, 3], [8, 4], [8, 5], [8, 7],
    [8, 8], [7, 8], [5, 8], [4, 8], [3, 8], [2, 8], [1, 8], [0, 8]];
  let fmt = 0;
  pos.forEach(([x, y], i) => { if (qr.modules[y][x]) fmt |= 1 << i; });
  assert.equal(fmt.toString(2).padStart(15, "0"), "101010000010010");
  assert.equal(qr.modules[qr.size - 8][8], true, "dark module");
  assert.equal(qr.modules[0][0], true, "finder corner");
  assert.equal(qr.modules[1][1], false, "finder separator ring");
  qrDecode("A"); // V1
  // Longest possible share code: 64-char peer id + 10-char key.
  qrDecode(`PLANECHAT1:${"p".repeat(64)}:0123456789`);
  qrDecode("x".repeat(QR_MAX_BYTES)); // V6-M ceiling
  assert.equal(qrMatrix("x".repeat(QR_MAX_BYTES + 1)), null);
  assert.equal(qrMatrix(""), null);
  const svg = qrSvg("PLANECHAT1:peer-1:A7K9QX2M4P");
  assert.match(svg, /<svg class="qr" viewBox="0 0 \d+ \d+"/);
  assert.match(svg, /fill="#fff"/); // scans in dark mode
  assert.ok(!/https?:/.test(svg), "QR generated locally, no external");
  assert.equal(qrSvg("x".repeat(200)), "");
});

test("last-seen labels + recent peers ordering", () => {
  const now = new Date(2026, 11, 13, 12).getTime();
  assert.equal(lastSeenLabel(0, now), "");
  assert.equal(lastSeenLabel(now - 30e3, now), "Active now");
  assert.equal(lastSeenLabel(now - 5 * 60e3, now), "5m ago");
  assert.equal(lastSeenLabel(now - 3 * 3600e3, now), "3h ago");
  assert.equal(lastSeenLabel(now - 86400e3, now), "Yesterday");
  const recent = recentPeers([
    { id: "a", lastSeen: 100 }, { id: "b", lastSeen: 300 },
    { id: "c", lastSeen: 0 }, { id: "d", lastSeen: 200 },
  ], 2);
  assert.deepEqual(recent.map((p) => p.id), ["b", "d"]);
  const html = renderRecent(
    [{ id: "pc:a", name: "<Ana>", lastSeen: now - 5 * 60e3, unread: 2 }],
    null, now);
  assert.match(html, /Last seen 5m ago/);
  assert.match(html, /recent-unread/);
  assert.ok(!html.includes("<Ana>"));
  assert.match(renderRecent(
    [{ id: "pc:a", name: "Ana", lastSeen: now }], "pc:a", now),
    /Connected now/);
});

test("chat search matches names, message text, every word", () => {
  const peer = { name: "Ana Smith" };
  const msgs = [{ text: "meet at gate 4" }, { text: "bring snacks" }];
  assert.equal(matchesChatQuery(peer, msgs, ""), true);
  assert.equal(matchesChatQuery(peer, msgs, "ana gate"), true);
  assert.equal(matchesChatQuery(peer, msgs, "snacks"), true);
  assert.equal(matchesChatQuery(peer, msgs, "ana window"), false);
  const peers = [{ id: "pc:a", name: "Ana", lastSeen: 1 },
                 { id: "pc:b", name: "Ben", lastSeen: 2 }];
  const all = { "pc:a": [{ dir: "in", text: "gate 4", ts: 5 }],
                "pc:b": [{ dir: "in", text: "window seat", ts: 6 }] };
  assert.match(renderChats(peers, all, null, "window"), /Ben/);
  assert.ok(!renderChats(peers, all, null, "window").includes("Ana"));
});

test("unread badges: count pill, cap, total", () => {
  assert.equal(badgeLabel(0), "");
  assert.equal(badgeLabel(7), "7");
  assert.equal(badgeLabel(150), "99+");
  assert.equal(unreadTotal([{ unread: 2 }, {}, { unread: 3 }]), 5);
  const html = renderChats(
    [{ id: "pc:a", name: "Ana", lastSeen: 1, unread: 150 }], {}, null);
  assert.match(html, /class="dot badge"[^>]*>99\+</);
  assert.match(html, /150 unread/);
});

test("connection pill states", () => {
  assert.deepEqual(connectionPill({ status: "idle" }, false),
    { label: "Bluetooth unavailable", tone: "off" });
  assert.equal(connectionPill({ status: "idle" }).label, "Not connected");
  assert.equal(connectionPill(
    { status: "ready", peer: { name: "Ana" } }).label, "Connected · Ana");
  assert.equal(connectionPill({ status: "ready",
    peer: { name: "PlaneChat Relay", hardwareRelay: true } }).label,
    "Connected · relay");
  assert.equal(connectionPill({ status: "reconnecting" }).tone, "busy");
  assert.match(connectionPill({ status: "disconnected" }).label,
    /queue safe/);
});

test("theme prefs resolve + persist through sanitize", () => {
  assert.equal(normalizeThemePref("dark"), "dark");
  assert.equal(normalizeThemePref("neon"), "system");
  assert.equal(resolveTheme("system", true), "dark");
  assert.equal(resolveTheme("system", false), "light");
  assert.equal(resolveTheme("light", true), "light");
  assert.equal(resolveTheme("dark", false), "dark");
  assert.deepEqual(emptyState().prefs, { theme: "system", haptics: true });
  assert.deepEqual(
    sanitizeState({ prefs: { theme: "dark", haptics: false } }).prefs,
    { theme: "dark", haptics: false });
  assert.deepEqual(
    sanitizeState({ prefs: { theme: "x", haptics: "yes" } }).prefs,
    { theme: "system", haptics: true });
  assert.match(css, /:root\[data-theme="dark"\]/);
  assert.match(css, /:root\[data-theme="light"\]/);
  assert.match(index, /data-theme-pref="system"/);
  assert.match(index, /id="hapticsToggle"/);
});

test("haptics guarded; shortcuts CmdK/Esc layering", () => {
  let got = null;
  assert.equal(haptic({ vibrate: (p) => { got = p; return true; } }, 10),
    true);
  assert.equal(got, 10);
  assert.equal(haptic({}, 10), false);
  assert.equal(haptic(null, 10), false);
  assert.equal(haptic({ vibrate: () => { throw new Error("x"); } }, 10),
    false);
  assert.equal(haptic({ vibrate: () => true }, 10, false), false);
  assert.equal(shortcutAction({ key: "k", metaKey: true }), "search");
  assert.equal(shortcutAction({ key: "K", ctrlKey: true }), "search");
  assert.equal(shortcutAction({ key: "k" }), null);
  assert.equal(shortcutAction({ key: "k", metaKey: true },
    { sheetOpen: true }), null, "no search behind onboarding sheet");
  assert.equal(shortcutAction({ key: "Escape" },
    { sheetOpen: true, threadOpen: true }), "close-sheet");
  assert.equal(shortcutAction({ key: "Escape" },
    { settingsOpen: true, threadOpen: true }), "close-settings");
  assert.equal(shortcutAction({ key: "Escape" },
    { threadOpen: true }), "back");
  assert.equal(shortcutAction({ key: "Escape" },
    { searchActive: true }), "clear-search");
  assert.equal(shortcutAction({ key: "Escape" }, {}), null);
  // Enter sends via the composer form submit.
  assert.match(index, /<form id="composer"/);
  assert.match(index, /id="sendBtn" type="submit"/);
});

test("empty states + per-message retry", () => {
  assert.match(chatListEmpty("", 0).title, /No conversations yet/);
  assert.match(chatListEmpty("gate", 3).title, /No results/);
  assert.match(chatListEmpty("gate", 3).body, /gate/);
  assert.equal(canRetryMessage({ dir: "out", status: "queued" }), true);
  assert.equal(canRetryMessage({ dir: "out", status: "delivered" }), false);
  assert.equal(canRetryMessage({ dir: "in", status: "queued" }), false);
  const html = renderMessages([
    { id: "m1", dir: "out", text: "hi", status: "queued", ts: Date.now() },
    { id: "m2", dir: "out", text: "yo", status: "delivered",
      ts: Date.now() },
  ]);
  assert.match(html, /data-retry-msg="m1">Retry now</);
  assert.ok(!html.includes('data-retry-msg="m2"'));
  assert.match(renderMessages([]), /No messages yet\. Say hello/);
});

test("QoL controls present, settings-only where they belong", () => {
  for (const id of ["connPill", "searchClearBtn", "chatEmptyTitle",
                    "recentList", "privateQrBtn", "privateQrWrap",
                    "privateCopyBtn"]) {
    assert.ok(index.includes(`id="${id}"`), `index has #${id}`);
  }
  const settingsAt = index.indexOf("settings-only");
  for (const id of ["recentList", "hapticsToggle", "privateQrBtn"]) {
    assert.ok(index.indexOf(`id="${id}"`) > settingsAt,
      `#${id} behind settings menu`);
  }
  assert.ok(index.indexOf('id="connPill"') < settingsAt,
    "connection pill on main list");
  assert.match(css, /\.conn-pill\.on/);
  assert.match(css, /\.segmented button\[aria-pressed="true"\]/);
  assert.match(css, /\.qr-wrap \.qr/);
});
