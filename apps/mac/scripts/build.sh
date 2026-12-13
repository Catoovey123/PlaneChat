#!/bin/sh
# Build PlaneChat for macOS and assemble a .app bundle. Run on a Mac.
set -eu
cd "$(dirname "$0")/.."
swift build -c release
APP="build/PlaneChat.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/PlaneChat" "$APP/Contents/MacOS/PlaneChat"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - --entitlements Resources/PlaneChat.entitlements "$APP"
echo "Built $APP (ad-hoc signed; bundle id com.caspar.planechat.mac)"
