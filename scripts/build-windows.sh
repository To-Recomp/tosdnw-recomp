#!/usr/bin/env bash
# Cross-compile tosdnw_boot for Windows (x86_64) on Linux with Zig, from generated/<release>.
#
#   scripts/build-windows.sh [--release rt4eaf] [--work DIR] [--zig PATH] [--jobs N]
#
#   --release ID  game id whose generated code to build (default rt4eaf); run scripts/regen.sh first
#   --work DIR    scratch folder (default /var/tmp/tosdnw-win): Zig, the build tree. The executable is
#                 DIR/build-<ID>/tosdnw_boot.exe. Delete it when you are done (several GB).
#   --zig PATH    a full (untrimmed) Zig executable; default: fetched with ../tos-recomp/scripts/fetch-zig.sh
#   --jobs N      build parallelism (default 4)
#
# The same toolchain as tos-recomp's Windows build (SDL3 built from source and linked statically, Zig's libc++), so the
# result runs on a Windows machine with nothing installed. Nothing derived from the game is committed or shipped:
# the executable holds the generated code and stays on the owner's machines. Send it with scripts/windows-session.sh.
set -euo pipefail

here="$(cd "$(dirname "$0")/.." && pwd)"
tos="${TOS_RECOMP_DIR:-$here/../tos-recomp}"
release=rt4eaf; work=/var/tmp/tosdnw-win; zig=; jobs=4
while [ $# -gt 0 ]; do
  case "$1" in
    --release) release="$2"; shift 2 ;;
    --work) work="$2"; shift 2 ;;
    --zig) zig="$2"; shift 2 ;;
    --jobs) jobs="$2"; shift 2 ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
[ -d "$here/generated/$release" ] || { echo "no generated/$release: run scripts/regen.sh first" >&2; exit 1; }
[ -f "$tos/packaging/zig-toolchain.cmake" ] || { echo "tos-recomp not found at $tos (TOS_RECOMP_DIR)" >&2; exit 1; }
mkdir -p "$work"; work="$(cd "$work" && pwd)"
if [ -z "$zig" ]; then
  zig="$("$tos/scripts/fetch-zig.sh" --host x86_64-linux --out "$work/zig" | tail -n 1)"
fi
[ -x "$zig" ] || { echo "no zig executable at $zig" >&2; exit 1; }

export TOS_ZIG="$zig" TOS_ZIG_TARGET=x86_64-windows-gnu
export ZIG_GLOBAL_CACHE_DIR="$work/zig-cache" ZIG_LOCAL_CACHE_DIR="$work/zig-cache"
build="$work/build-$release"
# SDL3 asks the compiler about each SIMD flag, and with Zig each answer rebuilds its runtime: answers are given up front.
known=(); for v in SSE3 SSE4_1 SSE4_2 AVX AVX2 AVX512F; do known+=("-DCOMPILER_SUPPORTS_$v=1"); done
nice -n 19 cmake -S "$here" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_TOOLCHAIN_FILE="$tos/packaging/zig-toolchain.cmake" -DRELEASE="$release" \
  -DGCRECOMP_FETCH_SDL3=ON -DGCRECOMP_BUILD_TESTS=OFF -DBUILD_TESTING=OFF -DCMAKE_DISABLE_FIND_PACKAGE_nlohmann_json=ON \
  "${known[@]}" >"$work/configure-$release.log" 2>&1 || { tail -30 "$work/configure-$release.log" >&2; exit 1; }
nice -n 19 cmake --build "$build" -j "$jobs" --target tosdnw_boot
ls -l "$build/tosdnw_boot.exe"
