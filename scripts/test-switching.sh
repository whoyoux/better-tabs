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
open -g "build/Better Tabs.app"
sleep 2
trap 'pkill -f "^$PWD/build/test-windows" || true' EXIT
"build/test-switching" "$PWD/build/test-windows" "$@"
