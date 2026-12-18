#!/usr/bin/env bash
# Lifecycle check for backlog row 04 on an XR device.
#
# Installs the example app, then runs suspend/resume cycles (Home key, then
# relaunch) and cold starts (force-stop, then launch). Prints the XrKit log
# lines and a summary so stale listeners or duplicate panel controls show up.
#
# Usage: tool/aura_lifecycle.sh <adb-serial> [cycles]
# Build first: (cd example && flutter build apk --debug --target-platform android-arm64)
# Rebuild after any `flutter test integration_test` run: it overwrites
# app-debug.apk with a test build that shows only the launch screen.
set -euo pipefail

serial="${1:?usage: tool/aura_lifecycle.sh <adb-serial> [cycles]}"
cycles="${2:-5}"
pkg=com.mastertechsoftware.xr_kit_example
apk="$(dirname "$0")/../example/build/app/outputs/flutter-apk/app-debug.apk"
export ANDROID_SERIAL="$serial"

launch() { adb shell monkey -p "$pkg" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; }

adb install -r "$apk" | tail -1
adb logcat -c
launch; sleep 5

for i in $(seq 1 "$cycles"); do
  echo "suspend/resume $i"
  adb shell input keyevent KEYCODE_HOME; sleep 3
  launch; sleep 4
done

for i in 1 2; do
  echo "cold start $i"
  adb shell am force-stop "$pkg"; sleep 2
  launch; sleep 6
done

echo "--- XrKit log"
adb logcat -d -s XrKit:V | grep -v "^---------"
echo "--- summary"
log="$(adb logcat -d -s XrKit:V)"
echo "attaches:        $(grep -c 'Attached to' <<<"$log" || true)"
echo "detaches:        $(grep -c 'Detached' <<<"$log" || true)"
echo "controls added:  $(grep -c 'Panel controls added' <<<"$log" || true)"
echo "panel totals:    $(grep -o 'total on panel: [0-9]*' <<<"$log" | sort | uniq -c | tr '\n' ';')"
echo "warnings:        $(grep -cE ' W XrKit| E XrKit' <<<"$log" || true)"
echo "crashes:         $(adb logcat -d -b crash | grep -c FATAL || true)"
