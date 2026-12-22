#!/usr/bin/env bash
# Check that sound effects of the game's sound archive are played, sample for sample, by the AX model.
#
#   scripts/verify-sfx.sh [--game DIR --build DIR]... [--secs S] [--workdir DIR]
#
# Defaults as in verify-audio.sh (the four Wii releases). Each release boots for --secs (default 125) with the audio dumped,
# driven by scripts/input/title-menu.txt: it skips the movie, gets past "Press A and B", moves the title menu cursor down (111 s)
# and up (115 s) and confirms NEW GAME (119 s). gcrecomp/tools/brsar-match.py then looks for the waves of the sound archive
# (Sound/*.brsar, decoded from the archive itself) in a window after each press and the script requires the wave the game's
# menu uses: the cursor effect g0:rwsd0:w0 (0.17 s) twice and the confirm effect g0:rwsd0:w1 (0.57 s) with a normalised
# correlation of at least 0.7 (the title music plays over them, which is why the bar is not higher). The run must be clean
# (no "Bad address", no watchdog stall). Needs numpy.
#
# Known limits: three effects of one menu; a voice resampled by AX is not found (pitch-shifted waves do not correlate); the
# effect's volume and pan have no reference.
set -u

here="$(cd "$(dirname "$0")/.." && pwd)"
gcrecomp="${GCRECOMP_DIR:-$here/../gcrecomp}"
secs=125; work=/var/tmp/tosdnw-verify
games=(); builds=()
while [ $# -gt 0 ]; do
  case "$1" in
    --game) games+=("$2"); shift 2 ;; --build) builds+=("$2"); shift 2 ;; --secs) secs="$2"; shift 2 ;;
    --workdir) work="$2"; shift 2 ;;
    -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
if [ ${#games[@]} -eq 0 ]; then
  games=(wii-us wii-eu wii-jp0 wii-jp1)
  builds=(/var/tmp/tosdnw-build /var/tmp/tosdnw-build-rt4paf /var/tmp/tosdnw-build-rt4jaf /var/tmp/tosdnw-build-rt4jaf1)
  for i in "${!games[@]}"; do games[$i]="$here/extracted/${games[$i]}"; done
fi
[ ${#games[@]} -eq ${#builds[@]} ] || { echo "give one --build per --game" >&2; exit 2; }
mkdir -p "$work"

status=0
for i in "${!games[@]}"; do
  game="${games[$i]}"; build="${builds[$i]}"; name="$(basename "$game")"
  wav="$work/sfx_$name.wav"; log="$work/sfx_$name.log"
  GCRECOMP_AX_TRACE=1 GCRECOMP_AUDIO=null GCRECOMP_DUMP_AUDIO="$wav" TOS_SCRIPT=@"$here/scripts/input/title-menu.txt" \
    timeout $((secs + 70)) "$build/tosdnw_boot" "$game" "$secs" >"$log" 2>&1
  bad=$(grep -c "Bad address" "$log"); stalled=$(grep -c "(stalled)" "$log")
  echo "== $name: load $(cut -d' ' -f1 /proc/loadavg), bad addresses $bad, stalls $stalled, voices started $(grep -c 'voice pb' "$log")"
  if [ "$bad" != 0 ] || [ "$stalled" != 0 ]; then echo "   the run was not clean: $log"; status=1; continue; fi
  archive=$(ls "$game"/files/Sound/*.brsar | head -1)  # ToSM.brsar, TOSM.brsar in the EU release
  for check in "110.8 112.6 g0:rwsd0:w0" "114.8 116.6 g0:rwsd0:w0" "118.8 120.6 g0:rwsd0:w1"; do
    set -- $check
    out=$(python3 "$gcrecomp/tools/brsar-match.py" "$wav" "$archive" --from "$1" --to "$2" --min-score 0.5 --min-len 0.05 --top 2 \
      --require-score 0.7 --require-wave "$3") || { status=1; echo "   FAIL (expected $3 in $1-$2 s)"; }
    echo "$out" | tail -n +2 | sed 's/^/   /'
  done
done
exit $status
