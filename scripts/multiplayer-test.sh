#!/usr/bin/env bash
# Use a public playit UDP address as the only argument, or omit it for loopback.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
mkdir -p playtests
run=$(mktemp -d "$PWD/playtests/network.XXXXXXXX")
echo "Private test directory $run"
export VC_ADDRESS="${1:-127.0.0.1:36803}" VC_WAY=internet VC_SEATS=human,ai,ai
export VC_LOCAL_PORT=36777 VC_INVITE="$run/invite" ATELIER_MATCH=1 ATELIER_REJOIN_TEST=1 VC_TEST=1200,82
if [[ $# == 0 ]]; then export VC_LOCAL_PORT=36803; fi
mkdir "$run/hostshots"
function run_client() {
    local role=$1 profile=$2
    export VC_LOBBY="$role" ATELIER_DATA="$run/$profile" XDG_DATA_HOME="$run/$profile"
    local options=(--headless)
    if [[ $role == host ]]; then
        export VC_SHOTS="$run/hostshots,3,10,25,50" ATELIER_REPORT_TEST=1
        options=(--windowed --resolution 1600x900)
    fi
    exec timeout 1320 ./Play.sh --audio-driver Dummy --max-fps 60 "${options[@]}"
}
function wait_for_log() {
    local role=$1 pattern=$2 limit=$3
    for ((n=0;n<limit;n++)); do
        if grep -q "$pattern" "$run/$role.log"; then return 0; fi
        if grep -qE 'PROBLEM|SCRIPT ERROR' "$run/$role.log"; then break; fi
        sleep 1
    done
    echo "Missing $pattern in $role.log" >&2
    return 1
}
run_client host host >"$run/host.log" 2>&1 &
host_pid=$!
trap 'kill "$host_pid" 2>/dev/null || true' EXIT
wait_for_log host "Opened local UDP port $VC_LOCAL_PORT$" 105
(run_client join guest) >"$run/join.log" 2>&1
grep 'TEST GUEST EXIT' "$run/join.log"
wait_for_log host 'GUEST_CONNECTED false' 40
sleep 7
(run_client recover guest) >"$run/recover.log" 2>&1
wait "$host_pid"
trap - EXIT
grep 'AUTO RETURN seat 1 ' "$run/recover.log"
grep 'GUEST_CONNECTED true' "$run/host.log"
for side in host recover; do
    grep '^turn .*over true' "$run/$side.log"
    grep -q 'TEST DONE' "$run/$side.log"
done
if grep -E 'PROBLEM|SCRIPT ERROR|^ERROR:' "$run/"*.log; then exit 1; fi
python3 - "$run" <<'PY'
import ast, pathlib, re, sys
run = pathlib.Path(sys.argv[1])
def result(side):
    log = (run / (side + ".log")).read_text()
    turn,life = re.search(r"^turn (\d+), over true, life (\[.*?\])",log,re.M).groups()
    totals=ast.literal_eval(life)
    if side == "recover": totals=totals[-1:]+totals[:-1]
    return turn,totals
if result("host") != result("recover"): sys.exit("Final life totals or turns disagree")
print("Host and rejoined guest agree",result("host"))
PY
