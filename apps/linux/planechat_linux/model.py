"""PlaneChat Linux state model: profile, peers, chats, outbox.

Pure data + rules, no GUI/BLE imports, so it is unit-testable
headless. Private mode follows docs/PROTOCOL.md: new keys are
exactly 10 letters/numbers (A-Za-z0-9, case-insensitive, normalised
to uppercase); a peer's legacy 5-digit key is still accepted when
entering it, but never as a newly set own key.
"""
from __future__ import annotations

import hashlib
import secrets
import time

from ._protocol import P

APP_ID = "planechat-linux"
# Apple system colours, same palette as the other apps.
AVATAR_COLOURS = ("#007AFF", "#34C759", "#FF9500", "#FF2D55",
                  "#AF52DE", "#5AC8FA", "#FFCC00", "#8E8E93")
MAX_MESSAGES_PER_CHAT = 500
MAX_OUTBOX = 200


def colour_for(peer_id: str) -> str:
    digest = hashlib.sha256(str(peer_id).encode()).digest()
    return AVATAR_COLOURS[digest[0] % len(AVATAR_COLOURS)]


def initials(name: str) -> str:
    parts = [p for p in str(name or "?").replace("-", " ").split() if p]
    if not parts:
        return "?"
    if len(parts) == 1:
        return parts[0][:2].upper()
    return (parts[0][0] + parts[-1][0]).upper()


def new_peer_id() -> str:
    return "linux-" + secrets.token_hex(4)


def unread_badge_label(count: int) -> str:
    """Badge text for N unread conversations: '' / '3' / '99+'."""
    if count <= 0:
        return ""
    return "99+" if count > 99 else str(count)


