"""Entry point: GUI by default; --self-test / --status headless."""
from __future__ import annotations

import argparse
import sys


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(prog="planechat",
                                     description="PlaneChat for Linux")
    parser.add_argument("--version", action="store_true")
    parser.add_argument("--status", action="store_true",
                        help="print Bluetooth/storage status and exit")
    parser.add_argument("--self-test", action="store_true",
                        help="run loopback protocol checks and exit")
    args = parser.parse_args(argv)
    from . import __version__
    if args.version:
        print(f"PlaneChat Linux {__version__}")
        return 0
    if args.status:
        from .ble_bluez import bluez_status
        from .store import EncryptedStore
        store = EncryptedStore()
        print("Bluetooth:", bluez_status()["detail"])
        print("State:", store.data_path,
              "(exists)" if store.data_path.exists() else "(new)")
        return 0
    if args.self_test:
        from .selftest import run_self_test
        return run_self_test()
    from .app import main as gui_main
    gui_main()
    return 0


if __name__ == "__main__":
    sys.exit(main())
