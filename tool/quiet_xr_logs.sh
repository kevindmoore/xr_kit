#!/bin/sh
# Hides the system XR library's debug logging (tag XrExtensions), which
# floods `flutter run` with "Running an external spatial callback" and
# "onSpatialStateAvailable" lines. It comes from Android XR inside the app
# process, not from xr_kit or the app, so it is turned down on the device:
# Debug lines with these tags are dropped, Info and above still show.
# Lasts until the puck restarts; tool/run_example.sh runs this each time.
#
#   tool/quiet_xr_logs.sh [adb-serial] [extra tags...]
#   tool/quiet_xr_logs.sh --undo [adb-serial]
UNDO=""
if [ "$1" = "--undo" ]; then UNDO=1; shift; fi
DEVICE="${1:-$(adb devices -l | awk '/ device / && / usb:/ { print $1; exit }')}"
[ -n "$1" ] && shift
[ -n "$DEVICE" ] || { echo "No device; pass an adb serial." >&2; exit 1; }
for tag in XrExtensions "$@"; do
  if [ -n "$UNDO" ]; then
    adb -s "$DEVICE" shell setprop "log.tag.$tag" "''" && echo "$tag: default level"
  else
    adb -s "$DEVICE" shell setprop "log.tag.$tag" I && echo "$tag: Info and above"
  fi
done
