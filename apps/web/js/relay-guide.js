// Interactive ESP32/Pi relay setup guide (web).
// Web/Bluefy cannot advertise, so two web phones cannot see each
// other: they need a hardware relay (or a nearby native app).
// Skipping is allowed, but only after this warning is confirmed.
// Native/Linux apps show the same guide as optional, no warning.

export const RELAY_SKIP_WARNING =
  "Without a relay (or a nearby native PlaneChat app) the web " +
  "version won't work: two Bluefy/web phones can't see each " +
  "other, because web Bluetooth cannot advertise. Messages " +
  "will just queue. You can set up a relay later in " +
  "Settings → Bluetooth relay.";

export const RELAY_GUIDE_DEVICES = {
  esp32: {
    label: "ESP32",
    install: "Flash the PlaneChat ESP32 relay firmware " +
      "(hardware/esp32/relay in the repo) to an ESP32 DevKit.",
    power: "Power it by USB-C (or its battery + switch). " +
      "It should advertise as “PlaneChat Relay”.",
  },
  pi: {
    label: "Raspberry Pi",
    install: "Install the PlaneChat Pi relay service " +
      "(hardware/raspberry-pi/relay in the repo) and " +
      "enable Bluetooth.",
    power: "Power the Pi and wait for it to boot. It should " +
      "advertise as “PlaneChat Relay”.",
  },
};

export function relayGuideSteps(device = "esp32") {
  const d = RELAY_GUIDE_DEVICES[device] || RELAY_GUIDE_DEVICES.esp32;
  return [
    { id: "choose", title: `Choose your relay: ${d.label}`,
      body: "One relay serves everyone nearby. Pick ESP32 " +
        "(cheapest, battery-friendly) or Raspberry Pi." },
    { id: "install", title: device === "pi"
        ? "Install the relay service" : "Flash the relay firmware",
      body: d.install },
    { id: "power", title: "Power it on", body: d.power },
    { id: "connect", title: "Connect from PlaneChat",
      body: "Tap Connect to relay below and pick " +
        "“PlaneChat Relay” in the Bluetooth picker." },
    { id: "test", title: "Test it",
      body: "Check the status says connected, then get a " +
        "friend on the same relay to appear in Nearby " +
        "and send a hello." },
  ];
}

export const RELAY_GUIDE_IDS = relayGuideSteps().map((s) => s.id);

export function normalizeRelayGuide(raw) {
  const device = raw?.device === "pi" ? "pi" : "esp32";
  const done = {};
  for (const id of RELAY_GUIDE_IDS) done[id] = !!raw?.done?.[id];
  return { device, done, skipped: !!raw?.skipped,
           completed: !!raw?.completed };
}

export function relayGuideProgress(state) {
  const s = normalizeRelayGuide(state);
  const count = RELAY_GUIDE_IDS.filter((id) => s.done[id]).length;
  return { count, total: RELAY_GUIDE_IDS.length,
           percent: Math.round(count / RELAY_GUIDE_IDS.length * 100),
           complete: count === RELAY_GUIDE_IDS.length };
}
