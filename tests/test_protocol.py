"""PlaneChat Python protocol + relay tests.

Run: python3 -m unittest discover -s tests -p 'test_*.py' -v
No Bluetooth hardware: fake centrals speak the real protocol.
"""
import json
import pathlib
import sys
import unittest

_HERE = pathlib.Path(__file__).resolve()
ROOT = next(p for p in _HERE.parents
            if (p / "shared" / "test_vectors.json").exists())
sys.path.insert(0, str(ROOT / "shared"))
import protocol as P  # noqa: E402


class FakeCentral:
    def __init__(self, core, conn_id, peer_id, name, att_payload=182,
                 private=None):
        self.core, self.conn_id = core, conn_id
        self.peer_id, self.name = peer_id, name
        self.att_payload = att_payload
        self.private = private
        self.messages = []
        self.welcomes = []
        self.acks = []
        self.auth_results = []
        self.reassembler = P.Reassembler()
        self.next_id = 100
        core.connect(conn_id, att_payload=att_payload)

    def on_notify(self, frame_bytes):
        frame = P.decode_frame(frame_bytes)
        if frame.type == P.ACK:
            self.acks.append((frame.message_id,
                              frame.payload[0] if frame.payload else 0))
            return
        if frame.type in (P.NACK, P.PING, P.PONG, P.BYE):
            return
        result = self.reassembler.push(frame)
        if result["status"] != "complete":
            return
        env = P.decode_envelope(result["payload"])
        if frame.type in (P.HELLO, P.WELCOME):
            self.welcomes.append(env)
        elif frame.type == P.AUTH_RESULT:
            self.auth_results.append(env)
        elif frame.type == P.CHAT:
            self.messages.append(env)
            self.core.receive(self.conn_id, P.encode_frame(
                P.ACK, frame.message_id, bytes([P.ACK_OK])))

    def send_envelope(self, type_, env, frame_bytes=20):
        self.next_id += 1
        frames = P.chunk_message(type_, self.next_id,
                                 P.encode_envelope(env), frame_bytes)
        for f in frames:
            self.core.receive(self.conn_id, f)
        return self.next_id

    def hello(self):
        return self.send_envelope(P.HELLO, P.make_hello(
            self.peer_id, self.name, 512, app="planechat-test",
            kind="hello", private=self.private))

    def chat(self, text, to=None, msg_id=None, auth=None):
        env = P.make_chat(msg_id or f"{self.peer_id}-{self.next_id}",
                          text,
                          from_={"peerId": self.peer_id, "name": self.name},
                          to=to, auth=auth)
        return self.send_envelope(P.CHAT, env, frame_bytes=self.att_payload)

    def auth(self, key, salt, challenge, target="relay-phone-1"):
        proof = P.private_proof(key, salt, challenge,
                                f"{target}:{self.peer_id}")
        return self.send_envelope(P.AUTH, {
            "kind": "auth", "v": 1, "for": target,
            "from": self.peer_id, "proof": proof})


def make_core(private_key=None):
    sent, local, logs = {}, [], []
    clock = [1000.0]
    core = P.RelayCore(
        peer_id="relay-phone-1", name="Relay Phone",
        send_frame=lambda conn, frame: sent.setdefault(conn, []).append(frame),
        on_local_message=local.append, log=logs.append,
        now=lambda: clock[0], private_key=private_key)
    return core, sent, local, logs, clock


def wire(sent, *centrals):
    for c in centrals:
        for frame in sent.pop(c.conn_id, []):
            c.on_notify(frame)


class CodecTests(unittest.TestCase):
    def test_shared_vectors(self):
        vectors = json.loads(
            (ROOT / "shared/test_vectors.json").read_text())
        for v in vectors["crc32"]:
            self.assertEqual(P.crc32(v["input"].encode()), v["crc"], v)
        for v in vectors["frames"]:
            frame = P.encode_frame(
                v["type"], v["messageId"],
                bytes.fromhex(v["payloadHex"]),
                seq=v["seq"], total=v["total"])
            self.assertEqual(frame.hex(), v["frameHex"])
            self.assertEqual(
                P.decode_frame(bytes.fromhex(v["frameHex"])).message_id,
                v["messageId"])
        pv = vectors["private"]
        verifier = P.derive_private_verifier(
            pv["key"], pv["salt"], pv["iterations"])
        self.assertEqual(verifier, pv["verifier"])
        self.assertEqual(
            P.private_proof_from_verifier(
                verifier, pv["challenge"], pv["context"]),
            pv["proof"])

    def test_corrupt_frame_rejected(self):
        frame = bytearray(P.encode_frame(P.CHAT, 9, b"hi"))
        for i in (0, 1, 5, 12, len(frame) - 1):
            bad = bytearray(frame)
            bad[i] ^= 1
            with self.assertRaises(ValueError):
                P.decode_frame(bytes(bad))

    def test_chunk_reassemble(self):
        payload = P.encode_envelope(P.make_chat("m1", "héllo 🌍 " * 300))
        for frame_bytes in (20, 182, 512):
            frames = P.chunk_message(P.CHAT, 7, payload, frame_bytes)
            self.assertTrue(all(len(f) <= frame_bytes for f in frames))
            r = P.Reassembler()
            result = None
            for f in reversed(frames):
                result = r.push(P.decode_frame(f))
            self.assertEqual(result["status"], "complete")
            self.assertEqual(result["payload"], payload)


