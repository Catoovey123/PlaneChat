import { test } from "node:test";
import assert from "node:assert/strict";
import * as P from "../shared/protocol.js";
import { createTransport, detectBluetooth } from "../apps/web/js/transport.js";
import {
  createDeviceCrypto, createStore, createQueue, emptyState,
  sanitizeState, reconcileState, backoffDelayMs, transition,
} from "../apps/web/js/storage.js";

// Mock PlaneChat peripheral speaking the real protocol.
function mockPeripheral({ privateKey = null, dropFirstChunk = false,
                          relay = true, directory = [] } = {}) {
  const listeners = { notify: null, disconnect: null };
  const received = [];
  const authAttempts = [];
  let nextId = 500;
  let salt = "aa".repeat(16);
  let challenge = "bb".repeat(16);
  let verifier = null;
  let gate = null;
  let authed = false;
  const reassembler = P.createReassembler();
  const ready = (async () => {
    if (privateKey) {
      verifier = await P.derivePrivateVerifier(privateKey, salt);
      gate = P.createPrivateGate({ verifier, salt, challenge });
    }
  })();

  function notify(frame) {
    listeners.notify?.({ target: { value: new DataView(
      frame.buffer, frame.byteOffset, frame.byteLength) } });
  }
  function sendEnvelope(type, env, frameBytes = 182) {
    nextId += 1;
    for (const f of P.chunkMessage({
      type, messageId: nextId, payload: P.encodeEnvelope(env),
      frameBytes })) notify(f);
  }
  async function onWrite(frameBytesIn) {
    await ready;
    const frame = P.decodeFrame(frameBytesIn);
    if (frame.type === P.TYPE.ACK || frame.type === P.TYPE.PONG) return;
    if (frame.type === P.TYPE.PING) {
      notify(P.encodeFrame({ type: P.TYPE.PONG,
        messageId: frame.messageId, payload: new Uint8Array(0) }));
      return;
    }
    if (dropFirstChunk && frame.seq === 0 && frame.total > 1 &&
        !onWrite.dropped) {
      onWrite.dropped = true;
      return; // force NACK resend
    }
    const result = reassembler.push(frame);
    if (result.status === "duplicate") {
      if (frame.type === P.TYPE.CHAT) {
        notify(P.encodeFrame({ type: P.TYPE.ACK,
          messageId: frame.messageId,
          payload: P.encodeAckPayload(P.ACK_STATUS.OK) }));
      }
      return;
    }
    if (result.status === "pending") {
      if (result.sawLast && result.missing.length) {
        notify(P.encodeFrame({ type: P.TYPE.NACK,
          messageId: frame.messageId,
          payload: P.encodeNackPayload(result.missing) }));
      }
      return;
    }
    if (result.status !== "complete") return;
    const env = P.decodeEnvelope(result.payload);
    if (frame.type === P.TYPE.HELLO) {
      sendEnvelope(P.TYPE.WELCOME, P.makeHello({
        kind: "welcome", peerId: "relay-phone-1", name: "Test Phone",
        app: "planechat-native", maxFrame: 182,
        caps: relay ? ["relay"] : [],
        private: privateKey
          ? { required: true, salt, challenge } : null,
        directory,
      }));
      return;
    }
    if (frame.type === P.TYPE.AUTH) {
      const res = gate
        ? await gate.attempt(env.proof, `relay-phone-1:${env.from}`)
        : { ok: true };
      authed = res.ok;
      authAttempts.push(res);
      sendEnvelope(P.TYPE.AUTH_RESULT, {
        kind: "auth-result", v: 1, ok: res.ok,
        reason: res.reason || null, retryAfterMs: res.retryAfterMs || null,
      });
      return;
    }
    if (frame.type === P.TYPE.CHAT) {
      const msg = P.validateChat(env);
      if (privateKey && !authed) {
        const res = await gate.attempt(msg?.auth,
          `relay-phone-1:${msg?.from?.peerId}:${msg?.id}`);
        if (!res.ok) {
          notify(P.encodeFrame({ type: P.TYPE.ACK,
            messageId: frame.messageId,
            payload: P.encodeAckPayload(P.ACK_STATUS.PRIVATE_REJECTED) }));
          return;
        }
      }
      received.push(msg);
      notify(P.encodeFrame({ type: P.TYPE.ACK,
        messageId: frame.messageId,
        payload: P.encodeAckPayload(
          msg.to && msg.to !== "relay-phone-1"
            ? P.ACK_STATUS.STORED_AT_RELAY : P.ACK_STATUS.OK) }));
    }
  }

  const inbox = {
    writeValueWithResponse: async (f) => onWrite(new Uint8Array(f)),
    writeValue: async (f) => onWrite(new Uint8Array(f)),
  };
  const outbox = {
    addEventListener: (name, fn) => { listeners.notify = fn; },
    removeEventListener: () => {},
    startNotifications: async () => {},
  };
  const device = {
    id: "mock-1", name: "PlaneChat Pi",
    gatt: {
      connected: false,
      connect: async () => {
        device.gatt.connected = true;
        return { getPrimaryService: async () => ({
          getCharacteristic: async (uuid) =>
            uuid === P.INBOX_UUID ? inbox : outbox,
        }) };
      },
      disconnect: () => {
        device.gatt.connected = false;
        listeners.disconnect?.();
      },
    },
    addEventListener: (name, fn) => { listeners.disconnect = fn; },
    removeEventListener: () => {},
  };
  return {
    device, received, authAttempts, sendEnvelope,
    bluetooth: {
      requestDevice: async () => device,
      getDevices: async () => [device],
      getAvailability: async () => true,
    },
  };
}

