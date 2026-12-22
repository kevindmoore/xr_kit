#!/bin/sh
# Runs the example app on the XREAL Aura from any working directory.
#
#   tool/run_example.sh                   # USB if plugged in, else Wi-Fi (found by mDNS)
#   tool/run_example.sh 10.0.0.188:40857  # this Wi-Fi address and port
#   tool/run_example.sh V1L76BC1186252    # this USB serial
#
# Wireless debugging uses a new port each time it turns on, so the script
# looks it up instead of assuming 5555. The glasses must be worn, or the
# app won't start.
set -e
cd "$(dirname "$0")/../example"

ready() { [ "$(adb -s "$1" get-state 2>/dev/null)" = "device" ]; }

if [ -n "$1" ]; then
  DEVICE="$1"
  case "$DEVICE" in *:*) adb connect "$DEVICE" >/dev/null 2>&1 || true ;; esac
else
  # A USB device is the most reliable; take the first one adb lists.
  DEVICE="$(adb devices -l | awk '/ device / && / usb:/ { print $1; exit }')"
  if [ -z "$DEVICE" ]; then
    # Already connected over Wi-Fi?
    DEVICE="$(adb devices | awk '$2 == "device" && $1 ~ /:/ { print $1; exit }')"
  fi
  if [ -z "$DEVICE" ]; then
    # Advertised by wireless debugging; try each address until one connects.
    for addr in $(adb mdns services | awk '/_adb-tls-connect/ { print $NF }'); do
      if adb connect "$addr" 2>/dev/null | grep -q "connected to"; then
        DEVICE="$addr"
        break
      fi
    done
  fi
fi

if [ -z "$DEVICE" ] || ! ready "$DEVICE"; then
  echo "Can't find the glasses${DEVICE:+ at $DEVICE}." >&2
  echo "Plug the puck in by USB, or check Wireless debugging is on." >&2
  echo "If adb says 'No route to host' while ping works, restart adb from" >&2
  echo "your terminal (adb kill-server; adb start-server): macOS blocks" >&2
  echo "local network access for an adb server started without permission." >&2
  echo "Devices adb can see:" >&2
  adb devices -l >&2
  exit 1
fi
# The system XR library logs every spatial state change at Debug level.
"$(dirname "$0")/quiet_xr_logs.sh" "$DEVICE" >/dev/null 2>&1 || true
echo "Running on $DEVICE"
exec flutter run -d "$DEVICE"
