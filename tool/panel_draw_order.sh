#!/bin/sh
# Prints the order the XR compositor draws an app's panels in, read from
# the system UI scene graph (globalRenderOrder): first listed is drawn
# first, so a later panel paints over an earlier one where they overlap.
# Each line also shows the head (camera) position, to see the order change
# as you move, and the app's panel depth testing (depth=true/false, from
# its activity config). The glasses must be worn. Repeats every second until Ctrl-C.
#
#   tool/panel_draw_order.sh [package] [adb-serial]
#
# package defaults to the example app. MAIN is the app's main panel, other
# names are xr_kit panel ids.
PKG="${1:-com.mastertechsoftware.xr_kit_example}"
DEVICE="${2:-$(adb devices -l | awk '/ device / && / usb:/ { print $1; exit }')}"
[ -n "$DEVICE" ] || { echo "No device; pass an adb serial." >&2; exit 1; }
TASK=$(adb -s "$DEVICE" shell dumpsys activity activities |
  awk -v pkg="$PKG" '/\* Task\{/ && index($0, "=" pkg "/") { sub(/.*#/, ""); print $1; exit }')
[ -n "$TASK" ] || { echo "$PKG is not running." >&2; exit 1; }
while :; do
  timeout 30 adb -s "$DEVICE" shell dumpsys activity service com.android.systemui |
    awk -v pkg="$PKG" -v task="Task $TASK" -v now="$(date +%T)" '
      $0 ~ "^ *" task "$" { intask = 1 }
      intask && /isDepthTestEnabled=/ {
        match($0, /isDepthTestEnabled=[a-z]+/); depth = substr($0, RSTART + 19, RLENGTH - 19); intask = 0
      }
      /Node<camera>#3 / { incam = 1; next }
      incam && /world_position/ {
        match($0, /world_position=<[^>]*>/)
        cam = substr($0, RSTART + 16, RLENGTH - 17); gsub(/ /, "", cam); incam = 0
      }
      /Node</ {
        name = $0; sub(/^ */, "", name); sub(/ enabled.*/, "", name)
        live = ($0 ~ /active=1/); next
      }
      # A panel'"'"'s content is its first surface (order=2; main panel: order=1).
      live && /globalRenderOrder=[1-9]/ && /order=[12]>>/ {
        n = ""
        if (index(name, pkg "/") > 0) { if ($0 ~ /order=1>>/) n = "MAIN" }
        else if (name ~ /^Node<xr_kit_secondary_/) {
          n = name; sub(/^Node<xr_kit_secondary_/, "", n); sub(/>#.*/, "", n)
        }
        if (n != "") {
          match($0, /globalRenderOrder=[0-9]+/)
          ro = substr($0, RSTART + 18, RLENGTH - 18) + 0
          seq[ro] = seq[ro] n "(" ro ") "
        }
      }
      END {
        s = ""; for (i = 0; i < 100; i++) if (i in seq) s = s seq[i]
        printf "%s depth=%s head=%s  drawn first to last: %s\n", now, depth, cam, s
      }'
  sleep 1
done