class RelayTests(unittest.TestCase):
    def test_hello_welcome_directory_and_direct_chat(self):
        core, sent, local, _logs, _clock = make_core()
        a = FakeCentral(core, "a", "phone-a1", "Caspar")
        b = FakeCentral(core, "b", "phone-b1", "Friend")
        a.hello(); wire(sent, a, b)
        b.hello(); wire(sent, a, b)
        # B's welcome lists A in the directory (nearby discovery).
        self.assertEqual(b.welcomes[-1]["kind"], "welcome")
        directory = b.welcomes[-1].get("directory", [])
        self.assertEqual([d["peerId"] for d in directory], ["phone-a1"])
        a.chat("hello relay")
        wire(sent, a, b)
        self.assertEqual(local[-1]["text"], "hello relay")
        self.assertEqual(a.acks[-1][1], P.ACK_OK)

    def test_relay_live_and_store_forward(self):
        core, sent, _local, _logs, _clock = make_core()
        a = FakeCentral(core, "a", "phone-a1", "Caspar")
        b = FakeCentral(core, "b", "phone-b1", "Friend")
        a.hello(); b.hello(); wire(sent, a, b)
        a.chat("hi friend", to="phone-b1", msg_id="r1")
        wire(sent, a, b)
        self.assertEqual(b.messages[-1]["text"], "hi friend")
        self.assertEqual(a.acks[-1][1], P.ACK_OK)
        # B away: stored, hop ack 2, delivered on next hello.
        core.disconnect("b")
        a.chat("while away", to="phone-b1", msg_id="r2")
        wire(sent, a)
        self.assertEqual(a.acks[-1][1], P.ACK_STORED_AT_RELAY)
        b2 = FakeCentral(core, "b2", "phone-b1", "Friend")
        b2.hello(); wire(sent, a, b2)
        self.assertEqual(b2.messages[-1]["text"], "while away")

    def test_dedupe_and_broadcast(self):
        core, sent, local, _logs, _clock = make_core()
        a = FakeCentral(core, "a", "phone-a1", "Caspar")
        b = FakeCentral(core, "b", "phone-b1", "Friend")
        a.hello(); b.hello(); wire(sent, a, b)
        a.chat("once", to="phone-b1", msg_id="dup1")
        a.chat("once", to="phone-b1", msg_id="dup1")
        wire(sent, a, b)
        self.assertEqual(
            len([m for m in b.messages if m["id"] == "dup1"]), 1)
        a.chat("everyone", to="*", msg_id="bc1")
        wire(sent, a, b)
        self.assertEqual(b.messages[-1]["text"], "everyone")

    def test_private_relay_gate_and_cooldown(self):
        core, sent, local, _logs, clock = make_core(
            private_key="A7K9QX2M4P")
        a = FakeCentral(core, "a", "phone-a1", "Caspar")
        a.hello(); wire(sent, a)
        welcome = a.welcomes[-1]
        self.assertIn("private", welcome["caps"])
        salt = welcome["private"]["salt"]
        challenge = welcome["private"]["challenge"]
        # No proof: rejected ACK 3, not delivered.
        a.chat("let me in", msg_id="x1")
        wire(sent, a)
        self.assertEqual(a.acks[-1][1], P.ACK_PRIVATE_REJECTED)
        self.assertEqual(local, [])
        # Wrong key AUTH attempts -> cooldown after max.
        for _ in range(P.PRIVATE_MAX_ATTEMPTS):
            a.auth("Z9Y8X7W6V5", salt, challenge)
            wire(sent, a)
        self.assertEqual(a.auth_results[-1]["reason"], "cooldown")
        # Correct key (lowercase) during cooldown still rejected.
        a.auth("a7k9qx2m4p", salt, challenge)
        wire(sent, a)
        self.assertFalse(a.auth_results[-1]["ok"])
        # After cooldown, correct key works and chat flows.
        clock[0] += P.PRIVATE_COOLDOWN_S + 1
        a.auth("a7k9qx2m4p", salt, challenge)
        wire(sent, a)
        self.assertTrue(a.auth_results[-1]["ok"])
        a.chat("with key", msg_id="x2")
        wire(sent, a)
        self.assertEqual(local[-1]["text"], "with key")

    def test_private_destination_needs_auth_field(self):
        core, sent, _local, _logs, _clock = make_core()
        salt, challenge = "aa" * 16, "bb" * 16
        a = FakeCentral(core, "a", "phone-a1", "Caspar")
        b = FakeCentral(core, "b", "phone-b1", "Friend",
                        private={"required": True, "salt": salt,
                                 "challenge": challenge})
        a.hello(); b.hello(); wire(sent, a, b)
        a.chat("no proof", to="phone-b1", msg_id="d1")
        wire(sent, a, b)
        self.assertEqual(a.acks[-1][1], P.ACK_PRIVATE_REJECTED)
        self.assertEqual(b.messages, [])
        # Legacy 5-digit peer key proof still verifies.
        auth = P.private_proof("12345", salt, challenge,
                               "phone-b1:phone-a1:d2")
        a.chat("with proof", to="phone-b1", msg_id="d2", auth=auth)
        wire(sent, a, b)
        self.assertEqual(b.messages[-1]["text"], "with proof")
        self.assertEqual(b.messages[-1]["auth"], auth)

    def test_private_key_formats(self):
        for key in ("A7K9QX2M4P", "a7k9qx2m4p", "a7K9qX2M4p",
                    "0123456789"):
            self.assertTrue(P.is_valid_private_key(key), key)
            self.assertTrue(P.is_accepted_private_key(key), key)
            self.assertFalse(P.is_legacy_private_key(key), key)
            self.assertEqual(P.normalize_private_key(key), key.upper())
        self.assertTrue(P.is_legacy_private_key("12345"))
        self.assertTrue(P.is_accepted_private_key("12345"))
        self.assertFalse(P.is_valid_private_key("12345"))
        self.assertEqual(P.normalize_private_key("12345"), "12345")
        for key in ("A7K9QX2M4!", "A7K9-QX2M4", "A7K9 QX2M4",
                    " A7K9QX2M4P", "A7K9QX2M4", "A7K9QX2M4PX",
                    "1234", "123456", "", None, 12345):
            self.assertFalse(P.is_valid_private_key(key), key)
            self.assertFalse(P.is_accepted_private_key(key), key)
            self.assertIsNone(P.normalize_private_key(key), key)
        for _ in range(200):
            self.assertRegex(P.generate_private_key(), r"^[A-Z0-9]{10}$")
        salt = "00" * 16
        # Mixed case derives the uppercase verifier; legacy derives.
        self.assertEqual(
            P.derive_private_verifier("a7k9qx2m4p", salt, 1),
            P.derive_private_verifier("A7K9QX2M4P", salt, 1))
        self.assertTrue(P.derive_private_verifier("12345", salt, 1))
        for bad in ("A7K9QX2M4!", "A7K9 QX2M4", "1234"):
            with self.assertRaises(ValueError):
                P.derive_private_verifier(bad, salt, 1)

    def test_share_code_and_rotation(self):
        # New keys canonicalise; existing legacy keys still format/parse.
        self.assertEqual(P.format_share_code("phone-1", "a7k9qx2m4p"),
                         "PLANECHAT1:phone-1:A7K9QX2M4P")
        self.assertEqual(
            P.parse_share_code("PLANECHAT1:phone-1:a7K9qX2M4p"),
            {"peerId": "phone-1", "key": "A7K9QX2M4P"})
        self.assertEqual(P.parse_share_code("a7k9qx2m4p"),
                         {"peerId": None, "key": "A7K9QX2M4P"})
        self.assertEqual(P.format_share_code("phone-1", "12345"),
                         "PLANECHAT1:phone-1:12345")
        self.assertEqual(P.parse_share_code("PLANECHAT1:phone-1:12345"),
                         {"peerId": "phone-1", "key": "12345"})
        self.assertEqual(P.parse_share_code("12345"),
                         {"peerId": None, "key": "12345"})
        self.assertIsNone(P.parse_share_code("nope"))
        self.assertIsNone(
            P.parse_share_code("PLANECHAT1:phone-1:A7K9QX2M4!"))
        self.assertIsNone(P.parse_share_code("A7K9 QX2M4"))
        self.assertIsNone(P.format_share_code("phone-1", "A7K9QX2M4!"))
        # Loaded legacy own key works, but rotating to a legacy or
        # symbol key is rejected; rotating to a new key works.
        core, sent, _local, _logs, _clock = make_core(private_key="11111")
        a = FakeCentral(core, "a", "phone-a1", "Caspar")
        a.hello(); wire(sent, a)
        old = a.welcomes[-1]["private"]
        with self.assertRaises(ValueError):
            core.rotate_private_key("22222")
        with self.assertRaises(ValueError):
            core.rotate_private_key("C3D4E5F6G!")
        core.rotate_private_key("c3d4e5f6g7")
        wire(sent, a)
        # Re-hello carries new salt/challenge; old proof fails.
        new_hello = a.welcomes[-1]
        self.assertNotEqual(new_hello["private"]["salt"], old["salt"])
        a.auth("11111", old["salt"], old["challenge"])
        wire(sent, a)
        self.assertFalse(a.auth_results[-1]["ok"])
        a.auth("C3D4E5F6G7", new_hello["private"]["salt"],
               new_hello["private"]["challenge"])
        wire(sent, a)
        self.assertTrue(a.auth_results[-1]["ok"])


if __name__ == "__main__":
    unittest.main()
