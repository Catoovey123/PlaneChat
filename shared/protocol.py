"""PlaneChat protocol v1 — reference Python codec + relay core.

Spec: docs/PROTOCOL.md. Pure Python, no dependencies. Mirrors
shared/protocol.js and shared/planechat_protocol.h; shared test
vectors pin all three to identical bytes.

Roles: centrals (web page in Bluefy/Chrome, native apps) connect to
a peripheral (native app). Two web pages cannot talk
directly — Web Bluetooth cannot advertise — so they relay through a
native app relay: web -> native app -> phone, store-and-forward.
"""

from __future__ import annotations

import binascii
import hashlib
import hmac
import json
import re
import secrets
import time
from collections import deque
from dataclasses import dataclass, field

SERVICE_UUID = "706c616e-6563-4841-5400-000000000001"
INBOX_UUID = "706c616e-6563-4841-5400-000000000002"   # central -> peripheral
OUTBOX_UUID = "706c616e-6563-4841-5400-000000000003"  # peripheral -> central

MAGIC = 0x50
VERSION = 1
HEADER_BYTES = 12
CRC_BYTES = 4
MIN_FRAME_BYTES = 20
MAX_FRAME_BYTES = 1024
MAX_NEGOTIATED_FRAME = 512
MAX_ENVELOPE_BYTES = 64 * 1024
MAX_CHUNKS = 8192
MAX_TEXT_CHARS = 4000
MAX_HOPS = 4

HELLO, WELCOME, CHAT, ACK, NACK, PING, PONG, BYE, AUTH, AUTH_RESULT, \
    TYPING = range(1, 12)
TYPE_NAMES = {1: "HELLO", 2: "WELCOME", 3: "CHAT", 4: "ACK", 5: "NACK",
              6: "PING", 7: "PONG", 8: "BYE", 9: "AUTH", 10: "AUTH_RESULT",
              11: "TYPING"}

# Hardware relays (ESP32 / Raspberry Pi, docs/PROTOCOL.md): both
# advertise this exact local name and hello with a hardware app id +
# relay peerId prefix. A hardware relay is infrastructure, not a
# person: clients never list/message it as a peer.
RELAY_DEVICE_NAME = "PlaneChat Relay"
HARDWARE_RELAY_APPS = ("planechat-esp32-relay", "planechat-pi-relay")


def is_hardware_relay_peer(peer) -> bool:
    if not isinstance(peer, dict):
        return False
    if peer.get("app") in HARDWARE_RELAY_APPS:
        return True
    peer_id = str(peer.get("peerId") or peer.get("id") or "")
    if peer_id.startswith("pc:"):
        peer_id = peer_id[3:]
    if peer_id.startswith(("esp32-relay-", "pi-relay-")):
        return True
    name = peer.get("deviceName") or peer.get("name") or ""
    return (not peer.get("app") and name == RELAY_DEVICE_NAME
            and (peer.get("relay") is True
                 or peer.get("identified") is not True))

ACK_OK = 0
ACK_MALFORMED = 1
ACK_STORED_AT_RELAY = 2
ACK_PRIVATE_REJECTED = 3

_PEER_ID_RE = re.compile(r"[^A-Za-z0-9._-]")
_HEX32 = re.compile(r"^[0-9a-fA-F]{32}$")
_HEX64 = re.compile(r"^[0-9a-fA-F]{64}$")


def crc32(data: bytes) -> int:
    """CRC-32 IEEE. Check: b'123456789' -> 0xCBF43926."""
    return binascii.crc32(data) & 0xFFFFFFFF


def clamp_frame_bytes(n) -> int:
    if not isinstance(n, (int, float)):
        return MIN_FRAME_BYTES
    return max(MIN_FRAME_BYTES, min(MAX_NEGOTIATED_FRAME, int(n)))


def chunk_payload_bytes(frame_bytes: int) -> int:
    return clamp_frame_bytes(frame_bytes) - HEADER_BYTES - CRC_BYTES


@dataclass
class Frame:
    type: int
    message_id: int
    seq: int
    total: int
    payload: bytes
    relayed: bool = False


def encode_frame(type_: int, message_id: int, payload: bytes = b"",
                 seq: int = 0, total: int = 1, relayed: bool = False) -> bytes:
    if type_ not in TYPE_NAMES:
        raise ValueError(f"unknown frame type {type_}")
    if not (1 <= message_id <= 0xFFFFFFFF):
        raise ValueError("message_id must be a non-zero uint32")
    if not (1 <= total <= MAX_CHUNKS) or not (0 <= seq < total):
        raise ValueError("chunk seq/total out of range")
    if HEADER_BYTES + len(payload) + CRC_BYTES > MAX_FRAME_BYTES:
        raise ValueError("frame too large")
    header = bytes([MAGIC, (VERSION << 4) | type_, 1 if relayed else 0, 0]) \
        + message_id.to_bytes(4, "big") \
        + seq.to_bytes(2, "big") + total.to_bytes(2, "big")
    body = header + payload
    return body + crc32(body).to_bytes(4, "big")


