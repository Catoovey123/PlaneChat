#!/bin/sh
# Build PlaneChat debug APK. Needs JDK 17 + Android SDK (ANDROID_HOME).
# Uses ./gradlew if the wrapper jar is present, else system gradle.
set -e
cd "$(dirname "$0")"
if [ -x ./gradlew ] && [ -f gradle/wrapper/gradle-wrapper.jar ]; then
  ./gradlew :app:assembleDebug :app:testDebugUnitTest
else
  echo "No gradle wrapper jar (not vendored); using system gradle." >&2
  gradle :app:assembleDebug :app:testDebugUnitTest
fi
echo "APK: app/build/outputs/apk/debug/app-debug.apk"
