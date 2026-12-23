#!/usr/bin/env bash
# Play a release to the title screen and compare what it plays with the game's own audio files.
#
#   scripts/verify-audio.sh [--game DIR --build DIR]...  [--secs S] [--from S --to S] [--workdir DIR]
#
# Without --game/--build, the four Wii releases are checked, as extracted/wii-us, wii-eu, wii-jp0, wii-jp1 built in
# /var/tmp/tosdnw-build, -rt4paf, -rt4jaf, -rt4jaf1 (the layout of the README).
#
# Each release boots for --secs (default 150) with the audio dumped to a WAV (GCRECOMP_DUMP_AUDIO). Start is pressed
# at 70 s and 75 s, which skips the movie wherever the host's speed puts it, so the title music plays from about 80 s.
# The windows from --from to --to (default 85-115, one loop of the 42 s track) are compared with
# Sound/stream/MUS_TOSM_S001.brstm by gcrecomp/tools/audio-match.py, and the opening movie (seconds 33-69) with its own
# track Movie/op.thp (at least 80 % of the 1 s windows). The audio is judged only if the run itself was
# clean: no "Bad address", no watchdog stall.
#
# The host should be quiet: under load the guest runs late and the windows drift. The load average is printed.
# Needs ffmpeg and numpy. Exit status 1 when a run was not clean or fewer than 90 % of the windows match.
#
# --windows: the games run on the Windows machine (scripts/windows-run.sh, builds of scripts/build-windows.sh in --winwork,
# default /var/tmp/tosdnw-win) and the same comparison judges the audio they wrote there; --build is not needed.
set -u

here="$(cd "$(dirname "$0")/.." && pwd)"
gcrecomp="${GCRECOMP_DIR:-$here/../gcrecomp}"
secs=150; from=85; to=115; work=/var/tmp/tosdnw-verify; win=0; winwork=/var/tmp/tosdnw-win
games=(); builds=()
while [ $# -gt 0 ]; do
  case "$1" in
    --game) games+=("$2"); shift 2 ;; --build) builds+=("$2"); shift 2 ;; --secs) secs="$2"; shift 2 ;;
    --from) from="$2"; shift 2 ;; --to) to="$2"; shift 2 ;; --workdir) work="$2"; shift 2 ;;
    --windows) win=1; shift ;; --winwork) winwork="$2"; shift 2 ;;
    -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
if [ ${#games[@]} -eq 0 ]; then
  games=(wii-us wii-eu wii-jp0 wii-jp1)
  builds=(/var/tmp/tosdnw-build /var/tmp/tosdnw-build-rt4paf /var/tmp/tosdnw-build-rt4jaf /var/tmp/tosdnw-build-rt4jaf1)
  for i in "${!games[@]}"; do games[$i]="$here/extracted/${games[$i]}"; done
fi
[ "$win" = 1 ] || [ ${#games[@]} -eq ${#builds[@]} ] || { echo "give one --build per --game" >&2; exit 2; }
mkdir -p "$work"
# The release id of an extracted game folder (the Windows build folders are named after it).
release_of() { case "$(basename "$1")" in wii-us) echo rt4eaf ;; wii-eu) echo rt4paf ;; wii-jp0) echo rt4jaf ;; wii-jp1) echo rt4jaf1 ;; *) echo "unknown game $1" >&2; return 1 ;; esac; }

status=0
for i in "${!games[@]}"; do
  game="${games[$i]}"; name="$(basename "$game")"
  wav="$work/title_$name.wav"; log="$work/title_$name.log"
  if [ "$win" = 1 ]; then
    out="$work/win-title_$name"
    "$here/scripts/windows-run.sh" --game "$game" --exe "$winwork/build-$(release_of "$game")/tosdnw_boot.exe" --secs "$secs" \
      --options 'GCRECOMP_AUDIO_TRACE=1;TOSDNW_PRESS=0x1000@70,0x1000@75' --out "$out" >&2 || { echo "== $name: the Windows run failed"; status=1; continue; }
    cp "$out/audio.wav" "$wav"; cat "$out/game.log" "$out/game.err.log" >"$log"
    echo "== $name (Windows): $(sed -n 's/^cpu: //p' "$out/machine.txt" | tr -d '\r'), bad addresses $(grep -c 'Bad address' "$log"), stalls $(grep -c '(stalled)' "$log")"
  else
    build="${builds[$i]}"
    GCRECOMP_AUDIO_TRACE=1 GCRECOMP_AUDIO=null GCRECOMP_DUMP_AUDIO="$wav" TOSDNW_PRESS="0x1000@70,0x1000@75" \
      timeout $((secs + 70)) "$build/tosdnw_boot" "$game" "$secs" >"$log" 2>&1
    echo "== $name: load $(cut -d' ' -f1 /proc/loadavg)"
  fi
  bad=$(grep -c "Bad address" "$log"); stalled=$(grep -c "(stalled)" "$log")
  echo "   bad addresses $bad, stalls $stalled"
  if [ "$bad" != 0 ] || [ "$stalled" != 0 ]; then echo "   the run was not clean: $log"; status=1; continue; fi
  python3 "$gcrecomp/tools/audio-match.py" "$wav" "$game/files/Sound/stream/MUS_TOSM_S001.brstm" \
    --from "$from" --to "$to" --require-match 0.9 | grep -v "differs until\|below"; [ "${PIPESTATUS[0]}" = 0 ] || status=1
  # The opening movie (about 32-70 s into the run) against its own sound track.
  echo "   opening movie:"
  python3 "$gcrecomp/tools/audio-match.py" "$wav" "$game/files/Movie/op.thp" --from 33 --to 69 --require-match 0.8 2>&1 \
    | grep -v "differs until\|below\|adpcm_thp\|Decoding error" | tail -n 3 | sed 's/^/   /' ; [ "${PIPESTATUS[0]}" = 0 ] || status=1
done
exit $status
