"""PlaneChat Linux tests — stdlib unittest, headless.

Run: python3 -m unittest discover -s apps/linux/tests -v
(GUI construction test needs a display; use xvfb-run.)
"""
import os
import stat
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from planechat_linux import crypto  # noqa: E402
from planechat_linux._protocol import P  # noqa: E402
from planechat_linux.core import CentralSession, PeripheralHost  # noqa: E402
from planechat_linux.model import (AppState, ProfileError,  # noqa: E402
                                   last_seen_label, unread_badge_label)
from planechat_linux.selftest import make_pair, run_self_test  # noqa: E402
from planechat_linux.app import ease_out_cubic  # noqa: E402
from planechat_linux.store import EncryptedStore  # noqa: E402


class CryptoTests(unittest.TestCase):
    def test_rfc8439_vector(self):
        # RFC 8439 §A.5 AEAD test vector.
        key = bytes.fromhex(
            "808182838485868788898a8b8c8d8e8f"
            "909192939495969798999a9b9c9d9e9f")
        nonce = bytes.fromhex("070000004041424344454647")
        aad = bytes.fromhex("50515253c0c1c2c3c4c5c6c7")
        plain = (b"Ladies and Gentlemen of the class of '99: If I could "
                 b"offer you only one tip for the future, sunscreen "
                 b"would be it.")
        ct, tag = crypto.encrypt(key, nonce, plain, aad)
        self.assertEqual(tag.hex(), "1ae10b594f09e26a7e902ecbd0600691")
        self.assertTrue(ct.hex().startswith("d31a8d34648e60db7b86afbc53ef7ec2"))
        self.assertEqual(crypto.decrypt(key, nonce, ct, tag, aad), plain)

    def test_tamper_rejected(self):
        key, nonce = b"k" * 32, b"n" * 12
        ct, tag = crypto.encrypt(key, nonce, b"secret", b"aad")
        with self.assertRaises(ValueError):
            crypto.decrypt(key, nonce, bytes([ct[0] ^ 1]) + ct[1:],
                           tag, b"aad")
        with self.assertRaises(ValueError):
            crypto.decrypt(b"x" * 32, nonce, ct, tag, b"aad")


