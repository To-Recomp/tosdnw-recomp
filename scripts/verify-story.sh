#!/usr/bin/env bash
# Play chapter 1 past the second fight (scripts/input/chapter1-richter.txt) and check that the story went on: the files the game opened.
#
#   scripts/verify-story.sh --game DIR --build DIR [--secs S] [--workdir DIR] [--audio]
#   scripts/verify-story.sh --game DIR --windows [--winwork DIR] [--secs S] [--workdir DIR] [--audio]
#   scripts/verify-story.sh --from-map --game DIR (--build DIR | --windows) [--audio]
#
# --from-map: only the cave (scripts/input/load-to-richter.txt, about 15 minutes): the guards, the tutorial fight and, with
# --audio, its sound. It needs the save made on the world map after Richter joined, as slot 01 of extracted/nand-map (a NAND
# folder of its own; scripts/input/load-to-richter.txt says how it is made). Unlike the long tape it does not depend on the
# walks of an hour of play.
#
# --windows: the game runs on the Windows machine (scripts/windows-run.sh, the build of scripts/build-windows.sh in --winwork,
# default /var/tmp/tosdnw-win) and the same checks judge the log and the audio it wrote there.
#
# The save in slot 01 at Luin's inn is needed (see scripts/input/load-to-battle.txt). The run plays
# scripts/input/chapter1-richter.txt, a recording of a hand-driven USA run in wall seconds (about 70 minutes; USA and Japanese
# rev 0 and rev 1 reproduce it (the two walks after the tutorial fight wait for its last lines), the European release does not: it stays in the plaza, so it is skipped here with a message: its chapter was
# played through by hand, docs/platforms.md says how). What has to be in the log, in this order (the first open of each):
#   - the lakebed and Alba's scene       Map/d21_01.bin, VS01_015_001
#   - Richter in the shop upstairs       Map/t11_i05.bin, VS01_016_001 ... VS01_016_020
#   - Richter joins                      VS01_017_001 ... VS01_017_007
#   - the guards at the cave             VS01_018_001 ... VS01_018_029
#   - the tutorial fight with Richter    VE01_001_001, VE01_002_001 ... VE01_002_016
#   - the scenes after it                VE01_003_001, VE01_004_001 ... VE01_004_019
# plus no "Bad address" and no watchdog stall. It judges the story; the sound of the fights is judged by verify-battle.sh (the
# bear and Marta's fight) and, with --audio, by this script for the tutorial fight with Richter: the run dumps its audio
# (GCRECOMP_DUMP_AUDIO, about 550 MB) and the dump is read where the fight is on it (the `[dump]` lines of the log, gcrecomp's
# tools/dump-clock.py: the frame counter and the dump's clock only agree at speed 1), against the game's own files:
#   - the battle theme (the MUS_TOSM_B*.brstm the game opens after Richter's battle model BATTLE/CHARACTER/ric.bin) is in the
#     dump sample for sample in one window and in place under the effects in the others (>= 80 % of the windows of its first 38 s);
#   - at least 3 of the 4 waves g45:rwsd0:w0..w2 and g7:rwsd0:w1 of the sound archive (found with a score of 0.5 or more in the
#     fight: the cries and effects of the fight; tools/brsar-match.py) and
#   - at least 3 of the voice lines the game streamed during the fight (VB*_*.brstm, Richter's and Emil's: they are mixed
#     with the music, a line is found at a correlation of 0.45 or more) are in the dump, each where the dump has it.
# Pitch-shifted effects (not found by brsar-match) and the volume and pan of any sound have no reference: unchecked.
set -u
export SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0xffff/0xffff  # hide the host's pads: their input is added to the script's
here="$(cd "$(dirname "$0")/.." && pwd)"
secs=""; work=/var/tmp/tosdnw-verify; game=""; build=""; audio=0; win=0; frommap=0; winwork=/var/tmp/tosdnw-win
gcrecomp="${GCRECOMP_DIR:-$here/../gcrecomp}"
while [ $# -gt 0 ]; do
  case "$1" in
    --game) game="$2"; shift 2 ;; --build) build="$2"; shift 2 ;; --secs) secs="$2"; shift 2 ;; --workdir) work="$2"; shift 2 ;; --audio) audio=1; shift ;;
    --windows) win=1; shift ;; --from-map) frommap=1; shift ;; --winwork) winwork="$2"; shift 2 ;;
    -h|--help) sed -n "2,41p" "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
