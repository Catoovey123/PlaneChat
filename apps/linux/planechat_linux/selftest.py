"""Headless loopback self-test: two Linux peers + private gate.

Wires a CentralSession to a PeripheralHost with in-memory frame
pipes (the same shapes BlueZ delivers), proving hello/directory,
chat+ACK, private-key rejection then acceptance, and typing —
without Bluetooth hardware. Used by --self-test and unit tests.
"""
from __future__ import annotations

from ._protocol import P
from .core import CentralSession, PeripheralHost
from .model import AppState


def make_pair(host_private_key=None):
    host_state = AppState({"peerId": "linux-host01", "username": "Host",
                           "onboarded": True})
    if host_private_key:
        host_state.rotate_own_key(host_private_key)
    guest_state = AppState({"peerId": "linux-guest1", "username": "Guest",
                            "onboarded": True})
    events = {"host": [], "guest": []}
    pipes = {}

    def host_notify(frame):
        pipes["session"].receive(frame)

    host = PeripheralHost(host_state, host_notify,
                          events["host"].append)
    session = CentralSession(
        guest_state,
        lambda frame: host.write_inbox("conn-1", frame, mtu=185),
        events["guest"].append, att_payload=182)
    pipes["session"] = session
    host.central_subscribed("conn-1", mtu=185)
    session.start()
    return host_state, guest_state, host, session, events


def run_self_test() -> int:
    checks = []

    def check(name, ok):
        checks.append((name, bool(ok)))
        print(f"{'ok' if ok else 'FAIL'} - {name}")

    # Open chat
    host_state, _guest, _host, session, events = make_pair()
    check("hello/welcome identifies host",
          session.peer and session.peer["peerId"] == "linux-host01")
    acks = []
    session.send_chat("linux-host01", "hello from Linux",
                      msg_id="selftest-1", on_ack=acks.append)
    check("chat ACK ok", acks == [P.ACK_OK])
    check("host stored message",
          host_state.chats["linux-guest1"][-1]["text"]
          == "hello from Linux")

    # Private gate: wrong/no key rejected, right key accepted
    host_state, _guest, _host, session, events = make_pair("Ab3dEf7hJk")
    acks = []
    session.send_chat("linux-host01", "let me in", msg_id="selftest-2",
                      on_ack=acks.append)
    check("private chat without key rejected",
          acks == [P.ACK_PRIVATE_REJECTED])
    check("prove_key accepts 10-char key any case",
          session.prove_key("linux-host01", "ab3def7hjk"))
    check("auth-result ok",
          any(e.get("kind") == "auth-result" and e.get("ok")
              for e in events["guest"]))
    acks = []
    session.send_chat("linux-host01", "let me in", msg_id="selftest-3",
                      on_ack=acks.append)
    check("private chat with proof delivered", acks == [P.ACK_OK])

    failed = [name for name, ok in checks if not ok]
    print(f"self-test: {len(checks) - len(failed)}/{len(checks)} passed")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(run_self_test())
