#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
if command -v xcodegen >/dev/null && command -v xcodebuild >/dev/null; then
  xcodegen generate
  xcodebuild -project PlaneChat.xcodeproj -scheme PlaneChat \
    -destination 'platform=iOS Simulator,name=iPhone 15' test
else
  swift test
fi
