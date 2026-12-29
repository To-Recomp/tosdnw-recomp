#!/usr/bin/env bash
# Run tosdnw_boot.exe on a Windows machine reached over SSH, on its physical console, and bring the results back.
#
#   scripts/windows-run.sh --game extracted/wii-us --exe BUILD/tosdnw_boot.exe --secs 125 --out DIR
#                          [--script FILE] [--options 'A=1;B=2'] [--shots N] [--host win] [--dest tosdnw-win] [--no-send]
#                          [--wait-quiet PCT] [--quiet-max S] [--nand DIR]
#
#   --game DIR     an extracted Wii game (sys/, files/); sent once to <dest>/game/<name> (rsync: only what changed), the
#                  nand skeleton extracted/nand next to it
#   --nand DIR     the NAND folder sent as <dest>/game/nand, which is made a mirror of it (default extracted/nand: the saves)
#   --exe FILE     the build of scripts/build-windows.sh (it holds the generated code: for the owner's machines only)
#   --secs N       the harness stops after N seconds (default 60)
#   --out DIR      receives game.log, game.err.log, audio.wav, machine.txt, exit-code.txt and shots/
#   --script FILE  scripted input (gcrecomp docs/INPUT_SCRIPT.md), sent to <dest>/in and played with TOS_SCRIPT
#   --options S    'NAME=VALUE;NAME=VALUE': environment variables for the game
#   --shots N      keep N screenshots (TOSDNW_SCREENSHOT_DIR)
#   --no-send      the files on the Windows machine are already the ones to run
#   --wait-quiet P before the run, wait until the machine's total CPU use is under P % (mean of 3 samples 2 s apart, twice in a
#                  row); default 30, 0 does not wait. The machine is shared (other jobs compile and run games on it) and a game
#                  that gets a share of the CPU runs slower than real time: a movie at 20 images/s, its sound off the track.
#                  After --quiet-max seconds (default 1800) the run goes on and says so (noisy.txt in --out).
#
# The Windows side is a Windows 11 machine with the `win` alias in ~/.ssh/config (an administrator) and rsync (MSYS2). The game
# window needs a desktop: top-recomp's tools/win_console.ps1 (sent along; TOP_RECOMP_DIR) starts run.ps1 in the console session,
# on the default desktop when someone is signed in and on the sign-in screen's desktop when nobody is. The result is judged by the
# caller (scripts/verify-audio.sh --windows ...). Exit status 1 when the game did not stop by itself.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
top="${TOP_RECOMP_DIR:-$here/../top-recomp}"
game=; exe=; secs=60; out=; script=; options=; shots=0; host=win; dest=tosdnw-win; send=1; nand="$here/extracted/nand"; quiet=30; quiet_max=1800
while [ $# -gt 0 ]; do
  case "$1" in
    --game) game="$2"; shift 2 ;; --exe) exe="$2"; shift 2 ;; --secs) secs="$2"; shift 2 ;; --out) out="$2"; shift 2 ;;
    --script) script="$2"; shift 2 ;; --options) options="$2"; shift 2 ;; --shots) shots="$2"; shift 2 ;;
    --host) host="$2"; shift 2 ;; --dest) dest="$2"; shift 2 ;; --no-send) send=0; shift ;; --nand) nand="$2"; shift 2 ;;
    --wait-quiet) quiet="$2"; shift 2 ;; --quiet-max) quiet_max="$2"; shift 2 ;;
    -h|--help) sed -n '2,27p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
[ -n "$game" ] && [ -n "$out" ] || { echo "--game and --out are required" >&2; exit 2; }
name="$(basename "$game")"; mkdir -p "$out"
# a dest relative to the Windows home: rsync would read C:\... as a host name
case "$dest" in [A-Za-z]:*|/*) echo "--dest is relative to the Windows home" >&2; exit 2 ;; esac

# The SSH connection to a Windows machine drops now and then (rsync "protocol data stream", exit 12): try three times.
retry() { local n; for n in 1 2 3; do "$@" && return 0; echo "[windows] '$1 $2' failed (try $n of 3)" >&2; sleep 5; done; return 1; }
if [ "$send" = 1 ]; then
  [ -f "$exe" ] || { echo "--exe must be the tosdnw_boot.exe of build-windows.sh" >&2; exit 2; }
  ssh "$host" "New-Item -ItemType Directory -Force '$dest/bin','$dest/game','$dest/in' | Out-Null"
  retry nice -n 19 rsync -az --partial "$exe" "$host:$dest/bin/tosdnw_boot.exe"
  retry nice -n 19 rsync -az "$here"/packaging/windows/*.ps1 "$top/tools/win_console.ps1" "$host:$dest/"
  retry nice -n 19 rsync -aL --partial "$game/sys" "$game/files" "$host:$dest/game/$name/"
  retry nice -n 19 rsync -a --delete "$nand/" "$host:$dest/game/nand/"
  [ -z "$script" ] || retry nice -n 19 rsync -az "$script" "$host:$dest/in/"
fi
# The machine is shared: wait for a moment when nothing else is using it (see --wait-quiet).
if [ "$quiet" != 0 ]; then
  waited=0; calm=0
  while [ "$calm" -lt 2 ] && [ "$waited" -lt "$quiet_max" ]; do
    cpu=$(ssh "$host" "[int]((Get-Counter '\\Processor(_Total)\\% Processor Time' -SampleInterval 2 -MaxSamples 3).CounterSamples | Measure-Object CookedValue -Average).Average" | tr -d '\r\n' || true)
    if [ -n "$cpu" ] && [ "$cpu" -lt "$quiet" ] 2>/dev/null; then calm=$((calm + 1)); else calm=0; sleep 10; waited=$((waited + 16)); fi
  done
  if [ "$calm" -lt 2 ]; then
    echo "[windows] the machine was not quiet (CPU ${cpu:-?} %) after $quiet_max s: running anyway" >&2
    echo "CPU ${cpu:-?} % after $quiet_max s" >"$out/noisy.txt"
  elif [ "$waited" -gt 0 ]; then echo "[windows] waited $waited s for a quiet machine" >&2; fi
fi
run="$name-$(date +%H%M%S)"
args="'-Run','$run','-Game','$name','-Seconds','$secs','-Shots','$shots'"
[ -z "$script" ] || args="$args,'-InputScript','$(basename "$script")'"
[ -z "$options" ] || args="$args,'-Options','$options'"
echo "[windows] $run on $host (the game stops after $secs s)"
ssh "$host" "Set-Location '$dest'; & ./win_console.ps1 -Script ./run.ps1 -ScriptArgs $args -TimeoutS $((secs + 240))" || true
retry nice -n 19 rsync -az "$host:$dest/out/$run/" "$out/" || true
echo "[windows] exit code $(tr -d '\r\n' <"$out/exit-code.txt" 2>/dev/null || echo '?'), results in $out"
[ -f "$out/done.txt" ] || { echo "[windows] the run did not finish" >&2; exit 1; }
[ ! -f "$out/hang.txt" ] || { cat "$out/hang.txt" >&2; exit 1; }
