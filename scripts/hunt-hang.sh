#!/usr/bin/env bash
# Boot the game again and again under CPU load until it stalls or reads a bad address.
#
# The races this finds (a scheduler lock taken twice from an interrupt, a handler run on the wrong guest
# context) show up one boot in ten or less, and only when the host is busy. The first failing run is left
# running, so a debugger can be attached to its pid (gdb -p PID -batch -ex 'thread apply all bt 16').
#
#   scripts/hunt-hang.sh --game DIR --build DIR [--runs N] [--secs S] [--busy K] [--press SPEC] [--log FILE]
#
#   --game DIR    the extracted game (default extracted/wii-us)
#   --build DIR   the build directory holding tosdnw_boot (default /var/tmp/tosdnw-build)
#   --runs N      boots to try (default 20)
#   --secs S      seconds each boot runs (default 40; 150 reaches the title and the movie's end)
#   --busy K      busy-loop processes started to load the host (default 4)
#   --press SPEC  TOSDNW_PRESS value, e.g. "0x1000@70,0x1000@75" (default none)
#   --log FILE    output of the current run (default /var/tmp/tosdnw-verify/hunt.log)
#
# Exit status 1 when a run failed (its pid is printed), 0 when none did. Only the processes this script
# starts are ever killed.
set -u

here="$(cd "$(dirname "$0")/.." && pwd)"
game="$here/extracted/wii-us"; build=/var/tmp/tosdnw-build; runs=20; secs=40; busy=4; press=""
log=/var/tmp/tosdnw-verify/hunt.log
while [ $# -gt 0 ]; do
  case "$1" in
    --game) game="$2"; shift 2 ;; --build) build="$2"; shift 2 ;; --runs) runs="$2"; shift 2 ;;
    --secs) secs="$2"; shift 2 ;; --busy) busy="$2"; shift 2 ;; --press) press="$2"; shift 2 ;;
    --log) log="$2"; shift 2 ;; -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
mkdir -p "$(dirname "$log")"

loops=()
for _ in $(seq 1 "$busy"); do (while :; do :; done) & loops+=($!); done
trap 'kill "${loops[@]}" 2>/dev/null' EXIT

for n in $(seq 1 "$runs"); do
  GCRECOMP_AUDIO=null ${press:+TOSDNW_PRESS="$press"} "$build/tosdnw_boot" "$game" "$secs" >"$log" 2>&1 &
  pid=$!
  for _ in $(seq 1 $((secs + 20))); do
    sleep 1
    kill -0 "$pid" 2>/dev/null || break
    if grep -q "(stalled)\|Bad address" "$log"; then
      echo "run $n FAILED, pid $pid still running, log $log"
      exit 1
    fi
  done
  wait "$pid" 2>/dev/null
  echo "run $n ok"
done
echo "no failure in $runs runs"
