#!/bin/zsh
# Makes the pictures for README.md: the real panel with made-up windows, over a picture of its own. Takes about
# 5 seconds on the screen. The app that runs this needs the Screen Recording permission.
#
#   scripts/make-screenshots.sh
set -euo pipefail
cd "${0:A:h}/.."
swift build
for appearance in light dark; do
    coproc .build/debug/BetterTabs -screenshot "$appearance"
    read -r -p area
    screencapture -x -R "$area" "assets/screenshot-$appearance.png"
    wait
done
ls -l assets/screenshot-*.png
