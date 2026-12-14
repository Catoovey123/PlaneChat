import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  RELAY_SKIP_WARNING, relayGuideSteps, normalizeRelayGuide,
  relayGuideProgress,
} from "../apps/web/js/relay-guide.js";

const web = new URL("../apps/web/", import.meta.url).pathname;
const index = readFileSync(web + "index.html", "utf8");
const app = readFileSync(web + "js/app.js", "utf8");

test("guide steps: choose, install, power, connect, test", () => {
  assert.deepEqual(relayGuideSteps("esp32").map((s) => s.id),
    ["choose", "install", "power", "connect", "test"]);
  assert.match(relayGuideSteps("esp32")[1].body, /Flash|firmware/);
  assert.match(relayGuideSteps("pi")[1].body, /Pi relay service/);
  assert.match(relayGuideSteps("pi")[2].body, /PlaneChat Relay/);
});

test("progress and state normalisation", () => {
  const s = normalizeRelayGuide({ device: "pi",
    done: { choose: 1, install: 1, bogus: 1 }, skipped: true });
  assert.equal(s.device, "pi");
  assert.deepEqual(relayGuideProgress(s),
    { count: 2, total: 5, percent: 40, complete: false });
  const full = normalizeRelayGuide({ done: Object.fromEntries(
    relayGuideSteps().map((x) => [x.id, true])) });
  assert.equal(relayGuideProgress(full).complete, true);
  assert.equal(normalizeRelayGuide(null).device, "esp32");
});

test("skip warning says web won't work without relay", () => {
  assert.match(RELAY_SKIP_WARNING, /won't work/);
  assert.match(RELAY_SKIP_WARNING, /two Bluefy\/web phones can't see/);
  assert.match(RELAY_SKIP_WARNING, /Settings/);
});

test("web onboarding has guide step, skip confirm, settings entry", () => {
  assert.match(index, /Step 1 of 3/);
  assert.match(index, /Step 2 of 3 · Set up your ESP32\/Pi relay/);
  assert.match(index, /Step 3 of 3/);
  assert.match(index, /id="guideSkipConfirm"/);
  assert.match(index, /Skip anyway — I understand it won't work/);
  assert.match(index, /id="relayGuideBtn"/);
  assert.match(index, /id="guideProgress"/);
  assert.match(app, /showGuide\("onboard"\)/);
  assert.match(app, /showGuide\("settings"\)/);
  assert.match(app, /RELAY_SKIP_WARNING/);
});
