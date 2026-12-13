import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  PROFILE_COLORS, initialsFor, colorForPeer, signalLevel,
  distanceLabel, profileNeedsSetup, validateProfile, renderPeers,
} from "../apps/web/js/app.js";
import { sanitizeState } from "../apps/web/js/storage.js";

const web = new URL("../apps/web/", import.meta.url).pathname;
const root = new URL("..", import.meta.url).pathname;
const index = readFileSync(web + "index.html", "utf8");
const css = readFileSync(web + "css/app.css", "utf8");

test("profile: initials, colours, first-open gate, validation", () => {
  assert.equal(initialsFor("Caspar Toovey"), "CT");
  assert.equal(initialsFor("  madonna "), "M");
  assert.equal(initialsFor(""), "P");
  assert.ok(PROFILE_COLORS.includes(colorForPeer({ id: "pc:a" })));
  assert.equal(colorForPeer({ id: "pc:a", color: "#FF2D55" }), "#ff2d55");
  assert.equal(colorForPeer({ id: "pc:a", color: "red" }),
               colorForPeer({ id: "pc:a" }));
  assert.equal(profileNeedsSetup(null), true);
  assert.equal(profileNeedsSetup({ name: "Caspar" }), true);
  assert.equal(profileNeedsSetup({ name: "Caspar", setup: true }), false);
  assert.deepEqual(
    validateProfile({ name: " Caspar ", color: "#34C759", key: "" }),
    { ok: true, name: "Caspar", key: null, color: "#34c759" });
  assert.equal(validateProfile({ name: "Caspar", key: "12345" }).key,
               "12345");
  assert.equal(validateProfile({ name: " ", key: "" }).ok, false);
  assert.equal(validateProfile({ name: "Caspar", key: "1234" }).ok, false);
  assert.equal(validateProfile({ name: "Caspar", key: "1234a" }).ok, false);
  assert.equal(validateProfile({ name: "Caspar", color: "x" }).color,
               PROFILE_COLORS[0]);
});

test("profile + peer signal fields survive storage sanitize", () => {
  const state = sanitizeState({
    identity: { peerId: "peer-1", name: "Caspar",
                color: "#AF52DE", setup: true },
    peers: [{ id: "pc:peer-2", name: "Dahlia", color: "#ff9500",
              rssi: -61, distanceM: 3.4, viaRelay: true },
            { id: "pc:peer-3", name: "Bad", color: "nope",
              rssi: "loud", distanceM: -2 }],
  });
  assert.equal(state.identity.color, "#af52de");
  assert.equal(state.identity.setup, true);
  assert.equal(state.peers[0].rssi, -61);
  assert.equal(state.peers[0].viaRelay, true);
  assert.equal(state.peers[1].color, undefined);
  assert.equal(state.peers[1].rssi, undefined);
  assert.equal(state.peers[1].distanceM, undefined);
});

test("nearby: signal bars + distance labels are honest about source", () => {
  assert.equal(signalLevel({ rssi: -50 }), 4);
  assert.equal(signalLevel({ rssi: -70 }), 2);
  assert.equal(signalLevel({ rssi: -90 }), 1);
  assert.equal(signalLevel({}, true), 4);
  assert.equal(signalLevel({ viaRelay: true }), 2);
  assert.equal(distanceLabel({ distanceM: 0.4 }), "Right here");
  assert.equal(distanceLabel({ distanceM: 12.6 }), "~13 m away");
  assert.match(distanceLabel({ rssi: -79 }), /^~\d+ m away$/);
  assert.equal(distanceLabel({}, true), "Connected");
  assert.equal(distanceLabel({ viaRelay: true }), "Nearby · via relay");
  assert.equal(distanceLabel({}), "Seen nearby");
});

test("nearby circles: tap to message, private still gated, escaped", () => {
  const html = renderPeers([
    { id: "pc:peer-1", name: "<Dahlia>", viaRelay: true },
    { id: "pc:peer-2", name: "Sam", private: { salt: "a" } },
  ], "pc:peer-2", "pc:peer-1");
  assert.match(html, /data-open="pc:peer-1"/);
  assert.match(html, /class="person active"/);
  assert.match(html, /Nearby · via relay/);
  assert.match(html, /private · key required/);
  assert.match(html, /class="bars"/);
  assert.match(html, /--i:1/);
  assert.ok(!html.includes("<Dahlia>"));
  assert.equal(renderPeers([], null, null), "");
});

test("sheet + radar + Apple Messages look in source", () => {
  for (const id of ["profileSheet", "profileName", "profileColors",
                    "profilePrivate", "profileKey", "profileSave",
                    "profileBtn", "radar", "radarHint", "peerList"]) {
    assert.ok(index.includes(`id="${id}"`), `index has #${id}`);
  }
  assert.match(index, /Step 1 of 2/);
  assert.match(index, /Step 2 of 2/);
  assert.match(index, /settings-only/);
  assert.match(index, /Private mode/);
  assert.match(index, /5-digit key \(optional\)/);
  assert.match(index, /cannot\s+advertise itself/);
  assert.match(css, /-apple-system/);
  assert.match(css, /#007aff/); // iMessage blue
  assert.match(css, /--bin:#e9e9eb/); // iMessage grey bubble
  assert.match(css, /backdrop-filter:blur\(24px\) saturate\(180%\)/);
  assert.match(css, /@keyframes pop/);
  assert.match(css, /@keyframes radar/);
  assert.match(css, /prefers-reduced-motion:reduce/);
  assert.match(css, /safe-area-inset-bottom/);
  assert.match(css, /button,input\{min-height:44px\}/);
  assert.match(css, /\.sheet\{[^}]*border-radius:26px 26px 0 0/);
});

test("root index is the deploy drop, both under the size budget", () => {
  const deploy = readFileSync(web + "deploy/index.html", "utf8");
  assert.equal(readFileSync(root + "index.html", "utf8"), deploy);
  assert.ok(Buffer.byteLength(deploy) < 110000,
            `root/deploy size ${Buffer.byteLength(deploy)}`);
  assert.ok(Buffer.byteLength(
    readFileSync(web + "planechat.html", "utf8")) < 110000);
});
