"""Locate shared/protocol.py (repo checkout or bundled zipapp)."""
from __future__ import annotations

import os
import sys


def _load():
    try:
        import protocol as bundled  # zipapp build copies it top-level
        if hasattr(bundled, "RelayCore"):
            return bundled
    except ImportError:
        pass
    here = os.path.dirname(os.path.abspath(__file__))
    candidates = (
        os.environ.get("PLANECHAT_SHARED"),
        os.path.join(here, "..", "..", "..", "shared"),
        os.path.join(here, "..", "shared"),
        here,
    )
    for cand in candidates:
        if cand and os.path.isfile(os.path.join(cand, "protocol.py")):
            sys.path.insert(0, os.path.abspath(cand))
            import protocol
            return protocol
    raise ImportError(
        "shared/protocol.py not found; run from the PlaneChat repo "
        "or set PLANECHAT_SHARED to the shared/ folder")


P = _load()
