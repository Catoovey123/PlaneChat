"""Pi relay tests: fake centrals, real shared RelayCore, no D-Bus.

Run: python3 -m unittest discover -s hardware/raspberry-pi/relay -p 'test_*.py'
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                "..", "..", "..", "shared"))
import protocol as P  # noqa: E402
import planechat_pi_relay as pi  # noqa: E402


class FakeCentral:
    """One phone/web page: writes frames in, collects broadcast out."""

    def __init__(self, relay, conn_id, peer_id, name, max_frame=182):
        self.relay, self.conn_id = relay, conn_id
        self.peer_id, self.name, self.max_frame = peer_id, name, max_frame
        self.inbox = []          # raw broadcast frames seen
        self.envelopes = []      # (type, envelope) reassembled
        self.acks = []           # (message_id, status)
        self._reasm = P.Reassembler()
        self._next_id = 100

    def on_broadcast(self, frame_bytes):
        self.inbox.append(frame_bytes)
        frame = P.decode_frame(frame_bytes)
        if frame.type == P.ACK:
            self.acks.append((frame.message_id,
                              frame.payload[0] if frame.payload else 0))
            return
        if frame.type in (P.PING, P.PONG, P.NACK, P.BYE, P.TYPING):
            return
        result = self._reasm.push(frame)
        if result["status"] == "complete":
            self.envelopes.append(
                (frame.type, P.decode_envelope(result["payload"])))

    def send(self, type_, envelope, frame_bytes=20):
        self._next_id += 1
        mid = self._next_id
        for frame in P.chunk_message(
                type_, mid, P.encode_envelope(envelope), frame_bytes):
            self.relay.write_inbox(self.conn_id, frame, mtu=247)
        return mid

    def hello(self, private=None):
        env = P.make_hello(self.peer_id, self.name, self.max_frame,
                           kind="hello", app="planechat-web",
                           private=private)
        return self.send(P.HELLO, env)

    def chat(self, text, to, msg_id="m1", auth=None):
        env = P.make_chat(msg_id, text,
                          from_={"peerId": self.peer_id, "name": self.name},
                          to=to, auth=auth)
        return self.send(P.CHAT, env)

    def ack(self, message_id, status=P.ACK_OK):
        self.relay.write_inbox(
            self.conn_id,
            P.encode_frame(P.ACK, message_id, bytes([status])), mtu=247)

    def welcomes(self):
        return [e for t, e in self.envelopes if t == P.WELCOME]

    def chats(self):
        return [e for t, e in self.envelopes if t == P.CHAT]


def make_relay(**kwargs):
    centrals = []
    relay = pi.PiRelay(
        lambda frame: [c.on_broadcast(frame) for c in centrals],
        peer_id="pi-relay-test01", log=lambda _line: None, **kwargs)
    return relay, centrals


def join(relay, centrals, conn_id, peer_id, name, **kw):
    central = FakeCentral(relay, conn_id, peer_id, name, **kw)
    centrals.append(central)
    relay.central_subscribed(conn_id, mtu=247)
    central.hello()
    return central


class PiRelayTest(unittest.TestCase):
    def test_identity_constants_match_protocol_doc(self):
        self.assertEqual(P.RELAY_DEVICE_NAME, "PlaneChat Relay")
        self.assertEqual(pi.APP_TAG, "planechat-pi-relay")
        self.assertTrue(P.is_hardware_relay_peer(
            {"app": "planechat-pi-relay", "peerId": "pi-relay-abc123"}))
        self.assertTrue(P.is_hardware_relay_peer(
            {"app": "planechat-esp32-relay", "peerId": "esp32-relay-abc123"}))
        self.assertFalse(P.is_hardware_relay_peer(
            {"app": "planechat-ios", "peerId": "ios-abc123",
             "name": "PlaneChat Relay", "identified": True, "relay": True}))
        self.assertRegex(pi.default_peer_id(), r"^pi-relay-[0-9a-f]{6}$")

    def test_welcome_directory_and_join_push(self):
        relay, centrals = make_relay()
        ana = join(relay, centrals, "dev-a", "phone-ana1", "Ana")
        welcome = ana.welcomes()[-1]
        self.assertEqual(welcome["peerId"], "pi-relay-test01")
        self.assertEqual(welcome["name"], "PlaneChat Relay")
        self.assertEqual(welcome["app"], "planechat-pi-relay")
        self.assertIn("relay", welcome["caps"])
        self.assertIn("directory", welcome["caps"])
        self.assertNotIn("directory", welcome)  # alone: nobody else

        ben = join(relay, centrals, "dev-b", "phone-ben1", "Ben")
        ben_welcome = ben.welcomes()[-1]
        self.assertEqual([d["peerId"] for d in ben_welcome["directory"]],
                         ["phone-ana1"])
        # Ana gets a directory push (hello) naming Ben, no re-join needed.
        pushes = [e for t, e in ana.envelopes
                  if t == P.HELLO and e.get("directory")]
        self.assertTrue(pushes)
        self.assertEqual(pushes[-1]["directory"][0]["peerId"], "phone-ben1")

    def test_chat_routed_acked_and_spill_is_addressed(self):
        relay, centrals = make_relay()
        ana = join(relay, centrals, "dev-a", "phone-ana1", "Ana")
        ben = join(relay, centrals, "dev-b", "phone-ben1", "Ben")
        mid = ana.chat("gate 4?", to="phone-ben1", msg_id="c1")
        # Relay ACKs Ana accepted (routed live), Ben gets the chat
        # with hops incremented and end-to-end id preserved.
        self.assertIn((mid, P.ACK_OK), ana.acks)
        chats = [c for c in ben.chats() if c["id"] == "c1"]
        self.assertEqual(len(chats), 1)
        self.assertEqual(chats[0]["text"], "gate 4?")
        self.assertEqual(chats[0]["from"]["peerId"], "phone-ana1")
        self.assertEqual(chats[0]["hops"], 1)
        # Duplicate resend dedupes: re-ACK, no second delivery.
        ana.chat("gate 4?", to="phone-ben1", msg_id="c1")
        self.assertEqual(len([c for c in ben.chats() if c["id"] == "c1"]), 1)

    def test_store_and_forward_then_flush_on_join(self):
        relay, centrals = make_relay()
        ana = join(relay, centrals, "dev-a", "phone-ana1", "Ana")
        mid = ana.chat("see you at seats", to="phone-ben1", msg_id="c2")
        self.assertIn((mid, P.ACK_STORED_AT_RELAY), ana.acks)
        ben = join(relay, centrals, "dev-b", "phone-ben1", "Ben")
        self.assertEqual([c["id"] for c in ben.chats()], ["c2"])

    def test_typing_and_bad_frames_dropped(self):
        relay, centrals = make_relay()
        ana = join(relay, centrals, "dev-a", "phone-ana1", "Ana")
        ben = join(relay, centrals, "dev-b", "phone-ben1", "Ben")
        before = len(ben.inbox)
        env = {"kind": "typing", "v": 1, "ts": 1,
               "from": {"peerId": "phone-ana1", "name": "Ana"},
               "to": "phone-ben1", "typing": True}
        ana.send(P.TYPING, env)
        self.assertEqual(len(ben.inbox), before)  # never relayed
        relay.write_inbox("dev-a", b"\x00garbage-frame-1234", mtu=247)
        relay.write_inbox("dev-a", P.encode_frame(P.PING, 42), mtu=247)
        pongs = [f for f in ana.inbox
                 if P.decode_frame(f).type == P.PONG]
        self.assertTrue(pongs)

    def test_leave_pushes_directory(self):
        relay, centrals = make_relay()
        ana = join(relay, centrals, "dev-a", "phone-ana1", "Ana")
        join(relay, centrals, "dev-b", "phone-ben1", "Ben")
        ana.envelopes.clear()
        relay.central_disconnected("dev-b")
        pushes = [e for t, e in ana.envelopes if t == P.HELLO]
        self.assertTrue(pushes)
        self.assertNotIn("directory", pushes[-1])  # Ben gone, Ana alone

    def test_private_relay_requires_key(self):
        # Legacy 5-digit relay key: an existing gate keeps working.
        relay, centrals = make_relay(private_key="12345")
        ana = join(relay, centrals, "dev-a", "phone-ana1", "Ana")
        ben = join(relay, centrals, "dev-b", "phone-ben1", "Ben")
        welcome = ana.welcomes()[-1]
        self.assertTrue(welcome["private"]["required"])
        mid = ana.chat("secret", to="phone-ben1", msg_id="c3")
        self.assertIn((mid, P.ACK_PRIVATE_REJECTED), ana.acks)
        self.assertEqual(ben.chats(), [])
        # AUTH with the right key, then chat flows.
        proof = P.private_proof("12345", welcome["private"]["salt"],
                                welcome["private"]["challenge"],
                                "pi-relay-test01:phone-ana1")
        ana.send(P.AUTH, {"kind": "auth", "v": 1,
                          "for": "pi-relay-test01",
                          "from": "phone-ana1", "proof": proof})
        results = [e for t, e in ana.envelopes if t == P.AUTH_RESULT]
        self.assertTrue(results and results[-1]["ok"])
        mid = ana.chat("secret", to="phone-ben1", msg_id="c4")
        self.assertIn((mid, P.ACK_OK), ana.acks)
        self.assertEqual([c["id"] for c in ben.chats()], ["c4"])

    def test_chat_to_relay_itself_not_delivered_to_people(self):
        relay, centrals = make_relay()
        ana = join(relay, centrals, "dev-a", "phone-ana1", "Ana")
        ben = join(relay, centrals, "dev-b", "phone-ben1", "Ben")
        mid = ana.chat("hello relay", to="pi-relay-test01", msg_id="c5")
        self.assertIn((mid, P.ACK_OK), ana.acks)
        self.assertEqual(ben.chats(), [])



class RelayKeyTest(unittest.TestCase):
    def test_env_new_key_normalised_uppercase(self):
        logs = []
        key = pi.relay_key_from_env(
            {"PLANECHAT_RELAY_KEY": "a1b2c3d4e5"}, log=logs.append)
        self.assertEqual(key, "A1B2C3D4E5")
        self.assertEqual(logs, [])

    def test_env_unset_is_open_relay(self):
        self.assertIsNone(pi.relay_key_from_env({}, log=lambda _l: None))
        self.assertIsNone(pi.relay_key_from_env(
            {"PLANECHAT_RELAY_KEY": ""}, log=lambda _l: None))

    def test_env_legacy_key_accepted_with_rotate_warning(self):
        logs = []
        key = pi.relay_key_from_env(
            {"PLANECHAT_RELAY_KEY": "12345"}, log=logs.append)
        self.assertEqual(key, "12345")
        self.assertEqual(len(logs), 1)
        self.assertIn("legacy 5-digit", logs[0])
        self.assertIn("rotate", logs[0])
        self.assertNotIn("12345", logs[0])  # never log the key

    def test_env_invalid_keys_rejected(self):
        for bad in ("ABC123",            # too short
                    "A1B2C3D4E5F",       # too long
                    "A1B2C3D4E!",        # symbol
                    "A1B2 C3D4E",        # space
                    "1234",              # short digits
                    "123456",            # 6 digits is not a key
                    "abcdefghij ",       # trailing space
                    "A1B2C3D4E\n",      # trailing newline
                    "12345\n"):         # legacy + newline
            with self.assertRaises(SystemExit, msg=bad):
                pi.relay_key_from_env(
                    {"PLANECHAT_RELAY_KEY": bad}, log=lambda _l: None)

    def test_normalize_relay_key(self):
        self.assertEqual(pi.normalize_relay_key("aBcDeFgHiJ"),
                         "ABCDEFGHIJ")
        self.assertEqual(pi.normalize_relay_key("0123456789"),
                         "0123456789")
        self.assertEqual(pi.normalize_relay_key("12345"), "12345")
        self.assertTrue(pi.is_legacy_relay_key("12345"))
        self.assertFalse(pi.is_legacy_relay_key("A1B2C3D4E5"))
        with self.assertRaises(ValueError):
            pi.normalize_relay_key("not a key!")

    def test_new_key_gate_verifies_canonical_proof(self):
        # Relay configured with a lowercase new key; a proof made
        # from the uppercase canonical key must verify.
        relay, centrals = make_relay(private_key="a1b2c3d4e5")
        ana = join(relay, centrals, "dev-a", "phone-ana1", "Ana")
        welcome = ana.welcomes()[-1]
        self.assertTrue(welcome["private"]["required"])
        proof = P.private_proof("A1B2C3D4E5",
                                welcome["private"]["salt"],
                                welcome["private"]["challenge"],
                                "pi-relay-test01:phone-ana1")
        ana.send(P.AUTH, {"kind": "auth", "v": 1,
                          "for": "pi-relay-test01",
                          "from": "phone-ana1", "proof": proof})
        results = [e for t, e in ana.envelopes if t == P.AUTH_RESULT]
        self.assertTrue(results and results[-1]["ok"])


class AuthForwardTest(unittest.TestCase):
    def test_auth_for_private_person_forwarded_not_answered(self):
        relay, centrals = make_relay()
        ana = join(relay, centrals, "dev-a", "phone-ana1", "Ana")
        ben = join(relay, centrals, "dev-b", "phone-ben1", "Ben")
        ana.send(P.AUTH, {"kind": "auth", "v": 1, "for": "phone-ben1",
                          "from": "phone-ana1", "proof": "ab" * 32})
        forwarded = [e for t, e in ben.envelopes if t == P.AUTH]
        self.assertEqual(len(forwarded), 1)
        self.assertEqual(forwarded[0]["for"], "phone-ben1")
        # Relay itself must not claim the key was accepted.
        self.assertEqual(
            [e for t, e in ana.envelopes if t == P.AUTH_RESULT], [])


if __name__ == "__main__":
    unittest.main()
