#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v gamescope >/dev/null || { echo "Install gamescope for headless playtests."; exit 1; }
mkdir -p playtests
run=$(mktemp -d "$PWD/playtests/match.XXXXXXXX")
echo "Match logs, screenshots and isolated save folder in $run"
export ATELIER_DATA="$run/data" XDG_DATA_HOME="$run/xdg" VC_SHOTS="$run,30,60,120"
export ATELIER_MATCH=1 VC_TEST=1100,610 VC_PACE="${VC_PACE:-65}" VC_DECK="${1:-random}"
timeout 1250 gamescope --backend headless -W 1600 -H 900 -- ./Play.sh --audio-driver Dummy --resolution 1600x900 --max-fps 60 >"$run/log" 2>&1 || { tail -25 "$run/log"; exit 1; }
grep '^turn .*over true' "$run/log"
if grep -E 'PROBLEM|SCRIPT ERROR|^ERROR:' "$run/log"; then exit 1; fi
