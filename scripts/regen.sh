#!/usr/bin/env bash
# Rebuild gcrecomp's recompiler and regenerate the C++ from the extracted game's main.dol.
#
# Developer shortcut: repo-local extracted/ and generated/ (both git-ignored, never committed).
# gcrecomp is a sibling directory (override with GCRECOMP_DIR).
#
#   scripts/regen.sh [--game DIR] [--release ID] [--check]
#
#   --game DIR      the extracted Wii game: DIR/sys/main.dol (default extracted/wii-us)
#   --release ID    symbols/ID.csv and symbols/ID.extra_funcs.txt are used when present; default: the
#                   game id of DIR/sys/boot.bin, lower case (rt4eaf)
#   --check         also compile every generated file with -fsyntax-only (no object code kept)
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
gcrecomp="${GCRECOMP_DIR:-$here/../gcrecomp}"
game="$here/extracted/wii-us"; release=""; check=0
while [ $# -gt 0 ]; do
  case "$1" in
    --game) game="$2"; shift 2 ;; --release) release="$2"; shift 2 ;; --check) check=1; shift ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
dol="$game/sys/main.dol"
[ -f "$dol" ] || { echo "missing $dol: extract the game first (README, 'Providing your game')" >&2; exit 1; }
[ -n "$release" ] || release="$(head -c 6 "$game/sys/boot.bin" | tr 'A-Z' 'a-z')"
out="$here/generated/$release"

args=()
[ -f "$here/symbols/$release.csv" ] && args+=(--csv "$here/symbols/$release.csv")
[ -f "$here/symbols/$release.extra_funcs.txt" ] && args+=(--extra-funcs "$here/symbols/$release.extra_funcs.txt")
echo "[regen] $release: ${args[*]:-no symbols}"

cmake -S "$gcrecomp" -B /var/tmp/gcrecomp-build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DGCRECOMP_BUILD_RUNTIME=OFF -DGCRECOMP_BUILD_EXAMPLE=OFF >/dev/null
nice -n 19 cmake --build /var/tmp/gcrecomp-build --target gcrecomp_recompiler -j4

rm -rf "$out"
/var/tmp/gcrecomp-build/gcrecomp_recompiler "$dol" "${args[@]}" --discover-pointers "${DISCOVER:-aggressive}" --output "$out" --project tosdnw
echo "[regen] $(ls "$out" | wc -l) files, $(du -sh "$out" | cut -f1) in $out"

if [ "$check" = 1 ]; then
  : > "$out/check.log"
  fail=$(ls "$out"/*.cpp | xargs -P4 -I{} sh -c \
    'nice -n 19 g++ -std=c++20 -w -fsyntax-only -I"$1/include" -I"$2" {} 2>>"$2/check.log" || echo {}' _ "$gcrecomp" "$out" | wc -l)
  echo "[regen] syntax check: $fail failing file(s) (details in $out/check.log)"
  [ "$fail" = 0 ]
fi
