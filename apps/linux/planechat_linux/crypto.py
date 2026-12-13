"""ChaCha20-Poly1305 AEAD (RFC 8439), pure Python, stdlib only.

Linux has no DPAPI/Keychain equivalent guaranteed on every distro and
this app ships with zero pip dependencies, so at-rest encryption uses
the same construction family as the other apps' AES-256-GCM: a random
256-bit data key, a fresh 96-bit nonce per save, and a 128-bit
authentication tag. Pinned to the RFC 8439 test vector in tests.
This is for encrypting a small JSON state file, not bulk data.
"""
from __future__ import annotations

import hmac
import struct

_MASK = 0xFFFFFFFF
_CONSTANTS = b"expand 32-byte k"


def _rotl(v: int, n: int) -> int:
    return ((v << n) | (v >> (32 - n))) & _MASK


def _quarter(x, a, b, c, d):
    x[a] = (x[a] + x[b]) & _MASK; x[d] = _rotl(x[d] ^ x[a], 16)
    x[c] = (x[c] + x[d]) & _MASK; x[b] = _rotl(x[b] ^ x[c], 12)
    x[a] = (x[a] + x[b]) & _MASK; x[d] = _rotl(x[d] ^ x[a], 8)
    x[c] = (x[c] + x[d]) & _MASK; x[b] = _rotl(x[b] ^ x[c], 7)


def _chacha20_block(key: bytes, counter: int, nonce: bytes) -> bytes:
    state = list(struct.unpack("<4I", _CONSTANTS)
                 + struct.unpack("<8I", key)
                 + (counter,) + struct.unpack("<3I", nonce))
    work = state[:]
    for _ in range(10):
        _quarter(work, 0, 4, 8, 12); _quarter(work, 1, 5, 9, 13)
        _quarter(work, 2, 6, 10, 14); _quarter(work, 3, 7, 11, 15)
        _quarter(work, 0, 5, 10, 15); _quarter(work, 1, 6, 11, 12)
        _quarter(work, 2, 7, 8, 13); _quarter(work, 3, 4, 9, 14)
    return struct.pack("<16I", *[((a + b) & _MASK)
                                 for a, b in zip(work, state)])


def _chacha20_xor(key: bytes, nonce: bytes, data: bytes,
                  counter: int = 1) -> bytes:
    out = bytearray()
    for i in range(0, len(data), 64):
        stream = _chacha20_block(key, counter, nonce)
        counter += 1
        chunk = data[i:i + 64]
        out += bytes(a ^ b for a, b in zip(chunk, stream))
    return bytes(out)


def _clamp(r: int) -> int:
    return r & 0x0ffffffc0ffffffc0ffffffc0fffffff


def _poly1305_mac(msg: bytes, key: bytes) -> bytes:
    r = _clamp(int.from_bytes(key[:16], "little"))
    s = int.from_bytes(key[16:], "little")
    p = (1 << 130) - 5
    acc = 0
    for i in range(0, len(msg), 16):
        block = msg[i:i + 16]
        n = int.from_bytes(block, "little") + (1 << (8 * len(block)))
        acc = ((acc + n) * r) % p
    return ((acc + s) & ((1 << 128) - 1)).to_bytes(16, "little")


def _pad16(data: bytes) -> bytes:
    return b"" if len(data) % 16 == 0 else b"\x00" * (16 - len(data) % 16)


def _tag(key: bytes, nonce: bytes, ciphertext: bytes, aad: bytes) -> bytes:
    poly_key = _chacha20_block(key, 0, nonce)[:32]
    mac_data = (aad + _pad16(aad) + ciphertext + _pad16(ciphertext)
                + struct.pack("<QQ", len(aad), len(ciphertext)))
    return _poly1305_mac(mac_data, poly_key)


def encrypt(key: bytes, nonce: bytes, plaintext: bytes,
            aad: bytes = b"") -> tuple[bytes, bytes]:
    """Return (ciphertext, tag). Key 32 bytes, nonce 12 bytes."""
    if len(key) != 32 or len(nonce) != 12:
        raise ValueError("key must be 32 bytes, nonce 12 bytes")
    ciphertext = _chacha20_xor(key, nonce, plaintext)
    return ciphertext, _tag(key, nonce, ciphertext, aad)


def decrypt(key: bytes, nonce: bytes, ciphertext: bytes, tag: bytes,
            aad: bytes = b"") -> bytes:
    if len(key) != 32 or len(nonce) != 12 or len(tag) != 16:
        raise ValueError("key 32 bytes, nonce 12 bytes, tag 16 bytes")
    expected = _tag(key, nonce, ciphertext, aad)
    if not hmac.compare_digest(expected, tag):
        raise ValueError("authentication failed (wrong key or tampered data)")
    return _chacha20_xor(key, nonce, ciphertext)
