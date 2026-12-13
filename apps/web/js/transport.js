// PlaneChat Web Bluetooth transport (BLE central only).
//
// Bluefy on iOS, Chrome/Edge on desktop/Android. iOS Safari has no
// Web Bluetooth — detectBluetooth() says so and there is no fake
// fallback transport. A web page cannot advertise, so this connects
// to a peripheral: a native app, or a hardware relay (ESP32/Pi,
// "PlaneChat Relay") via pair({ relayOnly: true }) from Settings.
// Spec: docs/PROTOCOL.md.
//
// Injected { bluetooth } so tests drive a mock GATT peripheral.

import {
  SERVICE_UUID, INBOX_UUID, OUTBOX_UUID, TYPE, ACK_STATUS,
  MIN_FRAME_BYTES, MAX_NEGOTIATED_FRAME, clampFrameBytes,
  chunkMessage, encodeFrame, decodeFrame, encodeEnvelope,
  decodeEnvelope, makeHello, validateHello, makeChat, validateChat,
  encodeAckPayload, decodeAckPayload, encodeNackPayload,
  decodeNackPayload, createReassembler, shortHash,
  createPrivateGate, privateProof, isValidPrivateKey,
  RELAY_DEVICE_NAME, isHardwareRelayPeer,
} from "./protocol.js";

export { SERVICE_UUID, INBOX_UUID, OUTBOX_UUID, RELAY_DEVICE_NAME,
         isHardwareRelayPeer };

export function detectBluetooth({ nav, isSecureContext } = {}) {
  const n = nav || (typeof navigator !== "undefined" ? navigator : {});
  const secure = isSecureContext ??
    (typeof window !== "undefined" ? window.isSecureContext : undefined);
  const ua = String(n.userAgent || "");
  const isIOS = /iPhone|iPad|iPod/.test(ua) ||
    (/Macintosh/.test(ua) && n.maxTouchPoints > 1);
  if (n.bluetooth && typeof n.bluetooth.requestDevice === "function") {
    if (secure === false) {
      return { available: false, reason: "insecure-context",
        message: "Web Bluetooth needs https (or localhost). " +
          "This page was not loaded securely." };
    }
    return { available: true, reason: "ok",
      message: isIOS
        ? "Bluetooth available (Bluefy)."
        : "Bluetooth available." };
  }
  if (isIOS) {
    return { available: false, reason: "ios-no-web-bluetooth",
      message: "No Web Bluetooth. Open PlaneChat " +
        "in Bluefy." };
  }
  return { available: false, reason: "no-web-bluetooth",
    message: "No Web Bluetooth. Use Chrome/Edge, " +
      "or Bluefy on iOS." };
}

const defaultSleep = (ms) => new Promise((r) => setTimeout(r, ms));

