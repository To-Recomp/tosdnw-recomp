#!/usr/bin/env bash
# Play the first fight of the game and check what it sounds like against the game's own sound files.
#
#   scripts/verify-battle.sh [--game DIR --build DIR]... [--secs S] [--workdir DIR] [--windows] [--winwork DIR]
#
# Default: extracted/wii-us built in /var/tmp/tosdnw-build (the layout of the README). The run is driven by
# scripts/input/load-to-battle.txt: LOAD the save made at Luin's inn, walk to the east bridge, pick Lake Sinoa Cave on the
# world map and fight the bear with A. The save has to exist in the NAND the harness uses
# (extracted/nand/title/00010000/<title id>/data/01.dat; the header of the script says how to make it). A release without
# one is skipped, with a message (it is not a pass).
#
# What has to hold, in this order:
#   - the run is clean: no "Bad address", no watchdog stall;
#   - the fight was reached: the game opened BATTLE/ENEMY/bst103.bin (the bear) and the battle theme MUS_TOSM_B*.brstm after it;
#   - the battle theme is in the dump: one window matches the file sample for sample (correlation >= 0.98, tools/audio-match.py)
#     and every other window of the fight is at the same place in the file with the effects over it (>= 0.4);
#   - at least 3 of the 4 waves of group 13 of the sound archive that the fight plays at their own pitch (g13:rwsd0:w0..w3,
#     the cries of the fight) are found in the dump with a normalised correlation of >= 0.55 (the Japanese waves are 0.85 to 1.15 s long and score 0.55 to 0.75; tools/brsar-match.py);
#   - the same two checks for the second fight, with Marta (the game opens BATTLE/CHARACTER/mar.bin, then MUS_TOSM_B007; 80 % of the
#     windows for its theme: single 1 s windows read 0.31-0.39 under the 0.4 (up to 6 of 37 on Windows, none of the shifts of a gap),
#     most likely loud effects and voices over the music; a wrong theme reads about 0): the run
#     has to be long enough for it (about 335 s after the start on all releases);
#   - the second fight ends: the victory theme (MUS_TOSM_B004), then the scene and Map/d21_01, Lake Sinoa's lakebed, where the
#     script runs at speed 4 (about 420 s of play, then 40 to 120 s more at 4x; the default --secs 560).
# The fight window is read from the frame at which the game opened the bear (the frame counter is the VI retrace: 59.94 Hz, the
# European release 50 Hz, as the PAL game starts in 50 Hz) and the dump's clock is the same: USA, the battle theme opens at frame
# 11854 and starts at 197.77 s of the dump; EU, at frame 9927 and 198.55 s.
#
# --windows: the games run on the Windows machine (scripts/windows-run.sh, builds of scripts/build-windows.sh in --winwork,
# default /var/tmp/tosdnw-win) and the same checks judge the audio they wrote there; --build is not needed.
#
# Known limits: one fight of one release (USA); the effects that AX plays resampled (the sword swings and hits, as far as can
# be told) are not found by brsar-match (pitch-shifted waves do not correlate), so most of the fight's effects are unchecked;
# the volume and pan of a voice have no reference.
set -u
export SDL_GAMECONTROLLER_IGNORE_DEVICES_EXCEPT=0xffff/0xffff  # hide the host's pads: their input is added to the script's

here="$(cd "$(dirname "$0")/.." && pwd)"
gcrecomp="${GCRECOMP_DIR:-$here/../gcrecomp}"
secs=560; work=/var/tmp/tosdnw-verify; win=0; winwork=/var/tmp/tosdnw-win
games=(); builds=()
while [ $# -gt 0 ]; do
  case "$1" in
    --game) games+=("$2"); shift 2 ;; --build) builds+=("$2"); shift 2 ;; --secs) secs="$2"; shift 2 ;;
    --workdir) work="$2"; shift 2 ;; --windows) win=1; shift ;; --winwork) winwork="$2"; shift 2 ;;
    -h|--help) sed -n "2,34p" "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
