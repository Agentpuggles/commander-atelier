#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
export VC_START=/dev/null VC_DATA="$scratch/data" XDG_DATA_HOME="$scratch/xdg"
unset VC_TABLE VC_HANDS VC_PICS VC_TEST
mkdir -p "$VC_DATA"
godot --headless --path game --import >"$scratch/import.log" 2>&1 || { cat "$scratch/import.log"; exit 1; }
timeout 60 godot --headless --max-fps 120 --path game res://src/test_table.tscn 2>&1 | tee "$scratch/test.log"
grep -q 'TABLE TEST DONE, all good' "$scratch/test.log"
if grep -E 'SCRIPT ERROR|^ERROR:|PROBLEM' "$scratch/"*.log; then exit 1; fi
