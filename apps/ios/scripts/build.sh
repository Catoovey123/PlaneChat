#!/bin/sh
# Build PlaneChat for iOS. Run on a Mac with Xcode + XcodeGen installed.
set -eu
cd "$(dirname "$0")/.."
command -v xcodegen >/dev/null || { echo "Install XcodeGen: brew install xcodegen"; exit 1; }
xcodegen generate
xcodebuild -project PlaneChat.xcodeproj -scheme PlaneChat \
  -destination 'generic/platform=iOS' -configuration Debug \
  CODE_SIGNING_ALLOWED=NO build
echo "Built for iOS (unsigned; set your team in Xcode to run on a device)."
