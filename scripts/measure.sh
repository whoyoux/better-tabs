#!/bin/zsh
# Measures what the release build costs while it runs, and compares it with the budgets in AGENTS.md.
# Run ./build.sh first. Takes about 40 seconds. Exits with an error when a budget is exceeded.
#
# Usage: scripts/measure.sh [--cpu <percent>] [--memory <MB>] [--seconds <n>]
#
# Measures the app with the switcher closed. scripts/test-switching.sh prints how long opening and switching take.
# The app follows the windows of all other apps, so opening and closing many of them meanwhile costs more.
#
# CPU is the average share of one core. Memory is the physical footprint, the figure Activity Monitor shows.
set -euo pipefail
cd "${0:A:h}/.."

CPU_BUDGET=0.1 MEMORY_BUDGET=25 SECONDS_MEASURED=30 SETTLE=6
while (( $# )); do
    case "$1" in
        --cpu) CPU_BUDGET=$2; shift 2 ;;
        --memory) MEMORY_BUDGET=$2; shift 2 ;;
        --seconds) SECONDS_MEASURED=$2; shift 2 ;;
        *) echo "error: unknown option $1" >&2; exit 2 ;;
    esac
done

[[ -d "build/Better Tabs.app" ]] || { echo "error: run ./build.sh first" >&2; exit 2; }

# Started like a user would, because the permission belongs to the app and not to this shell.
pkill -x BetterTabs && sleep 0.5 || true
# With the default settings, whatever the user has chosen.
DEFAULTS=(-shortcut command -tileSize medium -showsThumbnails NO -showsMinimized YES -showsOtherSpaces YES -showsHiddenApps YES)
open -g "build/Better Tabs.app" --args $DEFAULTS
# Afterwards the user gets their own copy and settings back.
restore() { pkill -x BetterTabs && sleep 0.5; open -g "/Applications/Better Tabs.app" 2>/dev/null || open -g "build/Better Tabs.app" }
trap restore EXIT
sleep 1
PID=$(pgrep -x BetterTabs) || { echo "error: the app did not start" >&2; exit 2; }

# CPU time used so far, in seconds. ps prints it as minutes:seconds.
cpu_seconds() { ps -o time= -p $PID | awk -F: '{ total = 0; for (i = 1; i <= NF; i++) total = total * 60 + $i; print total }' }

sleep $SETTLE
BEFORE=$(cpu_seconds)
sleep $SECONDS_MEASURED
AFTER=$(cpu_seconds)
MEMORY=$(footprint -f bytes -p $PID | sed -n 's/.*Footprint: \([0-9]*\) B.*/\1/p' | head -1)
[[ -n "$BEFORE" && -n "$AFTER" && -n "$MEMORY" ]] || { echo "error: could not read the app's usage" >&2; exit 2; }

awk -v before=$BEFORE -v after=$AFTER -v seconds=$SECONDS_MEASURED -v bytes=$MEMORY \
    -v cpuBudget=$CPU_BUDGET -v memoryBudget=$MEMORY_BUDGET '
    function verdict(ok) { return ok ? "ok" : "OVER BUDGET" }
    BEGIN {
        cpu = 100 * (after - before) / seconds
        memory = bytes / 1048576
        printf "CPU     %5.2f %%   budget %s %%   %s\n", cpu, cpuBudget, verdict(cpu <= cpuBudget)
        printf "Memory  %5.1f MB  budget %s MB  %s\n", memory, memoryBudget, verdict(memory <= memoryBudget)
        exit !(cpu <= cpuBudget && memory <= memoryBudget)
    }'
