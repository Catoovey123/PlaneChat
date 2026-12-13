import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  AIRDROP_SHORTCUT_NAME, buildShortcutUrl, detectPlatform,
  mediaKind, formatBytes, handoffPlan, placeholderText,
  shortcutInputText,
} from "../apps/web/js/airdrop.js";
import { renderMessages, receiptLabel } from "../apps/web/js/app.js";
import { sanitizeState, reconcileState } from "../apps/web/js/storage.js";

test("shortcut URL: name encoded, text input, no file bytes", () => {
  const url = buildShortcutUrl("PlaneChat photo: IMG 1.jpg");
  assert.ok(url.startsWith(
    "shortcuts://run-shortcut?name=PlaneChat+AirDrop"));
  assert.match(url, /input=text/);
  assert.match(url, /text=PlaneChat\+photo%3A\+IMG\+1\.jpg/);
  assert.equal(buildShortcutUrl(""),
    "shortcuts://run-shortcut?name=PlaneChat+AirDrop");
  assert.equal(buildShortcutUrl("x", "  "), null);
  assert.equal(AIRDROP_SHORTCUT_NAME, "PlaneChat AirDrop");
  assert.ok(buildShortcutUrl("a".repeat(900)).length < 700);
});

test("platform detection incl. iPad-as-Macintosh", () => {
  assert.equal(detectPlatform("Mozilla iPhone OS"), "ios");
  assert.equal(detectPlatform("Mozilla Macintosh", 5), "ios");
  assert.equal(detectPlatform("Mozilla Macintosh", 0), "mac");
  assert.equal(detectPlatform("Linux Android 14"), "android");
  assert.equal(detectPlatform("Windows NT 10"), "windows");
  assert.equal(detectPlatform(""), "other");
});

test("media kind + bytes", () => {
  assert.equal(mediaKind({ type: "image/jpeg" }), "photo");
  assert.equal(mediaKind({ type: "video/quicktime" }), "video");
  assert.equal(mediaKind({ type: "", name: "a.HEIC" }), "photo");
  assert.equal(mediaKind({ type: "", name: "a.mov" }), "video");
  assert.equal(mediaKind({ type: "application/pdf", name: "a.pdf" }), null);
  assert.equal(mediaKind(null), null);
  assert.equal(formatBytes(512), "512 B");
  assert.equal(formatBytes(2048), "2.0 KB");
  assert.equal(formatBytes(-1), "");
});

test("handoff plan: Apple shortcut first, others labelled not AirDrop", () => {
  const ios = handoffPlan({ platform: "ios", canShareFiles: true });
  assert.equal(ios.primary, "shortcut");
  assert.deepEqual(ios.actions.map((a) => a.id), ["shortcut", "share"]);
  assert.match(ios.actions[0].label, /AirDrop via Shortcut/);
  assert.match(ios.actions[1].label, /Share sheet \(AirDrop\)/);
  const iosNoShare = handoffPlan({ platform: "mac", canShareFiles: false });
  assert.equal(iosNoShare.actions[1].disabled, true);
  const android = handoffPlan({ platform: "android", canShareFiles: true });
  assert.match(android.actions[0].label, /Nearby Share/);
  assert.match(android.actions[0].note, /not AirDrop/);
  const win = handoffPlan({ platform: "windows", canShareFiles: false });
  assert.match(win.actions[0].note, /not AirDrop/);
  assert.equal(win.actions[0].disabled, true);
});

test("placeholder says handed off, never delivered", () => {
  const file = { name: "IMG_1.jpg", type: "image/jpeg", size: 2048 };
  const text = placeholderText(file, "shortcut");
  assert.match(text, /Photo handed off via AirDrop Shortcut/);
  assert.match(text, /IMG_1\.jpg \(2\.0 KB\)/);
  assert.match(text, /can't confirm receipt/);
  assert.ok(!/delivered/i.test(text));
  assert.match(placeholderText(
    { name: "v.mp4", type: "video/mp4", size: 10 }, "share"),
    /Video handed off via share sheet/);
  assert.equal(shortcutInputText(file), "PlaneChat photo: IMG_1.jpg");
  assert.equal(receiptLabel({ status: "handoff" }),
    "Handed off — receipt not confirmed");
  const html = renderMessages([{
    dir: "out", kind: "media-handoff", status: "handoff",
    text: "<b>Photo</b> handed off", time: "9:00",
  }]);
  assert.match(html, /handoff-msg/);
  assert.ok(!html.includes("<b>Photo</b>"));
});

test("handoff placeholder persists, never queues", () => {
  const state = sanitizeState({ messages: { "pc:a": [{
    id: "media-1", dir: "out", kind: "media-handoff",
    text: "Photo handed off via AirDrop Shortcut: a.jpg",
    status: "handoff", via: "AirDrop Shortcut", time: "9:00",
    media: { kind: "photo", name: "a.jpg", type: "image/jpeg",
             size: 123.9, handoff: "shortcut", evil: "<x>" },
  }, {
    id: "media-2", dir: "out", text: "junk media dropped",
    status: "handoff",
    media: { kind: "executable", name: "x", handoff: "nope" },
  }] }, queue: [] });
  const [m, junk] = state.messages["pc:a"];
  assert.equal(m.status, "handoff");
  assert.equal(m.kind, "media-handoff");
  assert.deepEqual(m.media, {
    kind: "photo", name: "a.jpg", type: "image/jpeg",
    size: 123, handoff: "shortcut",
  });
  assert.equal(junk.media, undefined);
  const reconciled = reconcileState(state);
  assert.equal(reconciled.queue.length, 0);
  assert.equal(reconciled.messages["pc:a"][0].status, "handoff");
});

test("web UI + docs wire the handoff honestly", () => {
  const root = new URL("..", import.meta.url).pathname;
  const index = readFileSync(root + "apps/web/index.html", "utf8");
  const app = readFileSync(root + "apps/web/js/app.js", "utf8");
  assert.match(index, /id="attachBtn"/);
  assert.match(index, /accept="image\/\*,video\/\*"/);
  assert.match(index, /PlaneChat AirDrop/);
  assert.match(app, /navigator\.share\(\{\s*files: \[file\]/);
  assert.match(app, /buildShortcutUrl\(shortcutInputText\(file\)\)/);
  const docs = readFileSync(root + "docs/AIRDROP.md", "utf8");
  assert.match(docs, /Select Photos/);
  assert.match(docs, /cannot carry the photo\/video/);
  assert.match(docs, /Bluefy may block/);
  assert.match(docs, /Nearby Share/);
});
