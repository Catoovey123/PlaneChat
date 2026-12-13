#!/bin/sh
# Install PlaneChat Linux for the current user (no root):
#   ~/.local/bin/planechat  +  ~/.local/share/applications/
set -eu
cd "$(dirname "$0")"
./build.sh
VERSION=$(python3 -c "import planechat_linux; print(planechat_linux.__version__)")
mkdir -p "$HOME/.local/bin" "$HOME/.local/share/applications"
cp "dist/planechat-linux-$VERSION.pyz" "$HOME/.local/bin/planechat"
chmod +x "$HOME/.local/bin/planechat"
cp packaging/planechat.desktop "$HOME/.local/share/applications/"
echo "Installed: ~/.local/bin/planechat"
echo "Bluetooth deps (Debian/Ubuntu): sudo apt install bluez python3-tk python3-dbus python3-gi"
