import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  renderMessages, renderChats, receiptLabel, stampLabel,
} from "../apps/web/js/app.js";
import { sanitizeState } from "../apps/web/js/storage.js";

const web = new URL("../apps/web/", import.meta.url).pathname;
const index = readFileSync(web + "index.html", "utf8");
const css = readFileSync(web + "css/app.css", "utf8");

test("bubbles: grouping, tail class only on last, stamp, receipt", () => {
  const now = Date.now();
  const html = renderMessages([
    { dir: "in", text: "hi", time: "9:41 AM", ts: now },
    { dir: "in", text: "there", time: "9:41 AM", ts: now },
    { dir: "out", text: "yo", status: "delivered", time: "9:42 AM", ts: now },
    { dir: "out", text: "<b>x</b>", status: "delivered", time: "9:42 AM", ts: now },
  ]);
  assert.match(html, /mrow in first/);
  assert.match(html, /mrow in last/);
  assert.match(html, /msg out last/);
  assert.match(html, /<b>Today<\/b> 9:41 AM/);
  assert.equal((html.match(/class="receipt"/g) || []).length, 1);
  assert.match(html, />Delivered</);
  assert.ok(!html.includes("<b>x</b>"));
  assert.match(html, /class="stime">9:42 AM/); // swipe-reveal time
});

test("receipts: Delivered/Read/Queued honest, stamp days", () => {
  assert.equal(receiptLabel({ status: "delivered" }), "Delivered");
  assert.equal(receiptLabel({ status: "delivered", readAt: 1 }), "Read");
  assert.match(receiptLabel({ status: "queued" }), /Queued/);
  const noon = new Date(2026, 11, 13, 12);
  assert.match(stampLabel({ ts: noon.getTime(), time: "12:00 PM" }, noon),
    /^Today /);
  assert.match(stampLabel(
    { ts: noon.getTime() - 864e5, time: "12:00 PM" }, noon), /^Yesterday /);
});

test("chat list: preview, unread dot, sort, search, escaping", () => {
  const peers = [
    { id: "pc:a", name: "<Ana>", lastSeen: 1 },
    { id: "pc:b", name: "Ben", lastSeen: 2, unread: 3 },
  ];
  const msgs = {
    "pc:a": [{ dir: "out", text: "see you", time: "9:00 AM", ts: 10 }],
    "pc:b": [{ dir: "in", text: "gate 4", time: "9:05 AM", ts: 20 }],
  };
  const html = renderChats(peers, msgs, "pc:b", "");
  assert.ok(html.indexOf("Ben") < html.indexOf("Ana"), "newest first");
  assert.match(html, /class="dot badge"[^>]*>3</); // unread count badge
  assert.match(html, /You: see you/);
  assert.match(html, /9:05 AM/);
  assert.ok(!html.includes("<Ana>"));
  assert.match(renderChats(peers, msgs, null, "gate"), /Ben/);
  assert.ok(!renderChats(peers, msgs, null, "gate").includes("Ana"));
  assert.match(html, /data-mute=/); // swipe actions
  assert.match(html, /data-del=/);
});

test("main UI pure list+thread; everything else behind menu", () => {
  const settingsAt = index.indexOf("settings-only");
  assert.ok(index.indexOf('id="chatList"') < settingsAt);
  for (const id of ["peerList", "radar", "pairBtn", "privateToggle",
                    "editProfileBtn", "bleLog", "queueStatus"]) {
    assert.ok(index.indexOf(`id="${id}"`) > settingsAt,
      `#${id} behind avatar/settings menu`);
  }
  for (const id of ["searchInput", "composeBtn", "editBtn", "backBtn",
                    "threadAvatar", "typing", "attachBtn", "cameraBtn",
                    "micBtn", "sendBtn", "airdropBtn", "attachMenu"]) {
    assert.ok(index.includes(`id="${id}"`), `index has #${id}`);
  }
  assert.match(index, />Messages</);
  assert.ok(!/iMessage|/.test(index), "no Apple trademarks in UI");
});

test("Messages look: SF, dark/light, tails, typing, composer, slide", () => {
  assert.match(css, /"SF Pro Text",-apple-system/);
  assert.match(css, /prefers-color-scheme:dark/);
  assert.match(css, /--bin:#26262a/);
  assert.match(css, /\.msg\.out\{background:linear-gradient/);
  assert.match(css, /clip-path:polygon/); // bubble tails
  assert.match(css, /\.typing span/);
  assert.match(css, /@keyframes tblink/);
  assert.match(css, /\.composer\.has-text \.sendbtn/);
  assert.match(css, /body\.thread-open \.chat\{transform:none\}/);
  assert.match(css, /translateX\(100%\)/); // thread slides over list
  assert.match(css, /\.crow\.swiped \.crow-main/); // list swipe
  assert.match(css, /\.messages\.reveal \.mrow/); // thread swipe times
  assert.match(css, /inset 0 1px 0 rgba\(255,255,255,\.75\)/); // specular
  assert.match(css, /--sp:cubic-bezier\(\.32,1\.45/); // spring
});

test("ts/readAt/unread/muted survive storage sanitize", () => {
  const s = sanitizeState({
    messages: { "pc:a": [{ id: "m1", dir: "out", text: "hi",
      status: "delivered", time: "9:00 AM", ts: 123, readAt: 456 }] },
    peers: [{ id: "pc:a", name: "Ana", unread: 2, muted: true }],
  });
  assert.equal(s.messages["pc:a"][0].ts, 123);
  assert.equal(s.messages["pc:a"][0].readAt, 456);
  assert.equal(s.peers[0].unread, 2);
  assert.equal(s.peers[0].muted, true);
});