export function createTransport({
  bluetooth,
  identity,
  onMessage = () => {},
  onState = () => {},
  onLog = () => {},
  onPrivateEvent = () => {},
  getPrivateMode = () => null,
  getPeerKey = () => null,
  ackTimeoutMs = 4000,
  helloTimeoutMs = 3000,
  maxRetries = 3,
  reconnectDelaysMs = [1000, 2000, 4000, 8000, 15000],
  sleep = defaultSleep,
  now = () => Date.now(),
} = {}) {
  if (!identity?.peerId) throw new Error("createTransport needs identity");
  let status = "idle";
  let device = null;
  let inbox = null;   // write characteristic
  let outbox = null;  // notify characteristic
  let peer = null;
  let frameBytes = MIN_FRAME_BYTES;
  let userDisconnected = false;
  let destroyed = false;
  let writeWithResponse = true;
  let nextMessageId = (Math.floor(Math.random() * 0x7fffffff) + 1) >>> 0;
  const reassembler = createReassembler({ now });
  const pendingAcks = new Map();
  let sendChain = Promise.resolve();
  let helloWaiter = null;
  let reconnectAttempt = 0;
  let connectEpoch = 0;
  let gate = null;
  let gateKey = "";
  let inboundAuthed = false;
  let authStatus = "not-required";

  const log = (line) => { try { onLog(line); } catch { /* UI only */ } };
  const privateEvent = (ev) => {
    try { onPrivateEvent(ev); } catch { /* UI only */ }
  };

  function state() {
    return {
      status,
      connected: !!(device?.gatt?.connected),
      ready: status === "ready",
      deviceName: device ? (device.name || "Unnamed device") : null,
      peer: peer ? { ...peer,
                     hardwareRelay: isHardwareRelayPeer(peer) } : null,
      frameBytes, reconnectAttempt,
      hasDevice: !!device, userDisconnected, authStatus,
      privateRequired: !!(peer?.private),
    };
  }
  function setStatus(next) {
    status = next;
    try { onState(state()); } catch { /* isolate UI */ }
  }
  function allocMessageId() {
    nextMessageId = (nextMessageId + 1) >>> 0;
    if (nextMessageId === 0) nextMessageId = 1;
    return nextMessageId;
  }

  async function writeFrame(frame) {
    if (!inbox) throw new Error("Bluetooth not connected");
    if (writeWithResponse &&
        typeof inbox.writeValueWithResponse === "function") {
      try {
        await inbox.writeValueWithResponse(frame);
        return;
      } catch (err) {
        if (typeof inbox.writeValue !== "function") throw err;
        writeWithResponse = false;
        log("write fallback: writeValue.");
      }
    }
    if (typeof inbox.writeValue === "function") {
      await inbox.writeValue(frame);
      return;
    }
    if (typeof inbox.writeValueWithoutResponse === "function") {
      await inbox.writeValueWithoutResponse(frame);
      return;
    }
    throw new Error("Inbox characteristic is not writable");
  }
  async function writeFrames(frames) {
    for (const frame of frames) await writeFrame(frame);
  }

  function sendEnvelope(type, envelope,
                        { expectAck = true, expectedPeerId = null } = {}) {
    const run = async () => {
      if (status !== "ready" && status !== "identifying") {
        throw new Error("Bluetooth peer is not connected");
      }
      if (expectedPeerId && peer?.identified &&
          peer.peerId !== expectedPeerId) {
        throw new Error("Bluetooth peer changed; message kept in queue");
      }
      const messageId = allocMessageId();
      const frames = chunkMessage({
        type, messageId, payload: encodeEnvelope(envelope), frameBytes,
      });
      if (!expectAck) {
        await writeFrames(frames);
        return { acked: false, retries: 0, messageId };
      }
      let retries = 0;
      for (;;) {
        const ackPromise = new Promise((resolve) => {
          const timer = setTimeout(
            () => resolve({ kind: "timeout" }), ackTimeoutMs);
          pendingAcks.set(messageId, {
            frames,
            settle(result) {
              clearTimeout(timer);
              pendingAcks.delete(messageId);
              resolve(result);
            },
          });
        });
        try {
          await writeFrames(frames);
        } catch (err) {
          pendingAcks.get(messageId)?.settle({ kind: "error", error: err });
          throw err;
        }
        const result = await ackPromise;
        if (result.kind === "ack") {
          if (result.status === ACK_STATUS.OK ||
              result.status === ACK_STATUS.STORED_AT_RELAY) {
            return { acked: true, retries, messageId,
                     ackStatus: result.status,
                     storedAtRelay:
                       result.status === ACK_STATUS.STORED_AT_RELAY };
          }
          if (result.status === ACK_STATUS.PRIVATE_REJECTED) {
            throw new Error(
              "Private mode: key rejected");
          }
          throw new Error(`peer rejected message (ack ${result.status})`);
        }
        if (result.kind === "error") throw result.error;
        retries += 1;
        if (retries > maxRetries) {
          throw new Error(`no acknowledgement after ${maxRetries} retries`);
        }
        log(`No ACK for message ${messageId}; retry ${retries}/${maxRetries}.`);
        if (status !== "ready" && status !== "identifying") {
          throw new Error("Bluetooth disconnected while sending");
        }
      }
    };
    const result = sendChain.then(run, run);
    sendChain = result.catch(() => {});
    return result;
  }

  async function sendControl(type, messageId, payload) {
    try {
      await writeFrame(encodeFrame({ type, messageId, payload }));
    } catch (err) {
      log(`Could not send control frame: ${err.message}`);
    }
  }

  function myPrivate() {
    try {
      const m = getPrivateMode();
      return m?.enabled ? m : null;
    } catch { return null; }
  }
  function myHello(kind = "hello") {
    const m = myPrivate();
    return makeHello({
      kind, peerId: identity.peerId, name: identity.name,
      app: "planechat-web", maxFrame: MAX_NEGOTIATED_FRAME,
      private: m ? { required: true, salt: m.salt,
                     challenge: m.challenge } : null,
    });
  }
  function myGate() {
    const m = myPrivate();
    if (!m) { gate = null; gateKey = ""; return null; }
    const key = `${m.salt}:${m.challenge}:${m.verifier}`;
    if (!gate || gateKey !== key) {
      gate = createPrivateGate({
        verifier: m.verifier, salt: m.salt, challenge: m.challenge, now });
      gateKey = key;
      inboundAuthed = false;
    }
    return gate;
  }

  async function authenticatePeer() {
    if (!peer?.private) { authStatus = "not-required"; return; }
    const key = getPeerKey(peer.peerId);
    if (!isValidPrivateKey(key)) {
      authStatus = "needs-key";
      log(`${peer.name} is private — enter their 5-digit key.`);
      privateEvent({ kind: "needs-key", peerId: peer.peerId });
      setStatus(status);
      return;
    }
    authStatus = "authenticating";
    try {
      const proof = await privateProof(
        key, peer.private.salt, peer.private.challenge,
        `${peer.peerId}:${identity.peerId}`);
      await sendEnvelope(TYPE.AUTH,
        { kind: "auth", v: 1, for: peer.peerId,
          from: identity.peerId, proof },
        { expectAck: false });
    } catch (err) {
      authStatus = "rejected";
      log(`Key proof could not be sent: ${err.message}`);
    }
    setStatus(status);
  }

  function handleHello(env, { isWelcome }) {
    const hello = validateHello(env);
    if (!hello) { log("Ignored malformed hello."); return; }
    const wasIdentified = peer?.identified;
    peer = {
      peerId: hello.peerId, name: hello.name, app: hello.app,
      caps: hello.caps, relay: hello.caps.includes("relay"),
      private: hello.private,
      // Directory: never list ourselves or the relay itself.
      directory: hello.directory.filter((entry) =>
        entry.peerId !== identity.peerId &&
        entry.peerId !== hello.peerId &&
        !isHardwareRelayPeer(entry)),
      identified: true,
      deviceName: device ? (device.name || "Unnamed device") : null,
    };
    frameBytes = clampFrameBytes(hello.maxFrame);
    log(`Peer: ${hello.name} (${hello.peerId}), ${frameBytes}-byte frames` +
        `${peer.relay ? ", relay" : ""}` +
        `${hello.directory.length
          ? `, ${hello.directory.length} via directory` : ""}.`);
    if (helloWaiter) {
      const waiter = helloWaiter;
      helloWaiter = null;
      waiter.resolve(true);
    }
    if (!isWelcome) {
      sendEnvelope(TYPE.WELCOME, myHello("welcome"),
        { expectAck: false }).catch(() => {});
    }
    if (hello.private) {
      log(`${hello.name} is in private mode (5-digit key required).`);
      authenticatePeer();
    } else if (authStatus !== "authenticated") {
      authStatus = "not-required";
    }
    setStatus(status === "identifying" || wasIdentified ? "ready" : status);
  }

  function deliverChat(msg, frame) {
    sendControl(TYPE.ACK, frame.messageId,
      encodeAckPayload(ACK_STATUS.OK));
    try {
      onMessage({
        ...msg,
        peer: peer ? { ...peer } : {
          peerId: devicePeerId(), name: device?.name || "Bluetooth peer",
          identified: false,
        },
      });
    } catch { /* isolate UI */ }
  }

  function handleNotification(event) {
    const value = event?.target?.value;
    if (!value) return;
    let frame;
    try { frame = decodeFrame(value); }
    catch (err) { log(`Ignored bad frame: ${err.message}`); return; }

    if (frame.type === TYPE.ACK) {
      pendingAcks.get(frame.messageId)?.settle({
        kind: "ack", status: decodeAckPayload(frame.payload).status });
      return;
    }
    if (frame.type === TYPE.NACK) {
      const pending = pendingAcks.get(frame.messageId);
      if (!pending) return;
      const missing = decodeNackPayload(frame.payload)
        .filter((seq) => seq < pending.frames.length);
      if (!missing.length) return;
      log(`Peer asked to resend ${missing.length} chunk(s).`);
      (async () => {
        for (const seq of missing) await writeFrame(pending.frames[seq]);
      })().catch((err) => log(`Chunk resend failed: ${err.message}`));
      return;
    }
    if (frame.type === TYPE.PING) {
      sendControl(TYPE.PONG, frame.messageId, new Uint8Array(0));
      return;
    }
    if (frame.type === TYPE.PONG || frame.type === TYPE.BYE ||
        frame.type === TYPE.TYPING) return; // typing: direct-only

    const result = reassembler.push(frame);
    if (result.status === "duplicate") {
      if (frame.type === TYPE.CHAT) {
        sendControl(TYPE.ACK, frame.messageId,
          encodeAckPayload(ACK_STATUS.OK));
      } else if (frame.type === TYPE.HELLO) {
        sendEnvelope(TYPE.WELCOME, myHello("welcome"),
          { expectAck: false }).catch(() => {});
      }
      return;
    }
    if (result.status === "pending") {
      if (result.sawLast && result.missing.length) {
        const perFrame = Math.max(1, Math.floor((frameBytes - 16) / 2));
        for (let i = 0; i < result.missing.length; i += perFrame) {
          sendControl(TYPE.NACK, frame.messageId,
            encodeNackPayload(result.missing.slice(i, i + perFrame),
              perFrame));
        }
      }
      return;
    }
    if (result.status === "dropped") {
      log(`Dropped incomplete message: ${result.reason}.`);
      return;
    }
    let env;
    try { env = decodeEnvelope(result.payload); }
    catch { log("Ignored message with invalid JSON."); return; }

    if (frame.type === TYPE.HELLO || frame.type === TYPE.WELCOME) {
      handleHello(env, { isWelcome: frame.type === TYPE.WELCOME });
      return;
    }
    if (frame.type === TYPE.AUTH) {
      if (env.for && env.for !== identity.peerId) return;
      (async () => {
        const g = myGate();
        const fromId = typeof env.from === "string" ? env.from
          : (peer?.peerId || "unknown");
        if (!g) {
          await sendEnvelope(TYPE.AUTH_RESULT,
            { kind: "auth-result", v: 1, ok: true,
              reason: "not-required" },
            { expectAck: false }).catch(() => {});
          return;
        }
        const res = await g.attempt(
          env.proof, `${identity.peerId}:${fromId}`);
        inboundAuthed = res.ok;
        log(res.ok ? "Private mode: peer proved the key."
          : `Private mode: key proof rejected (${res.reason}).`);
        privateEvent({ kind: res.ok ? "inbound-authed"
          : "inbound-rejected", reason: res.reason || null });
        await sendEnvelope(TYPE.AUTH_RESULT,
          { kind: "auth-result", v: 1, ok: res.ok,
            reason: res.reason || null,
            retryAfterMs: res.retryAfterMs || null },
          { expectAck: false }).catch(() => {});
      })().catch(() => {});
      return;
    }
    if (frame.type === TYPE.AUTH_RESULT) {
      authStatus = env.ok ? "authenticated"
        : (env.reason === "cooldown" ? "cooldown" : "rejected");
      log(env.ok ? "Private mode: key accepted."
        : `Private mode: key rejected (${env.reason || "wrong key"}` +
          `${env.retryAfterMs
            ? `, retry in ${Math.ceil(env.retryAfterMs / 1000)}s` : ""}).`);
      privateEvent({ kind: env.ok ? "authed" : "rejected",
        reason: env.reason || null,
        retryAfterMs: env.retryAfterMs || null });
      setStatus(status);
      return;
    }
    if (frame.type === TYPE.CHAT) {
      const msg = validateChat(env);
      if (msg?.to && msg.to !== "*" && msg.to !== identity.peerId) {
        log("Ignored message for another peer.");
        return;
      }
      if (!msg) {
        log("Ignored malformed chat message.");
        sendControl(TYPE.ACK, frame.messageId,
          encodeAckPayload(ACK_STATUS.MALFORMED));
        return;
      }
      const g = myGate();
      if (g && !inboundAuthed) {
        const fromId = msg.from?.peerId || peer?.peerId || "unknown";
        g.attempt(msg.auth, `${identity.peerId}:${fromId}:${msg.id}`)
          .then((res) => {
            if (!res.ok) {
              log("Private mode: dropped message without valid " +
                  `key proof (${res.reason}).`);
              privateEvent({ kind: "inbound-rejected",
                             reason: res.reason });
              sendControl(TYPE.ACK, frame.messageId,
                encodeAckPayload(ACK_STATUS.PRIVATE_REJECTED));
              return;
            }
            deliverChat(msg, frame);
          })
          .catch(() => sendControl(TYPE.ACK, frame.messageId,
            encodeAckPayload(ACK_STATUS.PRIVATE_REJECTED)));
        return;
      }
      deliverChat(msg, frame);
    }
  }

  function devicePeerId() {
    return `dev-${shortHash(device ? device.id || device.name : "unknown")}`;
  }
  function failPendingAcks(error) {
    for (const pending of [...pendingAcks.values()]) {
      pending.settle({ kind: "error", error });
    }
  }

  function onDisconnected() {
    const wasReady = status === "ready" || status === "identifying";
    inbox = null;
    outbox = null;
    frameBytes = MIN_FRAME_BYTES;
    reassembler.reset();
    inboundAuthed = false;
    failPendingAcks(new Error("Bluetooth disconnected"));
    if (helloWaiter) {
      const waiter = helloWaiter;
      helloWaiter = null;
      waiter.resolve(false);
    }
    if (destroyed || userDisconnected) {
      setStatus("disconnected");
      return;
    }
    if (wasReady && device) {
      log("Disconnected. Reconnecting; queue safe.");
      scheduleReconnect();
    } else {
      setStatus("disconnected");
    }
  }

  async function scheduleReconnect() {
    const target = device;
    const epoch = connectEpoch;
    setStatus("reconnecting");
    while (!destroyed && !userDisconnected && device === target &&
           epoch === connectEpoch &&
           reconnectAttempt < reconnectDelaysMs.length) {
      const delay = reconnectDelaysMs[reconnectAttempt];
      reconnectAttempt += 1;
      setStatus("reconnecting");
      await sleep(delay);
      if (destroyed || userDisconnected || device !== target ||
          epoch !== connectEpoch) return;
      try {
        await connectDevice(target, { isReconnect: true });
        return;
      } catch (err) {
        log(`Reconnect attempt failed: ${err.message}`);
      }
    }
    if (!destroyed && !userDisconnected && device === target &&
        epoch === connectEpoch) {
      log("Reconnect failed. Tap Reconnect.");
      setStatus("disconnected");
    }
  }

  async function connectDevice(dev, { isReconnect = false } = {}) {
    if (!dev?.gatt) throw new Error("No Bluetooth device selected");
    const epoch = ++connectEpoch;
    if (device && device !== dev) {
      device.removeEventListener?.(
        "gattserverdisconnected", onDisconnected);
      if (device.gatt?.connected) {
        try { device.gatt.disconnect(); } catch { /* gone */ }
      }
    }
    device = dev;
    userDisconnected = false;
    if (!isReconnect) reconnectAttempt = 0;
    peer = {
      peerId: devicePeerId(), name: dev.name || "Bluetooth device",
      app: "", caps: [], relay: false, private: null, directory: [],
      identified: false, deviceName: dev.name || "Unnamed device",
    };
    frameBytes = MIN_FRAME_BYTES;
    reassembler.reset();
    inboundAuthed = false;
    setStatus("connecting");
    log(`Connecting to ${peer.deviceName}…`);
    if (typeof dev.addEventListener === "function") {
      dev.removeEventListener?.("gattserverdisconnected", onDisconnected);
      dev.addEventListener("gattserverdisconnected", onDisconnected);
    }
    try {
      const server = await dev.gatt.connect();
      if (epoch !== connectEpoch) throw new Error("connect superseded");
      const service = await server.getPrimaryService(SERVICE_UUID);
      inbox = await service.getCharacteristic(INBOX_UUID);
      outbox = await service.getCharacteristic(OUTBOX_UUID);
      if (typeof outbox.addEventListener === "function") {
        outbox.removeEventListener?.(
          "characteristicvaluechanged", handleNotification);
        outbox.addEventListener(
          "characteristicvaluechanged", handleNotification);
      }
      await outbox.startNotifications();
      if (epoch !== connectEpoch) throw new Error("connect superseded");
    } catch (err) {
      if (epoch === connectEpoch && !isReconnect) setStatus("error");
      throw new Error(
        `Bluetooth connect failed: ${err.message || err}. Check the ` +
        "their app is open and in range.");
    }
    reconnectAttempt = 0;
    setStatus("identifying");
    const helloDone = new Promise((resolve) => {
      helloWaiter = { resolve };
      setTimeout(() => {
        if (helloWaiter?.resolve === resolve) {
          helloWaiter = null;
          resolve(false);
        }
      }, helloTimeoutMs);
    });
    try {
      await sendEnvelope(TYPE.HELLO, myHello(), { expectAck: false });
    } catch (err) {
      log(`Hello could not be sent: ${err.message}`);
    }
    const identified = await helloDone;
    if (epoch !== connectEpoch) return state();
    if (!identified && !peer?.identified) {
      log("No hello back — 20-byte frames.");
    }
    if (device?.gatt?.connected) setStatus("ready");
    return state();
  }

  const isReady = () => status === "ready" && !!device?.gatt?.connected;

  return {
    state,
    isReady,
    async pair({ acceptAllDevices = false, relayOnly = false } = {}) {
      if (!bluetooth?.requestDevice) {
        throw new Error(detectBluetooth({ nav: {} }).message);
      }
      setStatus("pairing");
      log(`Opening device picker (${relayOnly ? RELAY_DEVICE_NAME
        : acceptAllDevices ? "all BLE" : "PlaneChat apps"} only)…`);
      let dev;
      try {
        dev = await bluetooth.requestDevice(relayOnly
          ? { filters: [{ services: [SERVICE_UUID],
                          namePrefix: RELAY_DEVICE_NAME }],
              optionalServices: [SERVICE_UUID] }
          : acceptAllDevices
            ? { acceptAllDevices: true, optionalServices: [SERVICE_UUID] }
            : { filters: [{ services: [SERVICE_UUID] }],
                optionalServices: [SERVICE_UUID] });
      } catch (err) {
        setStatus(device?.gatt?.connected ? "ready" : "idle");
        if (err?.name === "NotFoundError") {
          throw new Error(relayOnly
            ? `No ${RELAY_DEVICE_NAME} in range. Power the ESP32/Pi ` +
              "and try again."
            : "No device chosen, or no PlaneChat app is " +
              "advertising nearby.");
        }
        throw new Error(`Bluetooth pairing failed: ${err.message || err}`);
      }
      log(`Selected ${dev.name || "unnamed device"}.`);
      return connectDevice(dev);
    },
    connectDevice,
    async reconnect() {
      if (!device) throw new Error("No device to reconnect to — pair first.");
      userDisconnected = false;
      reconnectAttempt = 0;
      return connectDevice(device, { isReconnect: true });
    },
    async listGrantedDevices() {
      if (!bluetooth?.getDevices) return [];
      try {
        const devices = await bluetooth.getDevices();
        return (devices || []).map((d) => ({
          id: d.id, name: d.name || "Unnamed device", device: d,
        }));
      } catch { return []; }
    },
    async disconnect() {
      userDisconnected = true;
      connectEpoch += 1;
      failPendingAcks(new Error("Bluetooth disconnected"));
      if (device?.gatt?.connected) {
        try {
          await sendControl(TYPE.BYE, allocMessageId(), new Uint8Array(0));
        } catch { /* best effort */ }
        try { device.gatt.disconnect(); } catch { /* gone */ }
      }
      inbox = null;
      outbox = null;
      frameBytes = MIN_FRAME_BYTES;
      reassembler.reset();
      setStatus("disconnected");
      log("Disconnected. Queue stays encrypted.");
    },
    async sendChat({ id, text, to = null, privateTarget = null }) {
      if (!isReady()) throw new Error("Bluetooth peer is not connected");
      if (to && !peer?.relay) {
        throw new Error("Connected app does not offer relay; " +
          "message kept in queue");
      }
      let auth = null;
      const target = privateTarget ||
        (peer?.private && (!to || to === peer.peerId)
          ? { peerId: peer.peerId, salt: peer.private.salt,
              challenge: peer.private.challenge,
              key: getPeerKey(peer.peerId) }
          : null);
      if (target) {
        if (!isValidPrivateKey(target.key)) {
          throw new Error("Private mode: enter their 5-digit key " +
            "first; message kept in queue");
        }
        auth = await privateProof(
          target.key, target.salt, target.challenge,
          `${target.peerId}:${identity.peerId}:${id}`);
      }
      return sendEnvelope(TYPE.CHAT, makeChat({
        id, text, ts: now(),
        from: { peerId: identity.peerId, name: identity.name },
        to, auth,
      }), { expectedPeerId: peer?.peerId || null });
    },
    async ping() {
      if (!isReady()) throw new Error("Bluetooth peer is not connected");
      await sendControl(TYPE.PING, allocMessageId(), new Uint8Array(0));
      return true;
    },
    async availability() {
      if (!bluetooth?.getAvailability) return null;
      try { return !!(await bluetooth.getAvailability()); }
      catch { return null; }
    },
    async authenticate() {
      await authenticatePeer();
      return state();
    },
    async refreshPrivateHello() {
      myGate();
      if (isReady()) {
        await sendEnvelope(TYPE.HELLO, myHello(),
          { expectAck: false }).catch(() => {});
      }
      return state();
    },
    setIdentity(next) {
      if (next?.peerId) identity = { ...identity, ...next };
    },
    destroy() {
      destroyed = true;
      connectEpoch += 1;
      failPendingAcks(new Error("Bluetooth transport closed"));
      device?.removeEventListener?.(
        "gattserverdisconnected", onDisconnected);
      if (device?.gatt?.connected) {
        try { device.gatt.disconnect(); } catch { /* ignore */ }
      }
    },
  };
}
