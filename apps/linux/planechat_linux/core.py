"""Transport-agnostic PlaneChat Linux core.

Two roles, both speaking docs/PROTOCOL.md via shared/protocol.py:

- `PeripheralHost`: advertises (BlueZ adapter feeds it frames) and
  routes with RelayCore — direct chats to us, relay/store-and-forward
  for centrals, private-mode gate. This is what makes Linux a full
  native peer, not a web-style central-only client.
- `CentralSession`: one outbound connection to a peer or hardware
  relay (ESP32/Pi): hello/welcome, directory, auth proof for a
  private peer/relay, chat with ACK status, typing.

Adapters (ble_bluez.py, tests) provide send_frame(bytes) and feed
receive(bytes). Events go to a callback dict; message text only ever
goes to the UI callback, never to logs.
"""
from __future__ import annotations

import secrets
import time
from collections import deque

from ._protocol import P
from .model import APP_ID, AppState


class PeripheralHost:
    def __init__(self, state: AppState, notify, on_event,
                 log=lambda _line: None, now=time.monotonic):
        self.state = state
        self._notify = notify
        self._on_event = on_event
        # RelayCore derives its gate from a key; we only stored a
        # verifier. Rebuild the gate by passing verifier via rotate:
        # start open, then install stored verifier directly.
        self.core = P.RelayCore(
            peer_id=state.peer_id, name=state.username or "PlaneChat",
            app=APP_ID,
            send_frame=lambda _conn, frame: notify(bytes(frame)),
            on_local_message=self._local_message, log=log, now=now)
        self.refresh_private()

    def refresh_private(self):
        st = self.state
        if st.private_required and st.private_verifier and st.private_salt:
            self.core._private = {
                "salt": st.private_salt,
                "challenge": secrets.token_hex(16),
                "verifier": st.private_verifier}
            for c in self.core.centrals.values():
                c.authed = False
                c.gate = None
        else:
            self.core._private = None

    def _local_message(self, msg):
        origin = msg.get("from") or {}
        peer_id = origin.get("peerId")
        if peer_id:
            self.state.note_peer(peer_id, origin.get("name"))
            saved = self.state.add_message(
                peer_id, msg.get("text", ""), mine=False,
                msg_id=msg.get("id"), ts=msg.get("ts"))
            self._on_event({"kind": "message", "peerId": peer_id,
                            "message": saved})

    # BlueZ adapter events
    def central_subscribed(self, conn_id, mtu=None):
        self.core.connect(conn_id, att_payload=_att(mtu))

    def central_disconnected(self, conn_id):
        self.core.disconnect(conn_id)

    def write_inbox(self, conn_id, value: bytes, mtu=None):
        if conn_id not in self.core.centrals:
            self.core.connect(conn_id, att_payload=_att(mtu))
        elif mtu:
            self.core.update_att_payload(conn_id, _att(mtu))
        self.core.receive(conn_id, bytes(value))
        self._sync_peers()

    def _sync_peers(self):
        for c in self.core.centrals.values():
            if c.peer_id:
                self.state.note_peer(c.peer_id, c.name, private=c.private)

    def nearby(self) -> list[dict]:
        return [{"peerId": c.peer_id, "name": c.name,
                 "private": bool(c.private), "via": "direct"}
                for c in self.core.centrals.values() if c.peer_id]

    def send_chat(self, to_peer_id, text, auth=None) -> int:
        """Route via host; returns ACK_* status (stored != delivered)."""
        return self.core.send_local(text, to=to_peer_id, auth=auth)

    def tick(self):
        self.core.tick()


def _att(mtu) -> int:
    try:
        return max(P.MIN_FRAME_BYTES, int(mtu) - 3)
    except (TypeError, ValueError):
        return P.MIN_FRAME_BYTES


