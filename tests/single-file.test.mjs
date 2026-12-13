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
  assert.ok(!/https?:\/\//.test(html), "no external URLs");
  assert.ok(!/<(?:script|link|img|iframe)[^>]+(?:src|href)=/.test(html));
  assert.equal((html.match(/<script>/g) || []).length, 1);
  assert.ok(html.includes(SERVICE_UUID));
  assert.match(html, /requestDevice/);
  assert.match(html, /Bluefy/);
  assert.match(html, /cannot advertise itself/);
  assert.match(html, /Private mode/);
  assert.match(html, /5-digit/);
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

test("PWA + deploy drop + web mirror", () => {
  const manifest = JSON.parse(
    readFileSync(webRoot + "manifest.webmanifest", "utf8"));
  assert.equal(manifest.name, "PlaneChat");
  assert.ok(manifest.icons.some((i) => i.sizes === "512x512"));
  for (const rel of ["sw.js", "vercel.json", "icons/icon-192.png",
                     "icons/icon-512.png", "icons/icon.svg",
                     "deploy/index.html", "deploy/planechat.html",
                     "deploy/manifest.webmanifest", "deploy/sw.js",
                     "deploy/vercel.json"]) {
    assert.ok(existsSync(webRoot + rel), `exists ${rel}`);
  }
  assert.equal(readFileSync(webRoot + "deploy/planechat.html", "utf8"), html);
  assert.match(readFileSync(webRoot + "deploy/index.html", "utf8"),
               /manifest\.webmanifest/);
  // web/ mirror matches apps/web canonical files.
  for (const rel of ["planechat.html", "index.html", "js/app.js",
                     "js/protocol.js", "css/app.css", "sw.js",
                     "manifest.webmanifest"]) {
    assert.equal(readFileSync(repoRoot + "web/" + rel, "utf8"),
                 readFileSync(webRoot + rel, "utf8"), `mirror ${rel}`);
  }
});

test("index ids match app.js lookups; no external resources", async () => {
  const index = readFileSync(webRoot + "index.html", "utf8");
  const app = readFileSync(webRoot + "js/app.js", "utf8");
  const ids = [...app.matchAll(/\$\("([A-Za-z]+)"\)/g)].map((m) => m[1]);
  assert.ok(ids.length >= 15);
  for (const id of new Set(ids)) {
    assert.ok(index.includes(`id="${id}"`), `index has #${id}`);
  }
  assert.ok(!/https?:\/\//.test(index));
  const { renderPeers, renderMessages, escapeHtml, receiptLabel } =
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
