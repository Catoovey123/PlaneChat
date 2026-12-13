import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import vm from "node:vm";
import {
  buildSingleFile, sha256,
} from "../apps/web/scripts/build-single.mjs";
import { SERVICE_UUID } from "../shared/protocol.js";

const webRoot = new URL("../apps/web/", import.meta.url).pathname;
const repoRoot = new URL("..", import.meta.url).pathname;
const html = readFileSync(webRoot + "planechat.html", "utf8");

test("single file in sync + checksum", () => {
  const { html: fresh, version } = buildSingleFile();
  assert.equal(html, fresh, "planechat.html drifted — run npm run build");
  assert.match(html, new RegExp(`v${version.replace(/\./g, "\\.")}`));
  const sums = readFileSync(webRoot + "SHA256SUMS", "utf8").trim();
  assert.equal(sums, `${sha256(html)}  planechat.html`);
});

test("single file self-contained, honest limits, private mode", () => {
  const urls = html.match(/https?:\/\/[^"'\s]+/g) || [];
  assert.ok(urls.length === 1 && urls[0].includes("apps.apple.com"),
    "only Bluefy App Store link, no external requests");
  assert.ok(!/<(?:script|link|img|iframe)[^>]+(?:src|href)=/.test(html));
  assert.equal((html.match(/<script>/g) || []).length, 1);
  assert.ok(html.includes(SERVICE_UUID));
  assert.match(html, /requestDevice/);
  assert.match(html, /Bluefy/);
  assert.match(html, /cannot advertise itself/);
  assert.match(html, /Private mode/);
  assert.match(html, /10-character key/);
  assert.match(html, /5-digit/); // legacy peer keys still accepted
  assert.match(html, /maxlength=10/);
  assert.match(html, /autocapitalize="characters"/);
  assert.ok(!html.includes("inputmode=numeric"),
    "key inputs are not numeric-only");
  assert.ok(!/sample peer|simulated/i.test(html),
    "no sample/simulated chats in fresh PlaneChat");
});

test("single file JS loads without DOM", () => {
  const match = html.match(/<script>\n([\s\S]*)\n<\/script>/);
  assert.ok(match);
  const script = new vm.Script(match[1]);
  const sandbox = {
    console, setTimeout, clearTimeout, TextEncoder, TextDecoder,
    crypto: globalThis.crypto, navigator: { onLine: true },
    location: { protocol: "file:", hostname: "" },
  };
  sandbox.window = undefined;
  sandbox.document = undefined;
  vm.createContext(sandbox);
  script.runInContext(sandbox);
});

test("PWA + deploy drop (no duplicates)", () => {
  const manifest = JSON.parse(
    readFileSync(webRoot + "manifest.webmanifest", "utf8"));
  assert.equal(manifest.name, "PlaneChat");
  assert.ok(manifest.icons.some((i) => i.sizes === "512x512"));
  for (const rel of ["sw.js", "vercel.json", "icons/icon-192.png",
                     "icons/icon-512.png", "icons/icon.svg",
                     "deploy/index.html",
                     "deploy/manifest.webmanifest", "deploy/sw.js",
                     "deploy/vercel.json"]) {
    assert.ok(existsSync(webRoot + rel), `exists ${rel}`);
  }
  assert.ok(!existsSync(webRoot + "deploy/planechat.html"),
    "no duplicate single file in deploy drop");
  assert.ok(!existsSync(repoRoot + "web"), "no duplicate web/ mirror");
  assert.ok(Buffer.byteLength(html) < 136000,
    `single file size budget (136 KB: raised from 112 KB for the local QR encoder + QoL UI): ${Buffer.byteLength(html)} bytes`);
  assert.match(html, /safe-area-inset-top/);
  assert.match(html, /100dvh/);
  assert.match(readFileSync(webRoot + "deploy/index.html", "utf8"),
               /manifest\.webmanifest/);
});

test("index ids match app.js lookups; no external resources", async () => {
  const index = readFileSync(webRoot + "index.html", "utf8");
  const app = readFileSync(webRoot + "js/app.js", "utf8");
  const block = app.slice(app.indexOf("Object.entries({"),
    app.indexOf("})) e[k]"));
  const ids = [...block.matchAll(/: "([A-Za-z]+)"/g)].map((m) => m[1]);
  assert.ok(ids.length >= 15);
  for (const id of new Set(ids)) {
    assert.ok(index.includes(`id="${id}"`), `index has #${id}`);
  }
  assert.ok((index.match(/https?:\/\//g) || []).length === 1,
    "index: only App Store link");
  const { renderPeers, renderMessages, escapeHtml, receiptLabel,
    shouldShowBluefy, bluefyCopy, BLUEFY_DISMISS_MS } =
    await import("../apps/web/js/app.js");
  const peers = renderPeers(
    [{ id: "pc:phone-1", name: "<Friend>", relay: false,
       identified: true, private: { salt: "a", challenge: "b" } }],
    "pc:phone-1", "pc:phone-1");
  assert.match(peers, /private/);
  assert.ok(!peers.includes("<Friend>"));
  const msgs = renderMessages([
    { dir: "out", text: "<script>x</script>", status: "queued",
      time: "9:00" },
    { dir: "out", text: "hi", status: "delivered",
      storedAtRelay: true, time: "9:01" },
  ]);
  assert.ok(!msgs.includes("<script>x"));
  assert.match(msgs, /Stored at relay/);
  assert.equal(escapeHtml(`a&<b>"'`), "a&amp;&lt;b&gt;&quot;&#39;");
  assert.match(receiptLabel({ status: "queued" }), /Queued/);
});

test("Bluefy popup gating + copy", async () => {
  const { shouldShowBluefy, bluefyCopy, BLUEFY_DISMISS_MS } =
    await import("../apps/web/js/app.js");
  const now = 10 * BLUEFY_DISMISS_MS;
  assert.equal(shouldShowBluefy({ available: true }, 0, now), false);
  assert.equal(shouldShowBluefy({ available: false }, 0, now), true);
  assert.equal(shouldShowBluefy({ available: false }, now - 1000, now),
    false, "dismissed recently: no nag");
  assert.equal(shouldShowBluefy({ available: false },
    now - BLUEFY_DISMISS_MS - 1, now), true, "shows again after a week");
  assert.match(bluefyCopy({ reason: "ios-no-web-bluetooth" }).text,
    /Safari can't use Bluetooth/);
  assert.match(bluefyCopy({ reason: "insecure-context" }).title, /https/);
  for (const id of ["bluefySheet", "bluefyStore", "bluefyCopy",
                    "bluefyContinue"]) {
    assert.ok(html.includes(`id=${id}`), `popup #${id}`);
  }
  assert.match(html, /Get Bluefy — App Store/);
  assert.match(html, /Copy PlaneChat link/);
  assert.match(html, /Continue anyway/);
});

test("onboarding pairing + settings-hidden controls", () => {
  for (const id of ["pairStep", "onboardPairBtn", "onboardDoneBtn",
                    "editProfileBtn"]) {
    assert.ok(html.includes(`id=${id}`), `onboarding #${id}`);
  }
  assert.match(html, /Step 1 of 2/);
  assert.match(html, /Step 2 of 2/);
  assert.match(html, /Pair nearby/);
  assert.match(html, /settings-only/);
  assert.match(html, /Settings/);
});