class CentralSession:
    """Outbound connection to one peripheral (peer or relay)."""

    def __init__(self, state: AppState, send_frame, on_event,
                 log=lambda _line: None, now=time.monotonic,
                 att_payload=182):
        self.state = state
        self._send = send_frame
        self._on_event = on_event
        self._log = log
        self._now = now
        self.att_payload = att_payload
        self.peer = None            # validated hello of the peripheral
        self.directory: list[dict] = []
        self.is_relay = False
        self._reassembler = P.Reassembler(now=now)
        self._next_id = 1
        self._outbox: deque = deque()
        self._in_flight = None
        self._authed_for: set = set()   # peerIds we proved a key for
        self._own_challenge = None

    # -- lifecycle ---------------------------------------------------
    def start(self):
        self._queue(P.HELLO, self._hello("hello"), expect_ack=False)

    def _hello(self, kind):
        priv = None
        st = self.state
        if st.private_required and st.private_salt:
            # Challenge is per-hello; verifier stays local. Peers prove
            # against salt+challenge via auth frames to us as host;
            # as central we still advertise the gate in hello.
            self._own_challenge = secrets.token_hex(16)
            priv = {"required": True, "salt": st.private_salt,
                    "challenge": self._own_challenge}
        return P.make_hello(st.peer_id, st.username or "PlaneChat",
                            P.clamp_frame_bytes(self.att_payload),
                            app=APP_ID, kind=kind, private=priv)

    def close(self):
        try:
            self._emit(P.encode_frame(P.BYE, self._alloc_id()))
        except Exception:
            pass

    # -- sending -----------------------------------------------------
    def _alloc_id(self):
        mid = self._next_id
        self._next_id = (self._next_id + 1) & 0xFFFFFFFF or 1
        return mid

    def _emit(self, frame: bytes):
        self._send(bytes(frame))

    def _send_bytes(self) -> int:
        peer_max = (self.peer or {}).get("maxFrame") or P.MIN_FRAME_BYTES
        return P.clamp_frame_bytes(min(self.att_payload, peer_max))

    def _queue(self, type_, envelope, expect_ack=True, on_ack=None):
        self._outbox.append({"type": type_, "envelope": envelope,
                             "expect_ack": expect_ack, "on_ack": on_ack})
        self._pump()

    def _pump(self):
        if self._in_flight is not None or not self._outbox:
            return
        item = self._outbox.popleft()
        mid = self._alloc_id()
        frames = P.chunk_message(item["type"], mid,
                                 P.encode_envelope(item["envelope"]),
                                 self._send_bytes())
        if not item["expect_ack"]:
            for f in frames:
                self._emit(f)
            self._pump()
            return
        self._in_flight = {**item, "message_id": mid, "frames": frames,
                           "sent_at": self._now(), "retries": 0}
        for f in frames:
            self._emit(f)

    def tick(self, ack_timeout_s=4.0, max_retries=3):
        f = self._in_flight
        if f and self._now() - f["sent_at"] >= ack_timeout_s:
            if f["retries"] >= max_retries:
                self._in_flight = None
                if f.get("on_ack"):
                    f["on_ack"](None)   # no route answered
                self._pump()
            else:
                f["retries"] += 1
                f["sent_at"] = self._now()
                for frame in f["frames"]:
                    self._emit(frame)

    def send_chat(self, to_peer_id, text, msg_id=None, on_ack=None):
        """Chat via this connection. Auth proof attached automatically
        when we hold a verifier for a private destination/relay."""
        auth = self._auth_proof(to_peer_id, msg_id) \
            if msg_id else None
        env = P.make_chat(
            msg_id or secrets.token_hex(8), text,
            from_={"peerId": self.state.peer_id,
                   "name": self.state.username or "PlaneChat"},
            to=to_peer_id, auth=auth)
        if not msg_id:
            env["auth"] = self._auth_proof(to_peer_id, env["id"]) \
                or env.get("auth")
            if not env.get("auth"):
                env.pop("auth", None)
        self._queue(P.CHAT, env, expect_ack=True, on_ack=on_ack)
        return env["id"]

    def send_typing(self, to_peer_id):
        env = {"kind": "typing", "v": 1,
               "from": {"peerId": self.state.peer_id,
                        "name": self.state.username or "PlaneChat"},
               "to": to_peer_id}
        self._queue(P.TYPING, env, expect_ack=False)

    # -- private mode --------------------------------------------------
    def _private_block_for(self, peer_id):
        if self.peer and peer_id == self.peer["peerId"]:
            return self.peer.get("private")
        for entry in self.directory:
            if entry["peerId"] == peer_id:
                return entry.get("private")
        return (self.state.peers.get(peer_id) or {}).get("private")

    def _auth_proof(self, to_peer_id, msg_id):
        block = self._private_block_for(to_peer_id)
        verifier = self.state.peer_verifiers.get(to_peer_id)
        if not block or not verifier or not msg_id:
            return None
        context = f"{to_peer_id}:{self.state.peer_id}:{msg_id}"
        return P.private_proof_from_verifier(
            verifier, block["challenge"], context)

    def prove_key(self, peer_id, key_or_code) -> bool:
        """Enter a peer/relay key (10-char, or legacy 5-digit) or a
        PLANECHAT1 share code; store only the verifier, send proof."""
        parsed = P.parse_share_code(key_or_code or "")
        if not parsed:
            return False
        if parsed["peerId"] and parsed["peerId"] != peer_id:
            return False
        block = self._private_block_for(peer_id)
        if not block:
            return False
        verifier = P.derive_private_verifier(parsed["key"], block["salt"])
        self.state.peer_verifiers[peer_id] = verifier
        proof = P.private_proof_from_verifier(
            verifier, block["challenge"],
            f"{peer_id}:{self.state.peer_id}")
        self._queue(P.AUTH, {"kind": "auth", "v": 1, "for": peer_id,
                             "from": self.state.peer_id, "proof": proof},
                    expect_ack=False)
        return True

    # -- receiving -----------------------------------------------------
    def receive(self, data: bytes):
        try:
            frame = P.decode_frame(bytes(data))
        except ValueError:
            return
        if frame.type == P.ACK:
            f = self._in_flight
            if f and f["message_id"] == frame.message_id:
                status = frame.payload[0] if frame.payload else P.ACK_OK
                self._in_flight = None
                if f.get("on_ack"):
                    f["on_ack"](status)
                self._pump()
            return
        if frame.type == P.NACK:
            f = self._in_flight
            if f and f["message_id"] == frame.message_id:
                for seq in P.decode_nack_payload(frame.payload):
                    if seq < len(f["frames"]):
                        self._emit(f["frames"][seq])
            return
        if frame.type == P.PING:
            self._emit(P.encode_frame(P.PONG, frame.message_id))
            return
        if frame.type in (P.PONG, P.BYE):
            return
        result = self._reassembler.push(frame)
        if result["status"] == "duplicate":
            if frame.type == P.CHAT:
                self._emit(P.encode_frame(P.ACK, frame.message_id,
                                          bytes([P.ACK_OK])))
            return
        if result["status"] == "pending":
            if result.get("sawLast") and result["missing"]:
                per = max(1, (self._send_bytes() - P.HEADER_BYTES
                              - P.CRC_BYTES) // 2)
                for i in range(0, len(result["missing"]), per):
                    self._emit(P.encode_frame(
                        P.NACK, frame.message_id,
                        P.encode_nack_payload(
                            result["missing"][i:i + per], per)))
            return
        if result["status"] != "complete":
            return
        try:
            env = P.decode_envelope(result["payload"])
        except Exception:
            if frame.type == P.CHAT:
                self._emit(P.encode_frame(P.ACK, frame.message_id,
                                          bytes([P.ACK_MALFORMED])))
            return
        if frame.type in (P.HELLO, P.WELCOME):
            hello = P.validate_hello(env)
            if not hello:
                return
            self.peer = hello
            self.directory = hello.get("directory") or []
            self.is_relay = P.is_hardware_relay_peer(hello)
            if self.is_relay:
                self.state.relay_peer_id = hello["peerId"]
                self.state.relay_name = hello["name"]
            else:
                self.state.note_peer(hello["peerId"], hello["name"],
                                     private=hello.get("private"))
            for entry in self.directory:
                self.state.note_peer(entry["peerId"], entry["name"],
                                     private=entry.get("private"))
            if frame.type == P.HELLO:
                self._queue(P.WELCOME, self._hello("welcome"),
                            expect_ack=False)
            self._on_event({"kind": "hello", "peer": hello,
                            "directory": self.directory,
                            "isRelay": self.is_relay})
            return
        if frame.type == P.AUTH_RESULT:
            ok = bool(env.get("ok"))
            self._on_event({"kind": "auth-result", "ok": ok,
                            "reason": env.get("reason"),
                            "retryAfterMs": env.get("retryAfterMs")})
            return
        if frame.type == P.TYPING:
            frm = env.get("from") or {}
            if frm.get("peerId"):
                self._on_event({"kind": "typing",
                                "peerId": frm["peerId"]})
            return
        if frame.type == P.CHAT:
            msg = P.validate_chat(env)
            if not msg:
                self._emit(P.encode_frame(P.ACK, frame.message_id,
                                          bytes([P.ACK_MALFORMED])))
                return
            # Private gate for chats addressed to us.
            if self.state.private_required and \
                    msg["to"] in (None, self.state.peer_id):
                ok = self._verify_inbound(msg)
                if not ok:
                    self._emit(P.encode_frame(
                        P.ACK, frame.message_id,
                        bytes([P.ACK_PRIVATE_REJECTED])))
                    return
            self._emit(P.encode_frame(P.ACK, frame.message_id,
                                      bytes([P.ACK_OK])))
            origin = msg.get("from") or {}
            peer_id = origin.get("peerId")
            if peer_id and peer_id != self.state.peer_id:
                self.state.note_peer(peer_id, origin.get("name"))
                saved = self.state.add_message(
                    peer_id, msg["text"], mine=False,
                    msg_id=msg["id"], ts=msg.get("ts"))
                self._on_event({"kind": "message", "peerId": peer_id,
                                "message": saved})

    def _verify_inbound(self, msg) -> bool:
        verifier = self.state.private_verifier
        origin = (msg.get("from") or {}).get("peerId") or ""
        if not verifier or not msg.get("auth") or not self._own_challenge:
            return False
        context = f"{self.state.peer_id}:{origin}:{msg['id']}"
        return P.verify_private_proof(
            verifier, self._own_challenge, context, msg["auth"])