def decode_frame(data: bytes) -> Frame:
    if len(data) < HEADER_BYTES + CRC_BYTES:
        raise ValueError("frame too short")
    if len(data) > MAX_FRAME_BYTES:
        raise ValueError("frame too large")
    if data[0] != MAGIC:
        raise ValueError("bad magic")
    version, type_ = data[1] >> 4, data[1] & 0x0F
    if version != VERSION:
        raise ValueError(f"bad version {version}")
    if type_ not in TYPE_NAMES:
        raise ValueError(f"unknown frame type {type_}")
    message_id = int.from_bytes(data[4:8], "big")
    seq = int.from_bytes(data[8:10], "big")
    total = int.from_bytes(data[10:12], "big")
    if message_id == 0:
        raise ValueError("message_id must be non-zero")
    if not (1 <= total <= MAX_CHUNKS) or seq >= total:
        raise ValueError("chunk seq/total out of range")
    if crc32(data[:-CRC_BYTES]) != int.from_bytes(data[-CRC_BYTES:], "big"):
        raise ValueError("bad CRC")
    return Frame(type_, message_id, seq, total,
                 data[HEADER_BYTES:-CRC_BYTES], bool(data[2] & 1))


def chunk_message(type_: int, message_id: int, payload: bytes,
                  frame_bytes: int, relayed: bool = False) -> list[bytes]:
    per = chunk_payload_bytes(frame_bytes)
    total = max(1, (len(payload) + per - 1) // per)
    if total > MAX_CHUNKS:
        raise ValueError("envelope too large to chunk")
    return [encode_frame(type_, message_id, payload[i * per:(i + 1) * per],
                         seq=i, total=total, relayed=relayed)
            for i in range(total)]


def encode_envelope(obj: dict) -> bytes:
    return json.dumps(obj, separators=(",", ":"), ensure_ascii=False).encode()


def decode_envelope(data: bytes) -> dict:
    obj = json.loads(data.decode("utf-8"))
    if not isinstance(obj, dict):
        raise ValueError("envelope must be a JSON object")
    return obj


def sanitize_peer_id(v):
    if not isinstance(v, str):
        return None
    clean = _PEER_ID_RE.sub("", v)[:64]
    return clean if len(clean) >= 4 else None


def _short_str(v, max_len):
    return isinstance(v, str) and 0 < len(v) <= max_len


# ---- Private mode: 10-character key gate (convenience gate)
# New keys: exactly 10 chars [A-Za-z0-9], case-insensitive,
# normalised to uppercase before PBKDF2/storage/share/display.
# Legacy exactly-5-digit keys are accepted only for an existing
# peer/relay key: entering/verifying it, parsing share/bare codes,
# deriving a verifier, or loading stored state. They are never a
# valid newly set/rotated own key: is_valid_private_key is new-only.
# No symbols or spaces.
PRIVATE_PBKDF2_ITERATIONS = 60000
PRIVATE_MAX_ATTEMPTS = 5
PRIVATE_COOLDOWN_S = 60.0


_PRIVATE_KEY_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"


def is_valid_private_key(key):
    return isinstance(key, str) and \
        re.fullmatch(r"[A-Za-z0-9]{10}", key) is not None


def is_legacy_private_key(key):
    return isinstance(key, str) and \
        re.fullmatch(r"[0-9]{5}", key) is not None


def is_accepted_private_key(key):
    return is_valid_private_key(key) or is_legacy_private_key(key)


def normalize_private_key(key):
    return key.upper() if is_accepted_private_key(key) else None


def generate_private_key():
    # secrets.choice is unbiased over the 36-char alphabet.
    return "".join(secrets.choice(_PRIVATE_KEY_ALPHABET)
                   for _ in range(10))


def derive_private_verifier(key, salt_hex, iterations=PRIVATE_PBKDF2_ITERATIONS):
    normalized = normalize_private_key(key)
    if normalized is None:
        raise ValueError("invalid private key")
    if not _HEX32.match(salt_hex or ""):
        raise ValueError("salt must be 32 hex chars")
    return hashlib.pbkdf2_hmac(
        "sha256", normalized.encode(),
        bytes.fromhex(salt_hex), iterations).hex()


def private_proof_from_verifier(verifier, challenge, context):
    data = f"planechat-private-v1:{verifier}:{challenge}:{context}".encode()
    return hashlib.sha256(data).hexdigest()


def private_proof(key, salt_hex, challenge, context,
                  iterations=PRIVATE_PBKDF2_ITERATIONS):
    return private_proof_from_verifier(
        derive_private_verifier(key, salt_hex, iterations), challenge, context)


def verify_private_proof(verifier, challenge, context, proof):
    if not isinstance(proof, str) or not _HEX64.match(proof):
        return False
    expected = private_proof_from_verifier(verifier, challenge, context)
    return hmac.compare_digest(expected, proof.lower())


def sanitize_private_block(v):
    if not isinstance(v, dict) or v.get("required") is not True:
        return None
    if not _HEX32.match(v.get("salt") or "") or \
            not _HEX32.match(v.get("challenge") or ""):
        return None
    return {"required": True, "salt": v["salt"].lower(),
            "challenge": v["challenge"].lower()}


class PrivateGate:
    """Rate-limiting gate for one private identity (per connection)."""

    def __init__(self, verifier, salt, challenge,
                 max_attempts=PRIVATE_MAX_ATTEMPTS,
                 cooldown_s=PRIVATE_COOLDOWN_S, now=time.monotonic):
        self.verifier, self.salt, self.challenge = verifier, salt, challenge
        self.max_attempts, self.cooldown_s, self._now = \
            max_attempts, cooldown_s, now
        self.failures = 0
        self.cooldown_until = 0.0

    def hello_block(self):
        return {"required": True, "salt": self.salt,
                "challenge": self.challenge}

    def attempt(self, proof, context):
        t = self._now()
        if t < self.cooldown_until:
            return {"ok": False, "reason": "cooldown",
                    "retryAfterMs": int((self.cooldown_until - t) * 1000)}
        if verify_private_proof(self.verifier, self.challenge, context, proof):
            self.failures = 0
            return {"ok": True}
        self.failures += 1
        if self.failures >= self.max_attempts:
            self.cooldown_until = t + self.cooldown_s
            self.failures = 0
            return {"ok": False, "reason": "cooldown",
                    "retryAfterMs": int(self.cooldown_s * 1000)}
        return {"ok": False, "reason": "wrong-key",
                "attemptsLeft": self.max_attempts - self.failures}

    def rotate(self, verifier, salt, challenge):
        self.verifier, self.salt, self.challenge = verifier, salt, challenge
        self.failures = 0
        self.cooldown_until = 0.0


def format_share_code(peer_id, key):
    # May format an existing legacy key; new keys are canonicalised.
    if not sanitize_peer_id(peer_id) or not is_accepted_private_key(key):
        return None
    return f"PLANECHAT1:{peer_id}:{normalize_private_key(key)}"


def parse_share_code(text):
    if not isinstance(text, str):
        return None
    trimmed = text.strip()
    m = re.fullmatch(
        r"PLANECHAT1:([A-Za-z0-9._-]{4,64}):([A-Za-z0-9]{10}|[0-9]{5})",
        trimmed, re.IGNORECASE)
    if m:
        return {"peerId": m.group(1),
                "key": normalize_private_key(m.group(2))}
    if is_accepted_private_key(trimmed):
        return {"peerId": None, "key": normalize_private_key(trimmed)}
    return None


# ---- Envelopes -------------------------------------------------------

def _sanitize_directory(v):
    out = []
    if not isinstance(v, list):
        return out
    for entry in v[:32]:
        if not isinstance(entry, dict):
            continue
        peer_id = sanitize_peer_id(entry.get("peerId"))
        if not peer_id:
            continue
        out.append({
            "peerId": peer_id,
            "name": entry["name"] if _short_str(entry.get("name"), 64)
                    else "PlaneChat peer",
            "private": sanitize_private_block(entry.get("private")),
        })
    return out


def validate_hello(env):
    if not isinstance(env, dict) or env.get("kind") not in ("hello", "welcome"):
        return None
    peer_id = sanitize_peer_id(env.get("peerId"))
    if not peer_id:
        return None
    caps = env.get("caps")
    return {
        "peerId": peer_id,
        "name": env["name"] if _short_str(env.get("name"), 64)
                else "PlaneChat peer",
        "app": env["app"] if _short_str(env.get("app"), 64) else "",
        "maxFrame": clamp_frame_bytes(env.get("maxFrame")),
        "caps": [c for c in caps if _short_str(c, 32)][:16]
                if isinstance(caps, list) else [],
        "private": sanitize_private_block(env.get("private")),
        "directory": _sanitize_directory(env.get("directory")),
    }


def make_hello(peer_id, name, max_frame, caps=(), app="planechat-native",
               kind="welcome", private=None, directory=None):
    base = ["chat", "ack", "nack", "crc32"]
    caps_list = list(dict.fromkeys(
        base + [c for c in caps if _short_str(c, 32)]))
    priv = sanitize_private_block(private)
    clean_dir = _sanitize_directory(directory)
    if priv and "private" not in caps_list:
        caps_list.append("private")
    if clean_dir and "directory" not in caps_list:
        caps_list.append("directory")
    env = {"kind": kind, "v": 1, "peerId": peer_id,
           "name": str(name or "PlaneChat")[:64], "app": app,
           "maxFrame": clamp_frame_bytes(max_frame), "caps": caps_list[:16]}
    if priv:
        env["private"] = priv
    if clean_dir:
        env["directory"] = clean_dir
    return env


def validate_chat(env, max_chars=MAX_TEXT_CHARS):
    if not isinstance(env, dict) or env.get("kind") != "chat":
        return None
    if not _short_str(env.get("id"), 128):
        return None
    text = env.get("text")
    if not isinstance(text, str) or not text or len(text) > max_chars:
        return None
    out = {"id": env["id"], "text": text,
           "ts": env["ts"] if isinstance(env.get("ts"), (int, float)) else None,
           "from": None, "to": None, "hops": 0,
           "auth": env["auth"].lower()
                   if isinstance(env.get("auth"), str)
                   and _HEX64.match(env["auth"]) else None}
    frm = env.get("from")
    if isinstance(frm, dict):
        pid = sanitize_peer_id(frm.get("peerId"))
        if pid:
            out["from"] = {"peerId": pid,
                           "name": frm["name"]
                           if _short_str(frm.get("name"), 64)
                           else "PlaneChat peer"}
    if env.get("to") == "*":
        out["to"] = "*"
    elif env.get("to") is not None:
        out["to"] = sanitize_peer_id(env.get("to"))
    hops = env.get("hops")
    if isinstance(hops, int) and hops > 0:
        out["hops"] = min(hops, 255)
    return out


def make_chat(msg_id, text, ts=None, from_=None, to=None, hops=0, auth=None):
    env = {"kind": "chat", "v": 1, "id": msg_id, "text": text,
           "ts": int(time.time() * 1000) if ts is None else ts}
    if from_ and sanitize_peer_id(from_.get("peerId")):
        env["from"] = {"peerId": sanitize_peer_id(from_["peerId"]),
                       "name": str(from_.get("name") or "PlaneChat peer")[:64]}
    if to == "*":
        env["to"] = "*"
    elif to and sanitize_peer_id(to):
        env["to"] = sanitize_peer_id(to)
    if isinstance(hops, int) and hops > 0:
        env["hops"] = min(hops, 255)
    if isinstance(auth, str) and _HEX64.match(auth):
        env["auth"] = auth.lower()
    return env


def encode_nack_payload(missing, max_seqs=200) -> bytes:
    cap = max_seqs if isinstance(max_seqs, int) and max_seqs > 0 else 200
    return b"".join(int(s).to_bytes(2, "big") for s in list(missing)[:cap])


def decode_nack_payload(payload: bytes) -> list[int]:
    if not payload or len(payload) % 2:
        return []
    return [int.from_bytes(payload[i:i + 2], "big")
            for i in range(0, len(payload), 2)]


class Reassembler:
    """Chunk reassembly with duplicate handling (mirror of JS)."""

    def __init__(self, max_envelope_bytes=MAX_ENVELOPE_BYTES, ttl_s=30.0,
                 remember_completed=256, max_partials=32,
                 now=time.monotonic):
        self.max_envelope_bytes = max_envelope_bytes
        self.ttl_s = ttl_s
        self.remember_completed = remember_completed
        self.max_partials = max_partials
        self._now = now
        self._partials = {}
        self._completed = deque()
        self._completed_set = set()

    def reset(self):
        self._partials.clear()

    def push(self, frame: Frame) -> dict:
        t = self._now()
        for mid in [m for m, p in self._partials.items()
                    if t - p["started"] > self.ttl_s]:
            del self._partials[mid]
        if frame.message_id in self._completed_set:
            return {"status": "duplicate", "messageId": frame.message_id}
        p = self._partials.get(frame.message_id)
        if p is None:
            if len(self._partials) >= self.max_partials:
                return {"status": "dropped", "messageId": frame.message_id,
                        "reason": "too many partial messages"}
            p = {"type": frame.type, "total": frame.total, "chunks": {},
                 "bytes": 0, "started": t, "saw_last": False}
            self._partials[frame.message_id] = p
        if p["total"] != frame.total or p["type"] != frame.type:
            del self._partials[frame.message_id]
            return {"status": "dropped", "messageId": frame.message_id,
                    "reason": "inconsistent chunk header"}
        if frame.seq == frame.total - 1:
            p["saw_last"] = True
        if frame.seq not in p["chunks"]:
            p["bytes"] += len(frame.payload)
            if p["bytes"] > self.max_envelope_bytes:
                del self._partials[frame.message_id]
                return {"status": "dropped", "messageId": frame.message_id,
                        "reason": "envelope too large"}
            p["chunks"][frame.seq] = frame.payload
        if len(p["chunks"]) < frame.total:
            return {"status": "pending", "messageId": frame.message_id,
                    "received": len(p["chunks"]), "total": frame.total,
                    "missing": [i for i in range(frame.total)
                                if i not in p["chunks"]],
                    "sawLast": p["saw_last"]}
        payload = b"".join(p["chunks"][i] for i in range(frame.total))
        del self._partials[frame.message_id]
        self._completed.append(frame.message_id)
        self._completed_set.add(frame.message_id)
        while len(self._completed) > self.remember_completed:
            self._completed_set.discard(self._completed.popleft())
        return {"status": "complete", "messageId": frame.message_id,
                "type": frame.type, "payload": payload}


# ---- Relay core ------------------------------------------------------

@dataclass
class _Central:
    conn_id: object
    att_payload: int = MIN_FRAME_BYTES
    peer_id: str | None = None
    name: str = ""
    central_max_frame: int = MIN_FRAME_BYTES
    reassembler: Reassembler = field(default_factory=Reassembler)
    outbox: deque = field(default_factory=deque)
    in_flight: dict | None = None
    private: dict | None = None
    authed: bool = False
    gate: object = None

    def send_frame_bytes(self) -> int:
        return clamp_frame_bytes(min(self.att_payload, self.central_max_frame))



class RelayCore:
    """Transport-agnostic peripheral: hello/welcome, directory,
    routing, store-and-forward, private-mode gate.

    Adapter calls connect/receive/disconnect/tick and provides
    send_frame(conn_id, bytes). on_local_message(msg) gets chat
    addressed to the relay app itself. log(str) is metadata only —
    never message text.
    """

    def __init__(self, *, peer_id, name, send_frame, on_local_message=None,
                 log=lambda _line: None, now=time.monotonic,
                 ack_timeout_s=4.0, max_retries=3,
                 store_ttl_s=3600.0, max_stored_per_peer=100,
                 app="planechat-native", private_key=None):
        if not sanitize_peer_id(peer_id):
            raise ValueError("peer_id must be 4-64 chars of [A-Za-z0-9._-]")
        self.peer_id = peer_id
        self.name = name
        self.app = app
        self._send_frame = send_frame
        self._on_local = on_local_message or (lambda _msg: None)
        self._log = log
        self._now = now
        self.ack_timeout_s = ack_timeout_s
        self.max_retries = max_retries
        self.store_ttl_s = store_ttl_s
        self.max_stored_per_peer = max_stored_per_peer
        self.centrals: dict[object, _Central] = {}
        # One messageId space for all centrals: broadcast-notify
        # transports (BlueZ D-Bus) show every central every frame,
        # so per-central ids would collide in their reassemblers.
        self._next_message_id = 1
        self.stored: dict[str, deque] = {}
        self._seen: deque = deque()
        self._seen_set: set = set()
        self._local_counter = 0
        self._private = None
        if private_key is not None:
            # Existing/loaded key: a legacy 5-digit key still derives
            # (see derive_private_verifier); rotation below is new-only.
            salt, challenge = secrets.token_hex(16), secrets.token_hex(16)
            self._private = {
                "salt": salt, "challenge": challenge,
                "verifier": derive_private_verifier(private_key, salt)}
        self.stats = {"rx_frames": 0, "bad_frames": 0, "delivered_local": 0,
                      "forwarded": 0, "stored": 0, "dropped": 0,
                      "duplicates": 0, "private_rejected": 0}

    # lifecycle
    def connect(self, conn_id, att_payload=MIN_FRAME_BYTES):
        c = self.centrals.get(conn_id)
        if c is None:
            c = _Central(conn_id)
            self.centrals[conn_id] = c
        c.att_payload = max(MIN_FRAME_BYTES, int(att_payload))
        self._log(f"central connected ({conn_id}), ATT payload {c.att_payload}")
        return c

    def disconnect(self, conn_id):
        c = self.centrals.pop(conn_id, None)
        if c is not None:
            self._log(f"central disconnected ({c.peer_id or conn_id})")
            pending = ([c.in_flight] if c.in_flight else []) + list(c.outbox)
            for item in reversed(pending):
                if item and item.get("store_key"):
                    self._store(item["store_key"], item["envelope"], front=True)
            if c.peer_id:
                self._push_directory(exclude=None)

    def update_att_payload(self, conn_id, att_payload):
        c = self.centrals.get(conn_id)
        if not c:
            return
        att_payload = max(MIN_FRAME_BYTES, int(att_payload))
        if att_payload == c.att_payload:
            return
        c.att_payload = att_payload
        if c.peer_id:
            self._queue_envelope(c, HELLO, self._hello_env(c, kind="hello"),
                                 expect_ack=False)

    def _directory(self, exclude):
        return [{"peerId": c.peer_id, "name": c.name or "PlaneChat peer",
                 **({"private": c.private} if c.private else {})}
                for c in self.centrals.values()
                if c.peer_id and c is not exclude]

    def _hello_env(self, c: _Central, kind="welcome"):
        priv = None
        if self._private:
            priv = {"required": True, "salt": self._private["salt"],
                    "challenge": self._private["challenge"]}
        return make_hello(self.peer_id, self.name,
                          clamp_frame_bytes(c.att_payload), app=self.app,
                          kind=kind, caps=["relay", "directory"], private=priv,
                          directory=self._directory(exclude=c))

    def _push_directory(self, exclude):
        """Directory is a snapshot; when someone joins/leaves, push a
        fresh hello to the other identified centrals so Nearby does
        not wait for a manual re-hello. Clients reply welcome, which
        does not re-trigger this (only identity changes do)."""
        for other in list(self.centrals.values()):
            if other is exclude or not other.peer_id:
                continue
            self._queue_envelope(other, HELLO,
                                 self._hello_env(other, kind="hello"),
                                 expect_ack=False)

    def rotate_private_key(self, new_key):
        if not is_valid_private_key(new_key):
            raise ValueError("private key must be 10 letters/digits")
        salt, challenge = secrets.token_hex(16), secrets.token_hex(16)
        self._private = {
            "salt": salt, "challenge": challenge,
            "verifier": derive_private_verifier(new_key, salt)}
        for c in self.centrals.values():
            c.authed = False
            c.gate = None
            if c.peer_id:
                self._queue_envelope(c, HELLO, self._hello_env(c, kind="hello"),
                                     expect_ack=False)

    def _gate_for(self, c: _Central):
        if not self._private:
            return None
        if c.gate is None:
            c.gate = PrivateGate(self._private["verifier"],
                                 self._private["salt"],
                                 self._private["challenge"], now=self._now)
        return c.gate

    # outbound
    def _emit(self, c: _Central, frame: bytes):
        try:
            self._send_frame(c.conn_id, frame)
        except Exception as exc:
            self.stats["dropped"] += 1
            self._log(f"notify failed to {c.peer_id or c.conn_id}: {exc}")

    def _queue_envelope(self, c, type_, envelope, expect_ack=True,
                        store_key=None):
        c.outbox.append({"type": type_, "envelope": envelope,
                         "expect_ack": expect_ack, "store_key": store_key})
        self._pump(c)

    def _pump(self, c: _Central):
        if c.in_flight is not None or not c.outbox:
            return
        item = c.outbox.popleft()
        message_id = self._next_message_id
        self._next_message_id = \
            (self._next_message_id + 1) & 0xFFFFFFFF or 1
        frames = chunk_message(item["type"], message_id,
                               encode_envelope(item["envelope"]),
                               c.send_frame_bytes())
        if not item["expect_ack"]:
            for f in frames:
                self._emit(c, f)
            self._pump(c)
            return
        c.in_flight = {**item, "message_id": message_id, "frames": frames,
                       "sent_at": self._now(), "retries": 0}
        for f in frames:
            self._emit(c, f)

    def _finish_in_flight(self, c: _Central, ok: bool):
        item, c.in_flight = c.in_flight, None
        if item is None:
            return
        if not ok and item.get("store_key"):
            self._store(item["store_key"], item["envelope"], front=True)
        self._pump(c)

    def tick(self):
        now = self._now()
        for c in list(self.centrals.values()):
            f = c.in_flight
            if f and now - f["sent_at"] >= self.ack_timeout_s:
                if f["retries"] >= self.max_retries:
                    self.stats["dropped"] += 1
                    self._finish_in_flight(c, ok=False)
                else:
                    f["retries"] += 1
                    f["sent_at"] = now
                    for frame in f["frames"]:
                        self._emit(c, frame)
        for key in list(self.stored):
            q = self.stored[key]
            while q and now - q[0][0] > self.store_ttl_s:
                q.popleft()
                self.stats["dropped"] += 1
            if not q:
                del self.stored[key]

    # store-and-forward
    def _store(self, key, envelope, front=False):
        q = self.stored.setdefault(key, deque())
        if front:
            q.appendleft((self._now(), envelope))
        else:
            q.append((self._now(), envelope))
        while len(q) > self.max_stored_per_peer:
            if front:
                q.pop()
            else:
                q.popleft()
            self.stats["dropped"] += 1
        self.stats["stored"] += 1

    def _flush_stored(self, c: _Central):
        if not c.peer_id:
            return
        for key in (c.peer_id, "*"):
            q = self.stored.get(key)
            if not q:
                continue
            keep = deque()
            for stored_at, env in q:
                origin = (env.get("from") or {}).get("peerId")
                if key == "*" and origin == c.peer_id:
                    keep.append((stored_at, env))
                    continue
                self._queue_envelope(c, CHAT, env, store_key=key)
            if keep:
                self.stored[key] = keep
            else:
                self.stored.pop(key, None)

    def _central_for_peer(self, peer_id):
        for c in self.centrals.values():
            if c.peer_id == peer_id:
                return c
        return None

    def _remember_seen(self, key):
        self._seen_set.add(key)
        self._seen.append(key)
        while len(self._seen) > 512:
            self._seen_set.discard(self._seen.popleft())

    def send_local(self, text, to="*", msg_id=None, auth=None):
        self._local_counter += 1
        env = make_chat(
            msg_id or f"relay-{int(self._now() * 1000)}-{self._local_counter}",
            text[:MAX_TEXT_CHARS],
            from_={"peerId": self.peer_id, "name": self.name},
            to=to, auth=auth)
        return self._route(env, sender=None)

    def _route(self, env, sender) -> int:
        msg = validate_chat(env)
        if msg is None:
            return ACK_MALFORMED
        if msg["hops"] > MAX_HOPS:
            self.stats["dropped"] += 1
            return ACK_MALFORMED
        origin = msg["from"] or (
            {"peerId": sender.peer_id, "name": sender.name or "PlaneChat peer"}
            if sender is not None and sender.peer_id else
            {"peerId": self.peer_id, "name": self.name})
        seen_key = (origin["peerId"], msg["id"])
        if sender is not None and seen_key in self._seen_set:
            self.stats["duplicates"] += 1
            return ACK_OK
        # Private relay: unauthenticated sender needs per-message proof.
        if sender is not None and self._private and not sender.authed:
            res = self._gate_for(sender).attempt(
                msg.get("auth"), f"{self.peer_id}:{origin['peerId']}:{msg['id']}")
            if not res["ok"]:
                self.stats["dropped"] += 1
                self.stats["private_rejected"] += 1
                self._log(f"private mode: rejected chat from "
                          f"{origin['peerId']} ({res['reason']})")
                return ACK_PRIVATE_REJECTED
        # Private destination: relay can't verify, phone does; reject
        # early if proof absent.
        if sender is not None and msg["to"] not in (None, "*", self.peer_id):
            dest = self._central_for_peer(msg["to"])
            if dest is not None and dest.private and not msg.get("auth"):
                self.stats["dropped"] += 1
                self.stats["private_rejected"] += 1
                return ACK_PRIVATE_REJECTED
        self._remember_seen(seen_key)
        out = make_chat(msg["id"], msg["text"], ts=msg["ts"], from_=origin,
                        to=msg["to"], hops=msg["hops"] + 1,
                        auth=msg.get("auth"))
        to = msg["to"]
        if to is None or to == self.peer_id:
            self.stats["delivered_local"] += 1
            try:
                self._on_local({**msg, "from": origin})
            except Exception:
                pass
            return ACK_OK
        if to == "*":
            targets = [c for c in self.centrals.values()
                       if c.peer_id and c is not sender
                       and c.peer_id != origin["peerId"]]
            if not targets:
                self._store("*", out)
                return ACK_STORED_AT_RELAY
            for c in targets:
                self._queue_envelope(c, CHAT, out, store_key="*")
                self.stats["forwarded"] += 1
            return ACK_OK
        target = self._central_for_peer(to)
        if target is not None and target is not sender:
            self._queue_envelope(target, CHAT, out, store_key=to)
            self.stats["forwarded"] += 1
            return ACK_OK
        self._store(to, out)
        return ACK_STORED_AT_RELAY

    # inbound
    def receive(self, conn_id, data: bytes):
        c = self.centrals.get(conn_id) or self.connect(conn_id)
        self.stats["rx_frames"] += 1
        try:
            frame = decode_frame(data)
        except ValueError as exc:
            self.stats["bad_frames"] += 1
            self._log(f"dropped bad frame from {conn_id}: {exc}")
            return
        if frame.type == ACK:
            f = c.in_flight
            if f and f["message_id"] == frame.message_id:
                status = frame.payload[0] if frame.payload else ACK_OK
                self._finish_in_flight(
                    c, ok=status in (ACK_OK, ACK_STORED_AT_RELAY))
            return
        if frame.type == NACK:
            f = c.in_flight
            if f and f["message_id"] == frame.message_id:
                for seq in decode_nack_payload(frame.payload):
                    if seq < len(f["frames"]):
                        self._emit(c, f["frames"][seq])
            return
        if frame.type == PING:
            self._emit(c, encode_frame(PONG, frame.message_id))
            return
        if frame.type in (PONG, BYE):
            return
        if frame.type == TYPING:
            # Typing is direct-only: never relayed, stored or ACKed.
            return
        result = c.reassembler.push(frame)
        if result["status"] == "duplicate":
            if frame.type == CHAT:
                self._emit(c, encode_frame(ACK, frame.message_id,
                                           bytes([ACK_OK])))
            elif frame.type == HELLO:
                self._queue_envelope(c, WELCOME, self._hello_env(c),
                                     expect_ack=False)
            return
        if result["status"] == "pending":
            if result.get("sawLast") and result["missing"]:
                per = max(1, (c.send_frame_bytes() - HEADER_BYTES
                              - CRC_BYTES) // 2)
                missing = result["missing"]
                for i in range(0, len(missing), per):
                    self._emit(c, encode_frame(
                        NACK, frame.message_id,
                        encode_nack_payload(missing[i:i + per], per)))
            return
        if result["status"] != "complete":
            self.stats["dropped"] += 1
            self._log(f"dropped incomplete message: {result.get('reason')}")
            return
        try:
            env = decode_envelope(result["payload"])
        except Exception:
            if frame.type == CHAT:
                self._emit(c, encode_frame(ACK, frame.message_id,
                                           bytes([ACK_MALFORMED])))
            return
        if frame.type in (HELLO, WELCOME):
            hello = validate_hello(env)
            if not hello:
                self._log("ignored malformed hello")
                return
            identity_changed = (c.peer_id != hello["peerId"]
                                or c.name != hello["name"]
                                or c.private != hello.get("private"))
            c.peer_id = hello["peerId"]
            c.name = hello["name"]
            c.central_max_frame = hello["maxFrame"]
            c.private = hello.get("private")
            self._log(f"hello from {hello['name']} ({hello['peerId']})")
            if frame.type == HELLO:
                self._queue_envelope(c, WELCOME, self._hello_env(c),
                                     expect_ack=False)
            if identity_changed:
                self._push_directory(exclude=c)
            if not self._private or c.authed:
                self._flush_stored(c)
            return
        if frame.type == AUTH:
            # Auth addressed to a private person behind the relay is
            # forwarded for them to verify (the relay has no verifier
            # for them); only auth for the relay itself is answered
            # here. Answering "not-required" for someone else's gate
            # would unlock the sender's composer on a lie.
            target_id = env.get("for")
            if isinstance(target_id, str) and target_id != self.peer_id:
                target = self._central_for_peer(target_id)
                if target is not None and target is not c:
                    self._queue_envelope(target, AUTH, env,
                                         expect_ack=False)
                else:
                    self.stats["dropped"] += 1
                return
            gate = self._gate_for(c)
            if gate is None:
                res = {"ok": True, "reason": "not-required"}
            else:
                from_id = env.get("from") if isinstance(env.get("from"), str) \
                    else (c.peer_id or "unknown")
                res = gate.attempt(env.get("proof"),
                                   f"{self.peer_id}:{from_id}")
                c.authed = bool(res["ok"])
                if not res["ok"]:
                    self.stats["private_rejected"] += 1
                self._log("private mode: central "
                          + ("proved the key" if res["ok"]
                             else f"rejected ({res['reason']})"))
            self._queue_envelope(c, AUTH_RESULT, {
                "kind": "auth-result", "v": 1, "ok": bool(res["ok"]),
                "reason": res.get("reason"),
                "retryAfterMs": res.get("retryAfterMs")},
                expect_ack=False)
            if res["ok"]:
                self._flush_stored(c)
            return
        if frame.type == CHAT:
            status = self._route(env, sender=c)
            self._emit(c, encode_frame(ACK, frame.message_id, bytes([status])))