class StoreTests(unittest.TestCase):
    def test_roundtrip_permissions_and_no_plaintext(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = EncryptedStore(Path(tmp) / "data", Path(tmp) / "cfg")
            state = {"username": "Caspar", "chats": {"p": [
                {"text": "meet at gate 12"}]}}
            store.save(state)
            self.assertEqual(store.load(), state)
            blob = store.data_path.read_bytes()
            self.assertNotIn(b"meet at gate", blob)
            self.assertNotIn(b"Caspar", blob)
            for path in (store.data_path, store.key_path):
                self.assertEqual(stat.S_IMODE(path.stat().st_mode), 0o600)
            # Data folder alone does not decrypt.
            orphan = EncryptedStore(Path(tmp) / "data", Path(tmp) / "nope")
            with self.assertRaises(ValueError):
                orphan.load()

    def test_missing_state_is_none(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = EncryptedStore(Path(tmp) / "d", Path(tmp) / "c")
            self.assertIsNone(store.load())


class ModelTests(unittest.TestCase):
    def test_onboarding_generates_10_char_key(self):
        state = AppState()
        shown = state.complete_onboarding_step1(
            "  Caspar   T ", private=True)
        self.assertEqual(state.username, "Caspar T")
        self.assertTrue(P.is_valid_private_key(shown))
        self.assertEqual(shown, shown.upper())
        saved = state.to_dict()
        self.assertNotIn(shown, str(saved))  # verifier only
        self.assertTrue(state.share_code(shown).startswith("PLANECHAT1:"))

    def test_new_key_rules(self):
        state = AppState({"username": "A"})
        for bad in ("12345", "short", "has space1", "symbo!1234",
                    "toolongkey123"):
            with self.assertRaises(ProfileError):
                state.rotate_own_key(bad)
        self.assertEqual(state.rotate_own_key("ab3def7hjk"),
                         "AB3DEF7HJK")

    def test_relay_is_not_a_person(self):
        state = AppState({"username": "A"})
        state.note_peer("esp32-relay-abc123", "PlaneChat Relay")
        self.assertEqual(state.peers, {})
        self.assertEqual(state.relay_peer_id, "esp32-relay-abc123")

    def test_chat_list_and_outbox(self):
        state = AppState({"username": "A"})
        state.note_peer("peer-1234", "Sam")
        state.add_message("peer-1234", "hi", mine=False, ts=1000)
        state.queue_outbox("peer-1234", "later", msg_id="m1")
        rows = state.chat_list()
        self.assertEqual(rows[0]["name"], "Sam")
        self.assertEqual(state.outbox[0]["text"], "later")

    def test_unread_badge_search_and_recent(self):
        state = AppState({"username": "A"})
        state.note_peer("peer-1111", "Sam", now=1000)
        state.note_peer("peer-2222", "Ana", now=2000)
        state.add_message("peer-1111", "meet at gate 12",
                          mine=False, ts=3000)
        state.add_message("peer-2222", "hello", mine=True, ts=4000)
        state.mark_unread("peer-1111")
        self.assertEqual(state.unread_count, 1)
        self.assertTrue(state.chat_list()[1]["unread"])
        # Search matches name and preview, case-insensitively.
        self.assertEqual([r["name"] for r in state.chat_list("GATE")],
                         ["Sam"])
        self.assertEqual([r["name"] for r in state.chat_list("ana")],
                         ["Ana"])
        self.assertEqual(state.chat_list("zzz"), [])
        # Recent peers: most recently seen first.
        self.assertEqual([p["name"] for p in state.recent_peers()],
                         ["Ana", "Sam"])
        # Unread survives a save/load round-trip; opening clears it.
        restored = AppState(state.to_dict())
        self.assertEqual(restored.unread_ids, {"peer-1111"})
        self.assertTrue(restored.mark_read("peer-1111"))
        self.assertFalse(restored.mark_read("peer-1111"))
        self.assertEqual(unread_badge_label(0), "")
        self.assertEqual(unread_badge_label(3), "3")
        self.assertEqual(unread_badge_label(150), "99+")

    def test_last_seen_label_and_retry_dedupe(self):
        now = 10_000_000_000
        self.assertEqual(last_seen_label(0, now), "")
        self.assertEqual(last_seen_label(now - 30_000, now),
                         "Last seen just now")
        self.assertEqual(last_seen_label(now - 5 * 60_000, now),
                         "Last seen 5m ago")
        self.assertEqual(last_seen_label(now - 2 * 3_600_000, now),
                         "Last seen 2h ago")
        self.assertEqual(last_seen_label(now - 3 * 86_400_000, now),
                         "Last seen 3d ago")
        state = AppState({"username": "A"})
        state.queue_outbox("peer-1111", "hi", msg_id="m1")
        state.queue_outbox("peer-1111", "hi", msg_id="m1")  # retry
        self.assertEqual(len(state.queued_for("peer-1111")), 1)
        self.assertEqual(state.queued_for("peer-2222"), [])


class LoopbackTests(unittest.TestCase):
    def test_self_test_passes(self):
        self.assertEqual(run_self_test(), 0)

    def test_directory_and_relay_routing(self):
        # Guest A and guest B both connect to a Linux host; A messages
        # B through the host directory, B receives it.
        host_state = AppState({"peerId": "linux-host01",
                               "username": "Host", "onboarded": True})
        events = {"a": [], "b": [], "host": []}
        sessions = {}
        host = PeripheralHost(
            host_state,
            lambda frame: [s.receive(frame) for s in sessions.values()
                           if hasattr(s, "receive")],
            events["host"].append)
        for label, peer_id, name in (("a", "linux-aaaa01", "Ana"),
                                     ("b", "linux-bbbb01", "Ben")):
            st = AppState({"peerId": peer_id, "username": name,
                           "onboarded": True})
            conn = f"conn-{label}"
            session = CentralSession(
                st, lambda frame, c=conn: host.write_inbox(c, frame),
                events[label].append)
            sessions[label] = session
            host.central_subscribed(conn)
            session.start()
            sessions[label + "_state"] = st
        directory_ids = {e["peerId"] for e in sessions["a"].directory}
        self.assertIn("linux-bbbb01", directory_ids)
        acks = []
        sessions["a"].send_chat("linux-bbbb01", "via host",
                                msg_id="dir-1", on_ack=acks.append)
        self.assertEqual(acks, [P.ACK_OK])
        ben_msgs = sessions["b_state"].chats.get("linux-aaaa01", [])
        self.assertEqual(ben_msgs[-1]["text"], "via host")

    def test_legacy_peer_key_accepted(self):
        host_state, _g, _h, session, events = make_pair()
        # Simulate a legacy private peer block + 5-digit key entry.
        salt, challenge = "aa" * 16, "bb" * 16
        session.directory = [{"peerId": "old-peer01", "name": "Old",
                              "private": {"required": True,
                                          "salt": salt,
                                          "challenge": challenge}}]
        self.assertTrue(session.prove_key("old-peer01", "12345"))
        self.assertIn("old-peer01", session.state.peer_verifiers)


class RelayGuideTests(unittest.TestCase):
    def test_stages_cover_flash_power_connect_test(self):
        from planechat_linux.app import (RELAY_GUIDE_STAGES,
                                         relay_guide_progress)
        self.assertEqual(set(RELAY_GUIDE_STAGES),
                         {"ESP32", "Raspberry Pi"})
        for device, stages in RELAY_GUIDE_STAGES.items():
            titles = [title for title, _items in stages]
            self.assertEqual(len(titles), 5)
            self.assertTrue(titles[0].startswith("1 · Choose"))
            self.assertTrue(titles[2].startswith("3 · Power"))
            self.assertTrue(titles[3].startswith("4 · Connect"))
            self.assertTrue(titles[4].startswith("5 · Test"))
            done, total = relay_guide_progress(device, set())
            self.assertEqual(done, 0)
            self.assertGreater(total, 5)
            every = {f"{device}-{item}"
                     for _t, items in stages for item in items}
            self.assertEqual(relay_guide_progress(device, every),
                             (total, total))
        # ESP32 flashes, Pi installs; progress is per-device.
        esp = " ".join(item for _t, items
                       in RELAY_GUIDE_STAGES["ESP32"] for item in items)
        pi = " ".join(item for _t, items
                      in RELAY_GUIDE_STAGES["Raspberry Pi"]
                      for item in items)
        self.assertIn("NimBLE-Arduino 2.x", esp)
        self.assertIn("Compile and upload", esp)
        self.assertIn("apt install bluez", pi)
        self.assertIn("planechat_pi_relay.py", pi)
        one = {f"ESP32-{RELAY_GUIDE_STAGES['ESP32'][0][1][0]}"}
        self.assertEqual(relay_guide_progress("ESP32", one)[0], 1)
        self.assertEqual(
            relay_guide_progress("Raspberry Pi", one)[0], 0)


@unittest.skipUnless(os.environ.get("DISPLAY"), "needs DISPLAY/xvfb")
class GuiTests(unittest.TestCase):
    def test_main_window_and_onboarding_build(self):
        import tkinter as tk
        from planechat_linux.app import PlaneChatApp
        with tempfile.TemporaryDirectory() as tmp:
            store = EncryptedStore(Path(tmp) / "d", Path(tmp) / "c")
            root = tk.Tk()
            root.withdraw()
            try:
                app = PlaneChatApp(root, store=store)
                root.update_idletasks()
                self.assertEqual(root.title(), "PlaneChat")
                app.show_onboarding()
                root.update_idletasks()
                app.show_settings()
                root.update_idletasks()
                guide = app.show_relay_guide()
                root.update_idletasks()
                self.assertEqual(guide.title(), "Relay setup")
                guide.destroy()  # skip/close: no warning, no state
                app.show_nearby()
                root.update_idletasks()
            finally:
                root.destroy()


if __name__ == "__main__":
    unittest.main()


class MotionTests(unittest.TestCase):
    def test_ease_out_cubic_endpoints_and_monotonic(self):
        self.assertEqual(ease_out_cubic(0), 0)
        self.assertEqual(ease_out_cubic(1), 1)
        self.assertEqual(ease_out_cubic(-1), 0)   # clamped
        self.assertEqual(ease_out_cubic(2), 1)    # clamped
        vals = [ease_out_cubic(i / 10) for i in range(11)]
        self.assertEqual(vals, sorted(vals))
        self.assertGreater(ease_out_cubic(0.5), 0.5)  # fast start
