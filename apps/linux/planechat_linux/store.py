"""Encrypted at-rest state for PlaneChat Linux.

Layout (XDG): data in $XDG_DATA_HOME/planechat/state.enc, the random
256-bit data key in $XDG_CONFIG_HOME/planechat/state.key. Both files
are 0600 and their directories 0700. Keeping the key in a different
XDG tree means copying the data folder alone (backup, sync, another
machine) does not decrypt it — but anyone who can read both files as
your user can, exactly like a browser profile. There is no universal
Linux equivalent of Windows DPAPI / macOS Keychain across distros;
Secret Service support can wrap this key later without changing the
state format. File = magic | nonce(12) | tag(16) | ciphertext,
ChaCha20-Poly1305 over UTF-8 JSON, AAD binds the format version.
"""
from __future__ import annotations

import json
import os
import secrets
from pathlib import Path

from . import crypto

MAGIC = b"PCL1"
AAD = b"planechat-linux-state-v1"


def _xdg(env: str, fallback: str) -> Path:
    raw = os.environ.get(env)
    return Path(raw) if raw else Path.home() / fallback


def default_data_dir() -> Path:
    return _xdg("XDG_DATA_HOME", ".local/share") / "planechat"


def default_config_dir() -> Path:
    return _xdg("XDG_CONFIG_HOME", ".config") / "planechat"


def _ensure_private_dir(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(path, 0o700)
    except OSError:
        pass


def _write_private(path: Path, data: bytes) -> None:
    tmp = path.with_suffix(path.suffix + ".tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    try:
        os.write(fd, data)
        os.fsync(fd)
    finally:
        os.close(fd)
    os.replace(tmp, path)
    try:
        os.chmod(path, 0o600)
    except OSError:
        pass


class EncryptedStore:
    def __init__(self, data_dir=None, config_dir=None):
        self.data_dir = Path(data_dir) if data_dir else default_data_dir()
        self.config_dir = (Path(config_dir) if config_dir
                           else default_config_dir())
        self.data_path = self.data_dir / "state.enc"
        self.key_path = self.config_dir / "state.key"

    def _key(self, create: bool) -> bytes | None:
        if self.key_path.exists():
            key = self.key_path.read_bytes()
            if len(key) != 32:
                raise ValueError(f"corrupt key file: {self.key_path}")
            return key
        if not create:
            return None
        _ensure_private_dir(self.config_dir)
        key = secrets.token_bytes(32)
        _write_private(self.key_path, key)
        return key

    def load(self) -> dict | None:
        if not self.data_path.exists():
            return None
        blob = self.data_path.read_bytes()
        head = len(MAGIC) + 12 + 16
        if len(blob) < head or not blob.startswith(MAGIC):
            raise ValueError(f"bad state file: {self.data_path}")
        key = self._key(create=False)
        if key is None:
            raise ValueError(
                f"state exists but key is missing ({self.key_path}); "
                "restore the key or delete the state to start fresh")
        nonce = blob[len(MAGIC):len(MAGIC) + 12]
        tag = blob[len(MAGIC) + 12:head]
        plain = crypto.decrypt(key, nonce, blob[head:], tag, AAD)
        state = json.loads(plain.decode("utf-8"))
        if not isinstance(state, dict):
            raise ValueError("state is not a JSON object")
        return state

    def save(self, state: dict) -> None:
        _ensure_private_dir(self.data_dir)
        key = self._key(create=True)
        nonce = secrets.token_bytes(12)
        plain = json.dumps(state, separators=(",", ":"),
                           ensure_ascii=False).encode("utf-8")
        ciphertext, tag = crypto.encrypt(key, nonce, plain, AAD)
        _write_private(self.data_path, MAGIC + nonce + tag + ciphertext)
