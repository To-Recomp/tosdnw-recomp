#!/usr/bin/env bash
# symbols/<id>.csv = the names tools/sdk-identify found (symbols/<id>.matches.tsv; layout pairings left out, they are
# blind) plus the hand names of symbols/<id>.manual.csv, which win at the same address or name.
#
#   scripts/build-symbols.sh [id]      (default rt4eaf)
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
id="${1:-rt4eaf}"
{
  echo "# SDK function names for $id: tools/sdk-identify (references: Twilight Princess, Wind Waker, Tales of Symphonia GQSF),"
  echo "# then the hand names of $id.manual.csv. Built by scripts/build-symbols.sh. addr,name"
  python3 - "$here/symbols/$id.matches.tsv" "$here/symbols/$id.manual.csv" <<'PY'
import csv, sys
names = {}
with open(sys.argv[1]) as f:
    for r in csv.DictReader(f, delimiter="\t"):
        if r["method"] != "layout":
            names[int(r["address"], 16)] = r["name"]
manual = {}
with open(sys.argv[2]) as f:
    for line in f:
        line = line.split("#", 1)[0].strip()
        if line:
            a, n = line.split(",")
            manual[int(a, 16)] = n.strip()
# Names the GameCube runtime replaces with host code that cannot serve a Wii: the SDK's DVD code reads the file system table in
# memory and talks to /dev/di through IOS (gcrecomp/ios.h), so it has to run as recompiled.
native = lambda n: n.startswith("DVD") or n.startswith("__DVD")
names = {a: n for a, n in names.items() if not native(n)}
taken = set(manual.values())
merged = {a: n for a, n in names.items() if n not in taken and a not in manual}
merged.update(manual)
for a in sorted(merged):
    print(f"0x{a:08X},{merged[a]}")
PY
} > "$here/symbols/$id.csv"
echo "$(grep -vc '^#' "$here/symbols/$id.csv") names in symbols/$id.csv"