function makeTransport(mock, extra = {}) {
  const messages = [];
  const logs = [];
  const transport = createTransport({
    bluetooth: mock.bluetooth,
    identity: { peerId: "phone-test-1", name: "Caspar" },
    onMessage: (m) => messages.push(m),
    onLog: (l) => logs.push(l),
    ackTimeoutMs: 500, helloTimeoutMs: 500,
    reconnectDelaysMs: [10, 10],
    ...extra,
  });
  return { transport, messages, logs };
}

test("detectBluetooth honest messages", () => {
  assert.equal(detectBluetooth({ nav: {}, isSecureContext: true }).available, false);
  const ios = detectBluetooth({
    nav: { userAgent: "iPhone Safari" }, isSecureContext: true });
  assert.match(ios.message, /Bluefy/);
  const ok = detectBluetooth({
    nav: { bluetooth: { requestDevice() {} }, userAgent: "Chrome" },
    isSecureContext: true });
  assert.equal(ok.available, true);
  const insecure = detectBluetooth({
    nav: { bluetooth: { requestDevice() {} } }, isSecureContext: false });
  assert.equal(insecure.available, false);
});

test("pair, hello/welcome, directory, send + ack, receive", async () => {
  const mock = mockPeripheral({
    directory: [{ peerId: "phone-other-1", name: "Other" }],
  });
  const { transport, messages } = makeTransport(mock);
  const state = await transport.pair();
  assert.equal(state.ready, true);
  assert.equal(state.peer.peerId, "relay-phone-1");
  assert.equal(state.peer.relay, true);
  assert.equal(state.peer.directory[0].peerId, "phone-other-1");
  assert.equal(state.frameBytes, 182);

  const res = await transport.sendChat({ id: "m1", text: "hello plane" });
  assert.equal(res.acked, true);
  assert.equal(mock.received[0].text, "hello plane");

  const relayRes = await transport.sendChat(
    { id: "m2", text: "via relay", to: "phone-other-1" });
  assert.equal(relayRes.storedAtRelay, true);

  mock.sendEnvelope(P.TYPE.CHAT, P.makeChat({
    id: "in1", text: "hi back",
    from: { peerId: "relay-phone-1", name: "Test Phone" },
    to: "phone-test-1",
  }));
  assert.equal(messages.length, 1);
  assert.equal(messages[0].text, "hi back");
  await transport.disconnect();
});

test("long message chunking + NACK resend", async () => {
  const mock = mockPeripheral({ dropFirstChunk: true });
  const { transport } = makeTransport(mock);
  await transport.pair();
  const text = "offline ".repeat(400);
  const res = await transport.sendChat({ id: "big1", text });
  assert.equal(res.acked, true);
  assert.equal(mock.received[0].text, text);
  await transport.disconnect();
});

test("private relay app: legacy key, wrong rejected, right accepted", async () => {
  const mock = mockPeripheral({ privateKey: "12345" });
  let key = "99999";
  const events = [];
  const { transport } = makeTransport(mock, {
    getPeerKey: () => key,
    onPrivateEvent: (e) => events.push(e),
  });
  await transport.pair();
  for (let i = 0; i < 100 &&
       transport.state().authStatus !== "rejected"; i++) {
    await new Promise((r) => setTimeout(r, 20));
  }
  assert.equal(transport.state().authStatus, "rejected");
  await assert.rejects(
    transport.sendChat({ id: "p1", text: "secret" }),
    /Private mode/);
  key = "12345";
  await transport.authenticate();
  for (let i = 0; i < 100 &&
       transport.state().authStatus !== "authenticated"; i++) {
    await new Promise((r) => setTimeout(r, 20));
  }
  assert.equal(transport.state().authStatus, "authenticated");
  const res = await transport.sendChat({ id: "p2", text: "secret" });
  assert.equal(res.acked, true);
  assert.ok(events.some((e) => e.kind === "rejected"));
  assert.ok(events.some((e) => e.kind === "authed"));
  await transport.disconnect();
});