[ -n "$game" ] && { [ -n "$build" ] || [ "$win" = 1 ]; } || { echo "give --game, and --build or --windows" >&2; exit 2; }
name="$(basename "$game")"
case "$name" in wii-us) id=52543445; release=rt4eaf ;; wii-eu) id=52543450; release=rt4paf ;; wii-jp0) id=5254344a; release=rt4jaf ;; wii-jp1) id=5254344a; release=rt4jaf1 ;; *) echo "unknown game $game" >&2; exit 2 ;; esac
nand="$here/extracted/nand"
[ "$frommap" != 1 ] || nand="$here/extracted/nand-map"
save="$nand/title/00010000/$id/data/01.dat"
[ -f "$save" ] || { echo "== $name: no save in slot 01 ($save): skipped, not checked"; exit 1; }
[ "$name" != wii-eu ] || [ "$frommap" = 1 ] || { echo "== $name: the tape does not reproduce on the European release (it stays in the plaza): skipped, not checked (docs/platforms.md: played by hand)"; exit 1; }
mkdir -p "$work"; log="$work/story_$name.log"; shots="$work/story_$name.shots"; rm -rf "$shots"; mkdir -p "$shots"
tape="$here/scripts/input/chapter1-richter.txt"
keys="Map/d21_01.bin VS01_015_001 Map/t11_i05.bin VS01_016_001 VS01_016_020 VS01_017_001 VS01_017_007 VS01_018_001 VS01_018_029
      VE01_001_001 VE01_002_001 VE01_002_016 VE01_003_001 VE01_004_001 VE01_004_019"
[ -n "$secs" ] || secs=5300
if [ "$frommap" = 1 ]; then
  tape="$here/scripts/input/load-to-richter.txt"
  keys="VS01_018_001 VS01_018_029 VE01_001_001 VE01_002_001 VE01_002_016"
  [ "$secs" != 5300 ] || secs=900
fi
wav="$work/story_$name.wav"; dump=(); [ "$audio" = 1 ] && dump=(GCRECOMP_DUMP_AUDIO="$wav")
if [ "$win" = 1 ]; then
  out="$work/win-story_$name"; rm -rf "$out"
  "$here/scripts/windows-run.sh" --game "$game" --exe "$winwork/build-$release/tosdnw_boot.exe" --secs "$secs" \
    --script "$tape" --shots 40 --nand "$nand" --out "$out" >&2 || { echo "== $name: the Windows run failed (see $out)"; exit 1; }
  cat "$out/game.log" "$out/game.err.log" >"$log"
  [ "$audio" != 1 ] || mv "$out/audio.wav" "$wav"
  shots="$out/shots"
else
  if [ "$frommap" = 1 ]; then
    # the harness takes its NAND next to the game folder: a sandbox with links to the game and a copy of the NAND
    box="$work/box_$name"; rm -rf "$box"; mkdir -p "$box/$name"
    ln -s "$(realpath "$game/sys")" "$box/$name/sys"; ln -s "$(realpath "$game/files")" "$box/$name/files"
    cp -a "$nand" "$box/nand"
    run_game="$box/$name"
  else
    run_game="$game"
  fi
  env TOS_SCRIPT=@"$tape" TOSDNW_SCREENSHOT_DIR="$shots" GCRECOMP_AUDIO=null "${dump[@]}" \
    timeout $((secs + 100)) "$build/tosdnw_boot" "$run_game" "$secs" >"$log" 2>&1
fi
status=0
bad=$(grep -ac "Bad address" "$log"); stalled=$(grep -ac "(stalled)" "$log")
echo "== $name: bad addresses $bad, stalls $stalled"
[ "$bad" = 0 ] && [ "$stalled" = 0 ] || { echo "   FAIL: the run was not clean: $log"; status=1; }
last=0
for k in $keys; do
  # the first open of this file after the previous one's
  f=$(LC_ALL=C awk -v k="$k" -v last="$last" 'index($0, "game opened") && index($0, k) { split($3, a, ":"); if (a[1] + 0 >= last) { print a[1]; exit } }' "$log")
  if [ -z "$f" ]; then echo "   FAIL: $k was not opened (after frame $last)"; status=1; break; fi
  echo "   $k at frame $f"; last=$f
done
[ "$status" = 0 ] && echo "   the story went on to the last of these" || echo "   the shots are in $shots (the last ones show where it stopped)"
[ "$audio" = 1 ] || exit $status