if [ ${#games[@]} -eq 0 ]; then
  games=("$here/extracted/wii-us"); builds=(/var/tmp/tosdnw-build)
fi
[ "$win" = 1 ] || [ ${#games[@]} -eq ${#builds[@]} ] || { echo "give one --build per --game" >&2; exit 2; }
mkdir -p "$work"
release_of() { case "$(basename "$1")" in wii-us) echo rt4eaf ;; wii-eu) echo rt4paf ;; wii-jp0) echo rt4jaf ;; wii-jp1) echo rt4jaf1 ;; *) echo "unknown game $1" >&2; return 1 ;; esac; }
title_id_of() { case "$(basename "$1")" in wii-us) echo 52543445 ;; wii-eu) echo 52543450 ;; wii-jp0|wii-jp1) echo 5254344a ;; esac; }
script="$here/scripts/input/load-to-battle.txt"

status=0
for i in "${!games[@]}"; do
  game="${games[$i]}"; name="$(basename "$game")"
  save="$here/extracted/nand/title/00010000/$(title_id_of "$game")/data/01.dat"
  if [ ! -f "$save" ]; then echo "== $name: no save in slot 01 ($save): skipped, not checked"; status=1; continue; fi
  wav="$work/battle_$name.wav"; log="$work/battle_$name.log"
  if [ "$win" = 1 ]; then
    out="$work/win-battle_$name"
    "$here/scripts/windows-run.sh" --game "$game" --exe "$winwork/build-$(release_of "$game")/tosdnw_boot.exe" --secs "$secs" \
      --script "$script" --shots 1 --out "$out" >&2 || { echo "== $name: the Windows run failed"; status=1; continue; }
    cp "$out/audio.wav" "$wav"; cat "$out/game.log" "$out/game.err.log" >"$log"
    where="Windows, $(sed -n 's/^cpu: //p' "$out/machine.txt" | tr -d '\r')"
  else
    build="${builds[$i]}"
    shots="$work/battle_$name.shots"; rm -rf "$shots"; mkdir -p "$shots"
    TOS_SCRIPT=@"$script" TOSDNW_SCREENSHOT_DIR="$shots" GCRECOMP_AUDIO=null GCRECOMP_DUMP_AUDIO="$wav" \
      timeout $((secs + 70)) "$build/tosdnw_boot" "$game" "$secs" >"$log" 2>&1
    where="load $(cut -d' ' -f1 /proc/loadavg)"
  fi
  bad=$(grep -ac "Bad address" "$log"); stalled=$(grep -ac "(stalled)" "$log")
  echo "== $name: $where, bad addresses $bad, stalls $stalled"
  if [ "$bad" != 0 ] || [ "$stalled" != 0 ]; then echo "   the run was not clean: $log"; status=1; continue; fi
  # The fight: the frame at which the game opened the bear, and the battle theme it opened after that.
  frame=$(grep -a "game opened BATTLE/ENEMY/bst103.bin" "$log" | head -1 | sed -n 's/.*frame \([0-9]*\):.*/\1/p')
  theme=$(awk -v f="${frame:-0}" '/game opened Sound\/stream\/MUS_TOSM_B[0-9]*\.brstm/ { split($3, a, ":"); if (a[1] + 0 >= f) { print $NF; exit } }' "$log")
  if [ -z "$frame" ] || [ -z "$theme" ]; then
    echo "   FAIL: no fight reached (bear opened: ${frame:-no}, battle theme: ${theme:-none})"; status=1; continue
  fi
  hz=59.94; [ "$name" = wii-eu ] && hz=50
  from=$(python3 -c "print(round($frame / $hz + 2, 1))"); to=$(python3 -c "print(round($frame / $hz + 40, 1))")
  echo "   fight reached: the bear opened at frame $frame, battle theme $theme, window $from-$to s of the dump"
  python3 "$gcrecomp/tools/audio-match.py" "$wav" "$game/files/$theme" --from "$from" --to "$to" --min-corr 0.4 --anchor-corr 0.98 \
    --require-match 0.9 2>&1 | grep -v "adpcm\|Decoding error" | sed 's/^/   music: /'; [ "${PIPESTATUS[0]}" = 0 ] || { echo "   FAIL: the battle theme is not in the dump as it is in its file"; status=1; }
  archive=$(ls "$game"/files/Sound/*.brsar | head -1)
  # The cries come at the player's blows, so how many of them play in 38 s varies from run to run: the effects are looked for
  # until the fight is over (the scene that follows it opens Map/ep01_sc014 again).
  end1=$(awk -v f="$frame" '/game opened Map\/ep01_sc014\.bin/ { split($3, a, ":"); if (a[1] + 0 > f) { print a[1]; exit } }' "$log")
  to_sfx=$to; [ -n "$end1" ] && to_sfx=$(python3 -c "print(round($end1 / $hz, 1))")
  found=$(python3 "$gcrecomp/tools/brsar-match.py" "$wav" "$archive" --from "$from" --to "$to_sfx" --min-score 0.55 --min-len 0.05 --top 40 2>&1 | tail -n +2)
  echo "$found" | sed 's/^/   sfx: /'
  need=$(echo "$found" | awk '$1 == "score" && $2 >= 0.55 && $10 ~ /^g13:rwsd0:w[0-3]$/ && !seen[$10]++ { n++ } END { print n + 0 }')
  if [ "$need" -lt 3 ]; then echo "   FAIL: only $need of the 4 waves g13:rwsd0:w0..w3 found with a score of 0.55 or more"; status=1; else echo "   $need of the 4 waves g13:rwsd0:w0..w3 found"; fi
  # The second fight (Marta joins): the game opens her battle model after the scene, then another battle theme.
  frame2=$(grep -a "game opened BATTLE/CHARACTER/mar.bin" "$log" | head -1 | sed -n 's/.*frame \([0-9]*\):.*/\1/p')
  theme2=$(awk -v f="${frame2:-0}" -v t="$theme" '/game opened Sound\/stream\/MUS_TOSM_B[0-9]*\.brstm/ { split($3, a, ":"); if (a[1] + 0 >= f && $NF != t) { print $NF; exit } }' "$log")
  if [ -z "$frame2" ] || [ -z "$theme2" ]; then
    echo "   FAIL: the second fight (with Marta) was not reached (Marta's model: ${frame2:-no}, theme: ${theme2:-none})"; status=1; continue
  fi
  from2=$(python3 -c "print(round($frame2 / $hz + 2, 1))"); to2=$(python3 -c "print(round($frame2 / $hz + 40, 1))")
  echo "   second fight reached: Marta's model opened at frame $frame2, battle theme $theme2, window $from2-$to2 s"
  python3 "$gcrecomp/tools/audio-match.py" "$wav" "$game/files/$theme2" --from "$from2" --to "$to2" --min-corr 0.4 --anchor-corr 0.98 \
    --require-match 0.8 2>&1 | grep -v "adpcm\|Decoding error" | sed 's/^/   music2: /'; [ "${PIPESTATUS[0]}" = 0 ] || { echo "   FAIL: the second battle theme is not in the dump as it is in its file"; status=1; }
  won=$(awk -v f="$frame2" '/game opened Sound\/stream\/MUS_TOSM_B004\.brstm/ { split($3, a, ":"); if (a[1] + 0 >= f) { print a[1]; exit } }' "$log")
  to2_sfx=$to2; [ -n "$won" ] && to2_sfx=$(python3 -c "print(round($won / $hz, 1))")
  found2=$(python3 "$gcrecomp/tools/brsar-match.py" "$wav" "$archive" --from "$from2" --to "$to2_sfx" --min-score 0.55 --min-len 0.05 --top 40 2>&1 | tail -n +2)
  echo "$found2" | sed 's/^/   sfx2: /'
  need2=$(echo "$found2" | awk '$1 == "score" && $2 >= 0.55 && $10 ~ /^g13:rwsd0:w[0-3]$/ && !seen[$10]++ { n++ } END { print n + 0 }')
  if [ "$need2" -lt 3 ]; then echo "   FAIL: only $need2 of the 4 waves found in the second fight"; status=1; else echo "   $need2 of the 4 waves found in the second fight"; fi
  # How it ends: the victory theme (MUS_TOSM_B004), the scene after it (Map/ep01_sc014 again) and the lakebed (Map/d21_01).
  # What is read is the log of the files the game opened, in that order; the dump after the victory is not judged.
  lake=$(awk -v f="${won:-0}" '/game opened Map\/d21_01\.bin/ { split($3, a, ":"); if (a[1] + 0 >= f) { print a[1]; exit } }' "$log")
  if [ -z "$won" ] || [ -z "$lake" ]; then
    echo "   FAIL: the second fight did not end as it should (victory theme at frame ${won:-never}, the lakebed at frame ${lake:-never})"; status=1
  else
    echo "   the second fight is won (victory theme at frame $won) and the game goes on to Lake Sinoa's lakebed (frame $lake)"
  fi
done
exit $status
