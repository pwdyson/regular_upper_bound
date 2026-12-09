#!/bin/bash
# kappa_d0_step.sh -- worker "binary" that chains glue --depth0-list and pool_filter --kappa on one batch,
# for catalogues whose depth-0 mask lists are too big to store (e.g. ge6_4_6_n13: ~220 GB of lists).
#
#   kappa_d0_step.sh <k> <batch.g6> <out_base> [--keep-masks] <glue args...> --pf <pool_filter args...>
#
# --keep-masks: pass --print-masks to pool_filter, so every reported line (all graphs with a mask,
# given --report-min 1) also carries " masklist=m1,m2,..." -- the depth-0 list -- instead of the
# list being thrown away with the temp files. Use it whenever the lists are small enough to keep.
#
# worker.py calls it like any binary (k, batch, out_base, then --extra split on spaces). It runs
#   glue <k> <batch.g6> <tmp>/d0 <glue args>             (worker mode; writes <tmp>/d0.g6: mask lines + COUNT/DONE)
#   pool_filter <k> <mask lines> <out_base> <pf args>    (worker mode; writes HIST/high lines/COUNT/DONE)
# and only pool_filter's output reaches the coordinator. glue and pool_filter are taken from this
# script's own directory. Any failure exits non-zero with no DONE line, so worker.py refuses the batch
# and the coordinator reassigns it. Batch graphs with no depth-0 mask have kappa' = 0 and appear
# nowhere (as in the stored-list runs: those lists also omit them).
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
[[ $# -ge 4 ]] || { echo "usage: $0 <k> <batch.g6> <out_base> <glue args> --pf <pool_filter args>" >&2; exit 2; }
k=$1 in=$2 out=$3; shift 3
gargs=() keep=false
while [[ $# -gt 0 && "$1" != "--pf" ]]; do
    if [[ "$1" == "--keep-masks" ]]; then keep=true; else gargs+=("$1"); fi; shift
done
[[ "${1:-}" == "--pf" ]] || { echo "kappa_d0_step: missing --pf" >&2; exit 2; }
shift; pargs=("$@"); $keep && pargs+=(--print-masks)
# Temp files go next to the batch file, i.e. in worker.py's own tmp/ (LOCAL_TMP_DIR), never the OS
# /tmp, which is small or shared on some hosts (a fleet host, 2026-10-04: /tmp full -> every batch failed).
# worker.py checks free space there and on / before each batch; check again here (MIN_FREE_MB, default
# 1024) and refuse without a DONE line, so the coordinator reassigns the batch.
tdir=$(dirname "$in"); MIN_FREE_MB=${MIN_FREE_MB:-1024}
for p in "$tdir" /; do
    free=$(df -Pm "$p" 2>/dev/null | awk 'NR==2 {print $4}')
    [[ -n "$free" && "$free" -ge "$MIN_FREE_MB" ]] || { echo "kappa_d0_step: only ${free:-?} MB free on $p (need $MIN_FREE_MB) -- refusing" >&2; exit 1; }
done
tmp=$(mktemp -d "$tdir/kappa_d0_step.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 143' TERM INT HUP          # so the EXIT trap also cleans up when the worker kills us
"$DIR/glue" "$k" "$in" "$tmp/d0" "${gargs[@]}" > "$tmp/glue.out" 2> "$tmp/glue.err" \
    || { echo "kappa_d0_step: glue failed (rc=$?)" >&2; cat "$tmp/glue.err" >&2; exit 1; }
grep -q '^DONE ' "$tmp/d0.g6" || { echo "kappa_d0_step: glue output has no DONE line" >&2; exit 1; }
grep -v -e '^COUNT ' -e '^DONE ' -e '^STATS ' "$tmp/d0.g6" > "$tmp/masks.txt"
"$DIR/pool_filter" "$k" "$tmp/masks.txt" "$out" "${pargs[@]}"
exit $?
