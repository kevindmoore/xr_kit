#!/bin/sh
# Checks that a persisted anchor survives an app restart on the glasses.
# Installs a probe build of the example app (lib/anchor_probe.dart), which
# saves an anchor 1 m ahead on its first launch; force-stops it; relaunches
# it, which restores the anchor and deletes it. Finally reinstalls the
# normal example app. Look at the same spot throughout; wear the glasses.
#
# Not `flutter test`: it uninstalls the app after each run, and Android XR
# deletes an app's saved anchors when the app is uninstalled.
#
#   tool/aura_anchor_persistence.sh [adb-serial]
set -e
cd "$(dirname "$0")/../example"
DEVICE="${1:-$(adb devices -l | awk '/ device / && / usb:/ { print $1; exit }')}"
[ -n "$DEVICE" ] || { echo "No device; pass an adb serial." >&2; exit 1; }
PKG=com.mastertechsoftware.xr_kit_example
APK=build/app/outputs/flutter-apk/app-debug.apk
export ANDROID_SERIAL="$DEVICE"

launch() { adb shell monkey -p "$PKG" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; }
report() { adb logcat -d -s flutter:I | grep "XRKIT persist" | sed 's/.*XRKIT persist/  /'; }

flutter build apk --debug -t lib/anchor_probe.dart >/dev/null
adb install -r "$APK" | tail -1
adb shell pm grant "$PKG" android.permission.SCENE_UNDERSTANDING_COARSE
adb shell pm grant "$PKG" android.permission.HEAD_TRACKING

echo "== first launch (save)"
adb shell am force-stop "$PKG"
adb logcat -c
launch; sleep 12
report
echo "== kill"
adb shell am force-stop "$PKG"; sleep 3
echo "== second launch (restore)"
adb logcat -c
launch; sleep 25
report
adb logcat -d -s XrKit:V | grep -iE "anchor|persist" | sed 's/^/  log: /'
adb shell am force-stop "$PKG"

echo "== reinstalling the normal example app"
flutter build apk --debug >/dev/null
adb install -r "$APK" | tail -1
