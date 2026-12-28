#!/bin/zsh
# Starts the app that ./build.sh made and tests it from the outside, with synthetic key presses and windows of its own.
#
# Usage: scripts/test-switching.sh              the shortcut and the order of windows, about 25 seconds
#        scripts/test-switching.sh --windows    tabs, palettes, a frozen app and full screen, about 25 seconds
#        scripts/test-switching.sh --panel      the panel: keys, mouse, closing and quitting, about 25 seconds
#
# The app that runs this needs the same permission as Better Tabs. Do not use the Mac meanwhile.
set -euo pipefail
cd "${0:A:h}/.."
[[ -d "build/Better Tabs.app" ]] || { echo "error: run ./build.sh first" >&2; exit 2 }
mkdir -p build
for name in test-windows test-switching; do
    [[ "build/$name" -nt "scripts/$name.swift" ]] || swiftc -O "scripts/$name.swift" -o "build/$name" &
done
wait
# A copy that is already running would stay, even if it is an older build.
pkill -x BetterTabs && sleep 0.5 || true
# With the default settings, whatever the user has chosen.
DEFAULTS=(-shortcut command -tileSize medium -showsThumbnails NO -showsMinimized YES -showsOtherSpaces YES -showsHiddenApps YES)
open -g "build/Better Tabs.app" --args $DEFAULTS
# Afterwards the user gets their own copy and settings back.
restore() { pkill -x BetterTabs && sleep 0.5; open -g "/Applications/Better Tabs.app" 2>/dev/null || open -g "build/Better Tabs.app" }
sleep 2
LOG=$(mktemp)
/usr/bin/log stream --level debug --predicate 'subsystem == "dev.whxx.bettertabs" AND eventMessage BEGINSWITH "panel with"' > "$LOG" &
trap 'kill %?log 2>/dev/null; rm -f "$LOG"; pkill -f "^$PWD/build/test-windows" || true; restore' EXIT
STATUS=0
"build/test-switching" "$PWD/build/test-windows" "$@" || STATUS=$?
sleep 0.5
awk '/ms$/ && /panel with/ { n++; time = $(NF - 1); if (time > slowest) slowest = time }
    END { if (n) printf "  drawing the panel: slowest of %d took %.0f ms\n", n, slowest }' "$LOG"
exit $STATUS
