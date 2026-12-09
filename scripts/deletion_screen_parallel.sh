#!/bin/bash
# deletion_screen_parallel.sh P POOL PASS OUT -- screen POOL by its one-vertex deletions against PASS with P processes
# (2026-10-07; C tool since 2026-10-11). bin/deletion_screen (src/deletion_screen.c: same result as
# scripts/deletion_screen.py, ~20x faster) builds the pass table once (--build), P processes mmap it (one copy in
# memory) and each screens one of P byte ranges of POOL (--range K/P; no copy of POOL); the kept lines are concatenated
# in input order into OUT. Fails (no OUT) if any step fails. Temp files next to OUT. DELETION_SCREEN=<binary> overrides.
set -u
P=$1 POOL=$2 PASS=$3 OUT=$4
HERE="$(cd "$(dirname "$0")" && pwd)"
DS=${DELETION_SCREEN:-$HERE/../bin/deletion_screen}
[ -x "$DS" ] || { echo "deletion_screen_parallel: no $DS (make bin/deletion_screen)" >&2; exit 1; }
tmp=$(mktemp -d "$(dirname "$OUT")/dsp.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
"$DS" --build "$PASS" "$tmp/pass.tbl" 2> "$tmp/build.err" || { echo "deletion_screen_parallel: table build failed" >&2; cat "$tmp/build.err" >&2; exit 1; }
pids=()
for k in $(seq 0 $((P - 1))); do
    nice "$DS" --range $k/$P --out "$tmp/part_$(printf %03d $k).kept" "$POOL" "$tmp/pass.tbl" 2> "$tmp/part_$(printf %03d $k).err" & pids+=($!)
done
rc=0; for p in "${pids[@]}"; do wait $p || rc=1; done
[ $rc -eq 0 ] || { echo "deletion_screen_parallel: a part failed" >&2; cat "$tmp"/*.err >&2; exit 1; }
cat "$tmp"/part_[0-9][0-9][0-9].kept > "$OUT.tmp" && mv "$OUT.tmp" "$OUT"
echo "deletion_screen_parallel: $(cat "$tmp"/part_*.err | awk '/pool/ {for (i=1;i<=NF;i++) if ($i=="pool") p+=$(i+1); if ($NF+0==$NF) k+=$NF} END{print "pool", p, "kept", k}'), pass set $(awk '{print $4}' "$tmp/build.err") -> $OUT" >&2