test("private relay app: new key entered lowercase accepted", async () => {
  const mock = mockPeripheral({ privateKey: "A7K9QX2M4P" });
  const { transport } = makeTransport(mock, {
    getPeerKey: () => "a7k9qx2m4p",
  });
  await transport.pair();
  for (let i = 0; i < 100 &&
       transport.state().authStatus !== "authenticated"; i++) {
    await new Promise((r) => setTimeout(r, 20));
  }
  assert.equal(transport.state().authStatus, "authenticated");
  const res = await transport.sendChat({ id: "p3", text: "secret" });
  assert.equal(res.acked, true);
  await transport.disconnect();
});

test("private self: inbound without proof dropped, with proof delivered", async () => {
  const mock = mockPeripheral();
  const salt = "cc".repeat(16);
  const challenge = "dd".repeat(16);
  const verifier = await P.derivePrivateVerifier("54321", salt);
  const { transport, messages } = makeTransport(mock, {
    getPrivateMode: () => ({
      enabled: true, key: "54321", salt, verifier, challenge }),
  });
  await transport.pair();
  mock.sendEnvelope(P.TYPE.CHAT, P.makeChat({
    id: "bad1", text: "let me in",
    from: { peerId: "relay-phone-1", name: "Test Phone" },
    to: "phone-test-1",
  }));
  await new Promise((r) => setTimeout(r, 50));
  assert.equal(messages.length, 0);
  const auth = await P.privateProof("54321", salt, challenge,
    "phone-test-1:relay-phone-1:good1");
  mock.sendEnvelope(P.TYPE.CHAT, P.makeChat({
    id: "good1", text: "with key", auth,
    from: { peerId: "relay-phone-1", name: "Test Phone" },
    to: "phone-test-1",
  }));
  await new Promise((r) => setTimeout(r, 50));
  assert.equal(messages.length, 1);
  assert.equal(messages[0].text, "with key");
  await transport.disconnect();
});

test("encrypted store round-trip + sanitize + reconcile", async () => {
  const backing = new Map();
  const storage = {
    getItem: (k) => backing.get(k) ?? null,
    setItem: (k, v) => backing.set(k, v),
    removeItem: (k) => backing.delete(k),
  };
  const store = createStore({ storage, deviceCrypto: createDeviceCrypto() });
  const state = emptyState();
  state.identity = { peerId: "phone-1", name: "Caspar" };
  state.messages["pc:peer-1"] = [{
    id: "m1", dir: "out", text: "hello", status: "sending", time: "9:00" }];
  state.privateMode = {
    enabled: true, key: "12345", salt: "a".repeat(32),
    verifier: "b".repeat(64), challenge: "c".repeat(32) };
  state.peerKeys = { "peer-legacy": "12345",
                     "peer-new": "a7k9qx2m4p",
                     "peer-symbol": "A7K9QX2M4!" };
  assert.equal((await store.save(state)).saved, true);
  const raw = [...backing.values()][0];
  assert.ok(!raw.includes("hello"), "ciphertext only in storage");
  const loaded = await store.load();
  assert.equal(loaded.restored, true);
  assert.equal(loaded.state.identity.peerId, "phone-1");
  assert.equal(loaded.state.privateMode.key, "12345"); // legacy kept
  assert.deepEqual(loaded.state.peerKeys,
    { "peer-legacy": "12345", "peer-new": "A7K9QX2M4P" });
  const reconciled = reconcileState(loaded.state);
  assert.equal(reconciled.queue.length, 1);
  assert.equal(reconciled.messages["pc:peer-1"][0].status, "queued");
  assert.deepEqual(sanitizeState({ messages: "nope" }).messages, {});
  await store.clear();
  assert.equal((await store.load()).restored, false);
});

test("queue fifo + backoff + transitions", async () => {
  const q = createQueue();
  q.enqueue({ qid: "1", peerId: "pc:a", msgId: "1", text: "one" });
  q.enqueue({ qid: "2", peerId: "pc:a", msgId: "2", text: "two" });
  const sent = [];
  await q.flush(async (e) => { sent.push(e.qid); return e.qid === "1"; },
                () => true, { force: true });
  assert.deepEqual(sent, ["1", "2"]);
  assert.equal(q.size(), 1);
  assert.equal(backoffDelayMs(1), 1000);
  assert.equal(backoffDelayMs(99), 60000);
  const msg = { status: "queued" };
  transition(msg, "sending");
  transition(msg, "delivered");
  assert.throws(() => transition(msg, "queued"));
});
