#!/usr/bin/env bash
# Play chapter 1 past the second fight (scripts/input/chapter1-richter.txt) and check that the story went on: the files the game opened.
#
#   scripts/verify-story.sh --game DIR --build DIR [--secs S] [--workdir DIR]
#
# The save in slot 01 at Luin's inn is needed (see scripts/input/load-to-battle.txt). The run is about 70 minutes: the script is a
# recording of a hand-driven USA run, so it is only as good as its replay: Japanese rev 0 reproduced it, the European release does
# not (it stays in the plaza), and the verdict says so. What has to be in the log, in this order (the first open of each):
#   - the lakebed and Alba's scene       Map/d21_01.bin, VS01_015_001
#   - Richter in the shop upstairs       Map/t11_i05.bin, VS01_016_001 ... VS01_016_020
#   - Richter joins                      VS01_017_001 ... VS01_017_007
#   - the guards at the cave             VS01_018_001 ... VS01_018_029
#   - the tutorial fight with Richter    VE01_001_001, VE01_002_001 ... VE01_002_016, his voices VB16_1101
#   - the scenes after it                VE01_003_001, VE01_004_001 ... VE01_004_019
# plus no "Bad address" and no watchdog stall. It judges the story, not the audio (run verify-battle.sh for that).
set -u
here="$(cd "$(dirname "$0")/.." && pwd)"
secs=4300; work=/var/tmp/tosdnw-verify; game=""; build=""
while [ $# -gt 0 ]; do
  case "$1" in
    --game) game="$2"; shift 2 ;; --build) build="$2"; shift 2 ;; --secs) secs="$2"; shift 2 ;; --workdir) work="$2"; shift 2 ;;
    -h|--help) sed -n "2,17p" "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
[ -n "$game" ] && [ -n "$build" ] || { echo "give --game and --build" >&2; exit 2; }
name="$(basename "$game")"
case "$name" in wii-us) id=52543445 ;; wii-eu) id=52543450 ;; wii-jp0|wii-jp1) id=5254344a ;; *) echo "unknown game $game" >&2; exit 2 ;; esac
save="$here/extracted/nand/title/00010000/$id/data/01.dat"
[ -f "$save" ] || { echo "== $name: no save in slot 01 ($save): skipped, not checked"; exit 1; }
mkdir -p "$work"; log="$work/story_$name.log"; shots="$work/story_$name.shots"; rm -rf "$shots"; mkdir -p "$shots"
TOS_SCRIPT=@"$here/scripts/input/chapter1-richter.txt" TOSDNW_SCREENSHOT_DIR="$shots" GCRECOMP_AUDIO=null \
  timeout $((secs + 100)) "$build/tosdnw_boot" "$game" "$secs" >"$log" 2>&1
status=0
bad=$(grep -ac "Bad address" "$log"); stalled=$(grep -ac "(stalled)" "$log")
echo "== $name: bad addresses $bad, stalls $stalled"
[ "$bad" = 0 ] && [ "$stalled" = 0 ] || { echo "   FAIL: the run was not clean: $log"; status=1; }
last=0
for k in Map/d21_01.bin VS01_015_001 Map/t11_i05.bin VS01_016_001 VS01_016_020 VS01_017_001 VS01_017_007 VS01_018_001 VS01_018_029 \
         VE01_001_001 VE01_002_001 VB16_1101 VE01_002_016 VE01_003_001 VE01_004_001 VE01_004_019; do
  # the first open of this file after the previous one's
  f=$(LC_ALL=C awk -v k="$k" -v last="$last" 'index($0, "game opened") && index($0, k) { split($3, a, ":"); if (a[1] + 0 >= last) { print a[1]; exit } }' "$log")
  if [ -z "$f" ]; then echo "   FAIL: $k was not opened (after frame $last)"; status=1; break; fi
  echo "   $k at frame $f"; last=$f
done
[ "$status" = 0 ] && echo "   the story went on to the end of the cave's first scenes" || echo "   the shots are in $shots (the last ones show where it stopped)"
exit $status