def last_seen_label(last_seen_ms, now_ms=None) -> str:
    """'Last seen just now / 5m ago / 2h ago / 3d ago', or ''."""
    try:
        seen = int(last_seen_ms or 0)
    except (TypeError, ValueError):
        return ""
    if seen <= 0:
        return ""
    now = int(now_ms if now_ms is not None else time.time() * 1000)
    delta_s = max(0, (now - seen) // 1000)
    if delta_s < 60:
        return "Last seen just now"
    if delta_s < 3600:
        return f"Last seen {delta_s // 60}m ago"
    if delta_s < 86400:
        return f"Last seen {delta_s // 3600}h ago"
    return f"Last seen {delta_s // 86400}d ago"


class ProfileError(ValueError):
    pass


def validate_username(name) -> str:
    clean = " ".join(str(name or "").split())[:64]
    if not clean:
        raise ProfileError("Pick a username first.")
    return clean


def validate_new_key(key) -> str:
    """Canonical form of a newly set own key, or raise."""
    if not P.is_valid_private_key(key or ""):
        raise ProfileError(
            "Private key must be exactly 10 letters/numbers "
            "(A-Z, 0-9 — no symbols or spaces).")
    return P.normalize_private_key(key)


class AppState:
    """Serialisable state; `to_dict` is what EncryptedStore saves."""

    def __init__(self, data: dict | None = None):
        data = data or {}
        self.peer_id = P.sanitize_peer_id(data.get("peerId")) or new_peer_id()
        self.username = str(data.get("username") or "")[:64]
        colour = data.get("colour")
        self.colour = colour if colour in AVATAR_COLOURS else AVATAR_COLOURS[0]
        self.onboarded = bool(data.get("onboarded"))
        self.onboarding_step = 2 if data.get("onboardingStep") == 2 else 1
        # Own private gate: verifier + salt only, never the key itself
        # after onboarding. `own_key_once` is memory-only (share code
        # shown once), never serialised.
        self.private_required = bool(data.get("privateRequired"))
        self.private_salt = data.get("privateSalt") or None
        self.private_verifier = data.get("privateVerifier") or None
        self.own_key_once: str | None = None
        # peerId -> {name, private:{salt,challenge}|None, lastSeen}
        self.peers: dict = data.get("peers") or {}
        # peerId -> [{id, text, ts, mine, status}]
        self.chats: dict = data.get("chats") or {}
        # [{id, to, text, ts}] waiting for a route
        self.outbox: list = data.get("outbox") or []
        # peerId -> verifier hex for peers whose key we entered
        self.peer_verifiers: dict = data.get("peerVerifiers") or {}
        self.relay_peer_id = data.get("relayPeerId") or None
        self.relay_name = data.get("relayName") or None
        # Conversations with unread incoming messages (badge + ●).
        # Absent in older stores -> nobody unread.
        self.unread_ids: set = {str(x) for x in
                                (data.get("unreadIds") or [])}

    def to_dict(self) -> dict:
        return {
            "peerId": self.peer_id, "username": self.username,
            "colour": self.colour, "onboarded": self.onboarded,
            "onboardingStep": self.onboarding_step,
            "privateRequired": self.private_required,
            "privateSalt": self.private_salt,
            "privateVerifier": self.private_verifier,
            "peers": self.peers, "chats": self.chats,
            "outbox": self.outbox,
            "peerVerifiers": self.peer_verifiers,
            "relayPeerId": self.relay_peer_id,
            "relayName": self.relay_name,
            "unreadIds": sorted(self.unread_ids),
        }

    # -- onboarding / profile --------------------------------------
    def complete_onboarding_step1(self, username, colour=None,
                                  private=False, key="") -> str | None:
        """Returns the generated/entered key to show once, or None."""
        self.username = validate_username(username)
        if colour in AVATAR_COLOURS:
            self.colour = colour
        shown = None
        if private:
            canonical = (validate_new_key(key) if key
                         else P.generate_private_key())
            self._set_own_key(canonical)
            shown = canonical
            self.own_key_once = canonical
        else:
            self.private_required = False
            self.private_salt = self.private_verifier = None
        self.onboarding_step = 2
        return shown

    def finish_onboarding(self):
        self.onboarded = True
        self.onboarding_step = 1
        self.own_key_once = None

    def _set_own_key(self, canonical_key: str):
        self.private_salt = secrets.token_hex(16)
        self.private_verifier = P.derive_private_verifier(
            canonical_key, self.private_salt)
        self.private_required = True

    def rotate_own_key(self, key="") -> str:
        canonical = validate_new_key(key) if key else P.generate_private_key()
        self._set_own_key(canonical)
        return canonical

    def disable_private(self):
        self.private_required = False
        self.private_salt = self.private_verifier = None

    def share_code(self, key: str) -> str | None:
        return P.format_share_code(self.peer_id, key)

    # -- peers / chats ---------------------------------------------
    def note_peer(self, peer_id, name, private=None, now=None):
        if not peer_id or peer_id == self.peer_id:
            return
        if P.is_hardware_relay_peer({"peerId": peer_id, "name": name}):
            self.relay_peer_id, self.relay_name = peer_id, name
            return
        entry = self.peers.get(peer_id) or {}
        entry["name"] = str(name or entry.get("name") or "PlaneChat peer")[:64]
        if private is not None:
            entry["private"] = private
        entry["lastSeen"] = int((now or time.time()) * 1000)
        self.peers[peer_id] = entry

    def peer_name(self, peer_id) -> str:
        return (self.peers.get(peer_id) or {}).get("name") or "PlaneChat peer"

    def peer_is_private(self, peer_id) -> bool:
        return bool((self.peers.get(peer_id) or {}).get("private"))

    def add_message(self, peer_id, text, mine, status="",
                    msg_id=None, ts=None) -> dict:
        msg = {"id": msg_id or secrets.token_hex(8),
               "text": str(text)[:P.MAX_TEXT_CHARS],
               "ts": int(ts if ts is not None else time.time() * 1000),
               "mine": bool(mine), "status": status}
        chat = self.chats.setdefault(peer_id, [])
        if any(m.get("id") == msg["id"] for m in chat):
            return msg
        chat.append(msg)
        del chat[:-MAX_MESSAGES_PER_CHAT]
        return msg

    def set_message_status(self, peer_id, msg_id, status):
        for msg in self.chats.get(peer_id, []):
            if msg.get("id") == msg_id:
                msg["status"] = status

    def queue_outbox(self, to, text, msg_id=None, ts=None) -> dict:
        # Deduped by message id so manual retry can never queue the
        # same message twice.
        if msg_id:
            for item in self.outbox:
                if item.get("id") == msg_id:
                    return item
        item = {"id": msg_id or secrets.token_hex(8), "to": to,
                "text": str(text)[:P.MAX_TEXT_CHARS],
                "ts": int(ts if ts is not None else time.time() * 1000)}
        self.outbox.append(item)
        del self.outbox[:-MAX_OUTBOX]
        return item

    def queued_for(self, peer_id) -> list[dict]:
        """Outbox items waiting for one peer (the retryable set)."""
        return [i for i in self.outbox if i.get("to") == peer_id]

    # -- unread ------------------------------------------------------
    def mark_unread(self, peer_id):
        if peer_id:
            self.unread_ids.add(peer_id)

    def mark_read(self, peer_id) -> bool:
        if peer_id in self.unread_ids:
            self.unread_ids.discard(peer_id)
            return True
        return False

    @property
    def unread_count(self) -> int:
        return len(self.unread_ids)

    def chat_list(self, query: str = "") -> list[dict]:
        """Conversations, newest first; `query` filters by peer name
        or last-message preview, case-insensitively."""
        needle = (query or "").strip().lower()
        rows = []
        for peer_id, msgs in self.chats.items():
            if not msgs:
                continue
            last = msgs[-1]
            row = {"peerId": peer_id, "name": self.peer_name(peer_id),
                   "preview": last.get("text", ""),
                   "ts": last.get("ts", 0),
                   "private": self.peer_is_private(peer_id),
                   "unread": peer_id in self.unread_ids,
                   "lastSeen": (self.peers.get(peer_id) or {})
                   .get("lastSeen", 0)}
            if needle and needle not in row["name"].lower() \
                    and needle not in row["preview"].lower():
                continue
            rows.append(row)
        return sorted(rows, key=lambda r: -r["ts"])

    def recent_peers(self) -> list[dict]:
        """Known peers, most recently seen first (Nearby 'Recent')."""
        rows = [{"peerId": pid, "name": info.get("name") or pid,
                 "private": bool(info.get("private")),
                 "lastSeen": info.get("lastSeen", 0)}
                for pid, info in self.peers.items()]
        return sorted(rows, key=lambda r: -(r["lastSeen"] or 0))
