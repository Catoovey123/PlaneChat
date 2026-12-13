#!/bin/sh
# Build PlaneChat Linux: a single-file zipapp (.pyz) + source tarball.
# No pip dependencies; needs Python 3.10+ (python3-tk for the GUI,
# python3-dbus + python3-gi + bluez for Bluetooth).
set -eu
cd "$(dirname "$0")"
ROOT="../.."
DIST="dist"
VERSION=$(python3 -c "import planechat_linux; print(planechat_linux.__version__)")
rm -rf "$DIST/build"
mkdir -p "$DIST/build"
cp -r planechat_linux "$DIST/build/"
cp "$ROOT/shared/protocol.py" "$DIST/build/protocol.py"
find "$DIST/build" -name __pycache__ -type d -exec rm -rf {} + 2>/dev/null || true
cat > "$DIST/build/__main__.py" <<'EOF'
import sys
from planechat_linux.__main__ import main
sys.exit(main())
EOF
python3 -m zipapp "$DIST/build" -p "/usr/bin/env python3" \
    -o "$DIST/planechat-linux-$VERSION.pyz"
chmod +x "$DIST/planechat-linux-$VERSION.pyz"
tar -czf "$DIST/planechat-linux-$VERSION.tar.gz" \
    --exclude=dist --exclude=__pycache__ \
    planechat_linux tests packaging build.sh install.sh README.md \
    Makefile
(cd "$DIST" && sha256sum "planechat-linux-$VERSION.pyz" \
    "planechat-linux-$VERSION.tar.gz" > SHA256SUMS)
echo "built:"
ls -lh "$DIST"
"$DIST/planechat-linux-$VERSION.pyz" --version
"$DIST/planechat-linux-$VERSION.pyz" --self-test
