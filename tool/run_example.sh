#!/bin/sh
# Runs the example app on the XREAL Aura from any working directory.
#
#   tool/run_example.sh              # default Aura address
#   tool/run_example.sh 10.0.0.42:5555
#
# The glasses must be worn, or the device won't connect.
set -e
DEVICE="${1:-10.0.0.188:5555}"
cd "$(dirname "$0")/../example"
adb connect "$DEVICE"
if ! adb -s "$DEVICE" get-state >/dev/null 2>&1; then
  echo "Can't reach $DEVICE. Are the glasses on and on the same Wi-Fi?" >&2
  exit 1
fi
exec flutter run -d "$DEVICE"