# The sound of the tutorial fight. Opens are read from the log: [script] frame N: game opened PATH.
opened_after() {  # opened_after REGEX FRAME: the frame of the first open of a file matching REGEX at or after FRAME
  LC_ALL=C awk -v rx="$1" -v from="$2" '/game opened/ && $0 ~ rx { split($3, a, ":"); if (a[1] + 0 >= from) { print a[1]; exit } }' "$log"; }
f_ric=$(opened_after 'BATTLE/CHARACTER/ric[.]bin' 0)
f_theme=$(opened_after 'Sound/stream/MUS_TOSM_B[0-9]+[.]brstm' "${f_ric:-0}")
theme=$(LC_ALL=C awk -v f="${f_theme:-0}" '/game opened Sound\/stream\/MUS_TOSM_B[0-9]+\.brstm/ { split($3, a, ":"); if (a[1] + 0 >= f) { print $NF; exit } }' "$log")
f_won=$(opened_after 'Sound/stream/MUS_TOSM_B004[.]brstm' "${f_theme:-0}")
if [ -z "$f_ric" ] || [ -z "$f_theme" ] || [ -z "$f_won" ] || [ ! -s "$wav" ]; then
  echo "   FAIL: the tutorial fight is not on the dump (Richter's model: ${f_ric:-no}, battle theme: ${f_theme:-no}, victory theme: ${f_won:-no}, dump: $wav)"; exit 1
fi
if ! t0=$(python3 "$gcrecomp/tools/dump-clock.py" "$log" "$f_theme") || ! tv=$(python3 "$gcrecomp/tools/dump-clock.py" "$log" "$f_won"); then
  echo "   FAIL: the log has no [dump] lines to place the fight on the dump (is the harness built with the gcrecomp that logs them?)"; exit 1
fi
from=$(python3 -c "print(round($t0 + 2, 1))"); to=$(python3 -c "print(round($t0 + 40, 1))")
echo "   tutorial fight: Richter's model at frame $f_ric, battle theme ${theme##*/} at frame $f_theme (dump $t0 s), victory theme at frame $f_won (dump $tv s)"
python3 "$gcrecomp/tools/audio-match.py" "$wav" "$game/files/$theme" --from "$from" --to "$to" --min-corr 0.4 --anchor-corr 0.98 \
  --require-match 0.8 2>&1 | grep -v "adpcm\|Decoding error" | sed 's/^/   music: /'
[ "${PIPESTATUS[0]}" = 0 ] || { echo "   FAIL: the battle theme is not in the dump as it is in its file"; status=1; }
archive=$(ls "$game"/files/Sound/*.brsar | head -1)
found=$(python3 "$gcrecomp/tools/brsar-match.py" "$wav" "$archive" --from "$from" --to "$tv" --min-score 0.5 --min-len 0.05 --top 40 2>&1 | tail -n +2)
echo "$found" | sed 's/^/   sfx: /'
need=$(echo "$found" | awk '$1 == "score" && $2 >= 0.5 && $10 ~ /^(g45:rwsd0:w[0-2]|g7:rwsd0:w1)$/ && !seen[$10]++ { n++ } END { print n + 0 }')
if [ "$need" -lt 3 ]; then echo "   FAIL: only $need of the 4 waves g45:rwsd0:w0..w2 and g7:rwsd0:w1 found with a score of 0.5 or more"; status=1; else echo "   $need of the 4 waves found"; fi
# The voice lines the game streamed during the fight, each looked for in the dump from the fight's start to its end.
voices=$(LC_ALL=C awk -v a="$f_theme" -v b="$f_won" '/game opened Sound\/stream\/VB[0-9]+_[0-9]+\.brstm/ { split($3, x, ":"); if (x[1] + 0 >= a && x[1] + 0 < b && !seen[$NF]++) print $NF }' "$log")
nv=0; nfound=0
for v in $voices; do
  nv=$((nv + 1))
  r=$(python3 "$gcrecomp/tools/audio-match.py" "$wav" "$game/files/$v" --from "$t0" --to "$(python3 -c "print(round($tv + 5, 1))")" --window 0.4 --min-corr 0.3 \
        --anchor-corr 0.45 --anchors 500 2>&1 | grep -v "adpcm\|Decoding error" | head -1)
  case "$r" in anchor:*) nfound=$((nfound + 1)); echo "   voice ${v##*/}: ${r#anchor: }" ;; *) echo "   voice ${v##*/}: not found" ;; esac
done
if [ "$nfound" -lt 3 ]; then echo "   FAIL: only $nfound of the $nv voice lines of the fight found in the dump (3 needed)"; status=1; else echo "   $nfound of the $nv voice lines of the fight found in the dump"; fi
exit $status
