#!/bin/bash
# window_rows_step.sh -- worker "binary" (2026-10-06): depth-0 rows by glue_mac --list-rows, then the pool_filter
# window test for one or more (t, lo, hi), on one batch of plain g6 graphs; nothing but the verdicts is kept (the
# lists of e.g. all 78.5M ge6_5_5_n11 would be ~60 GB, and glue_mac recomputes them in ~3 ms per graph).
#
#   window_rows_step.sh <k> <batch.g6> <out_base> --omega W --alpha A [--maxreg M] [--node-limit N]
#                       [pool_filter window options] --window T:LO:HI [--window T:LO:HI ...]
#
# pool_filter window options (2026-10-26; passed to pool_filter only): --mu-window --demand-bounds --triple-prop
# --triple-window --quad-window --struct-test --struct-root --struct-root-fast --a-degrees; --relabel-asc, --a-degrees-future (2026-11-19).
#
# Writes <out_base>.g6: one line per batch graph that some window does NOT prune,
#   "<g6> rows=<number of depth-0 rows> w<T>:<LO>:<HI>=PASS|PRUNE|UNKNOWN ..."   (windows in the order given)
# then "DONE <graphs in the batch>". Graphs with no depth-0 row, or pruned by every window, are left out (they cannot
# be the non-neighbourhood in any of the splits). Input lines may carry trailing fields (e.g. "kappa=7"): only the
# first token is used. glue_mac and pool_filter are taken from this script's own directory. Temp files go next to the
# batch file (worker.py's own tmp/), with a free-space check; any failure exits non-zero with no DONE line, so
# worker.py refuses the batch and the coordinator reassigns it.
# 2026-11-07 (the user: the merged binary, sorted inputs):
#   --merged          one process, pool_filter --compute-rows --prefix-reuse, instead of glue_mac --list-rows | pool_filter
#                     (same verdicts: tests/test_pool_filter_compute_rows.sh); --pf-bin NAME picks the pool_filter in this
#                     script's directory (default pool_filter; pool_filter_avx2 on AVX2 hosts)
#   --pf-bin auto     (2026-11-07, fleet) pool_filter_avx2 here if the CPU has AVX2, else pool_filter_sse42, else pool_filter
#   --complement      with --merged: pool_filter --complement-graph (no nauty; 2026-11-07); without it, nauty complg first:
#                     complement each batch graph first (nauty complg: $NAUTY_COMPLG, else ./complg here, else nauty-complg
#                     on PATH) -- the A-side screens (eq N = 27); the output lines then carry the complemented g6
#   --require-sorted  refuse (exit 1, no DONE) a batch that is not sorted as stored (check_sorted.sh beside this script)
#   --tally           (2026-11-13, review F4b) one more line before DONE: "ROWSTALLY <graphs> <no rows> <pruned with rows> <kept>"
#                     -- graphs with no depth-0 row (dropped before any window test), graphs with rows that every window pruned,
#                     graphs kept; the run's sums (fleet_run_output.sh, pool_filter_summary.sh) show whether the window test did
#                     the pruning (a misconfigured step -- e.g. the wrong frame -- moves graphs between the first two counts)
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
[[ $# -ge 4 ]] || { echo "usage: $0 <k> <batch.g6> <out_base> --omega W --alpha A --window T:LO:HI ..." >&2; exit 2; }
k=$1 in=$2 out=$3; shift 3
# 2026-10-29: <out_base>.g6 must not be the batch file (a test once overwrote its own input this way)
[[ "$out.g6" -ef "$in" ]] && { echo "window_rows_step: output $out.g6 is the input file $in -- refusing" >&2; exit 2; }
common=() windows=() nl=() pfo=() MERGED=0 COMPL=0 REQSORT=0 TALLY=0 PFBIN=pool_filter
while [[ $# -gt 0 ]]; do
    case "$1" in
        --merged) MERGED=1; shift ;;
        --tally) TALLY=1; shift ;;
        --complement) COMPL=1; shift ;;
        --require-sorted) REQSORT=1; shift ;;
        --pf-bin) [[ "${2:-}" =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "window_rows_step: bad --pf-bin ${2:-}" >&2; exit 2; }
                  PFBIN=$2; shift 2 ;;
        --omega|--alpha|--maxreg) common+=("$1" "$2"); shift 2 ;;
        --node-limit) nl=(--node-limit "$2"); shift 2 ;;
        --mu-window|--demand-bounds|--triple-prop|--triple-window|--quad-window|--struct-test|--struct-root|--struct-root-fast|--a-degrees|--relabel-asc|--a-degrees-future)
                  pfo+=("$1"); shift ;;
        --window) [[ "$2" =~ ^[0-9]+:[0-9]+:[0-9]+$ ]] || { echo "window_rows_step: bad --window $2" >&2; exit 2; }
                  windows+=("$2"); shift 2 ;;
        *) echo "window_rows_step: unknown option $1" >&2; exit 2 ;;
    esac
done
[[ ${#windows[@]} -gt 0 ]] || { echo "window_rows_step: need at least one --window" >&2; exit 2; }
tdir=$(dirname "$in"); MIN_FREE_MB=${MIN_FREE_MB:-1024}
for p in "$tdir" /; do
    free=$(df -Pm "$p" 2>/dev/null | awk 'NR==2 {print $4}')
    [[ -n "$free" && "$free" -ge "$MIN_FREE_MB" ]] || { echo "window_rows_step: only ${free:-?} MB free on $p (need $MIN_FREE_MB) -- refusing" >&2; exit 1; }
done
tmp=$(mktemp -d "$tdir/window_rows_step.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 143' TERM INT HUP
awk 'NF {print $1}' "$in" > "$tmp/in.g6"
n=$(wc -l < "$tmp/in.g6")
if [[ $REQSORT -eq 1 ]]; then
    bash "$DIR/check_sorted.sh" "$tmp/in.g6" > "$tmp/cs.out" 2>&1 \
        || { echo "window_rows_step: batch $in is not sorted (--require-sorted) -- refusing" >&2; cat "$tmp/cs.out" >&2; exit 1; }
fi
if [[ "$PFBIN" == auto ]]; then   # 2026-11-07: per host -- AVX2 build if the CPU has AVX2 and it is here, else SSE4.2, else pool_filter
    hasavx2=0; grep -qw avx2 /proc/cpuinfo 2>/dev/null && hasavx2=1
    sysctl -n machdep.cpu.leaf7_features 2>/dev/null | grep -qw AVX2 && hasavx2=1
    if [[ $hasavx2 -eq 1 && -x "$DIR/pool_filter_avx2" ]]; then PFBIN=pool_filter_avx2
    elif [[ -x "$DIR/pool_filter_sse42" ]]; then PFBIN=pool_filter_sse42; else PFBIN=pool_filter; fi
fi
[[ -x "$DIR/$PFBIN" ]] || { echo "window_rows_step: $DIR/$PFBIN missing" >&2; exit 1; }
CGARG=()
if [[ $COMPL -eq 1 && $MERGED -eq 1 ]]; then
    CGARG=(--complement-graph)   # 2026-11-07: the complement inside pool_filter (as complg; no nauty needed)
elif [[ $COMPL -eq 1 ]]; then
    CG=${NAUTY_COMPLG:-}; [[ -n "$CG" ]] || { [[ -x "$DIR/complg" ]] && CG=$DIR/complg; } || CG=$(command -v nauty-complg)
    [[ -n "$CG" ]] || { echo "window_rows_step: --complement: no complg found" >&2; exit 1; }
    "$CG" -q < "$tmp/in.g6" > "$tmp/inc.g6" 2> "$tmp/cg.err" || { echo "window_rows_step: complg failed" >&2; cat "$tmp/cg.err" >&2; exit 1; }
    [[ $(wc -l < "$tmp/inc.g6") -eq $n ]] || { echo "window_rows_step: complg output length differs" >&2; exit 1; }
    mv "$tmp/inc.g6" "$tmp/in.g6"
fi
# all windows in one pool_filter call (--windows: the pair table is built once per graph, 2026-10-07)
ws=$(IFS=,; echo "${windows[*]}")
if [[ $MERGED -eq 1 ]]; then   # rows inside pool_filter (no line for a graph without rows, as glue_mac --list-rows)
    "$DIR/$PFBIN" --compute-rows --prefix-reuse ${CGARG[@]+"${CGARG[@]}"} --windows "$ws" "${common[@]}" "${nl[@]}" "${pfo[@]}" < "$tmp/in.g6" > "$tmp/w.out" 2> "$tmp/w.err" \
        || { echo "window_rows_step: $PFBIN --compute-rows --windows $ws failed" >&2; cat "$tmp/w.err" >&2; exit 1; }
    [[ $(wc -l < "$tmp/w.out") -le $n ]] || { echo "window_rows_step: more output lines than graphs" >&2; exit 1; }
else
"$DIR/glue_mac" "${common[@]}" --list-rows "$tmp/in.g6" > "$tmp/rows.m" 2> "$tmp/rows.err" \
    || { echo "window_rows_step: glue_mac --list-rows failed" >&2; cat "$tmp/rows.err" >&2; exit 1; }
"$DIR/$PFBIN" --windows "$ws" "${common[@]}" "${nl[@]}" "${pfo[@]}" < "$tmp/rows.m" > "$tmp/w.out" 2> "$tmp/w.err" \
    || { echo "window_rows_step: pool_filter --windows $ws failed" >&2; cat "$tmp/w.err" >&2; exit 1; }
[[ $(wc -l < "$tmp/w.out") -eq $(wc -l < "$tmp/rows.m") ]] || { echo "window_rows_step: pool_filter output length differs" >&2; exit 1; }
fi
# "<g6> masks=N wT:LO:HI=R ... t=S" -> "<g6> rows=N wT:LO:HI=R ..."
sed -E 's/ masks=([0-9]+)/ rows=\1/; s/ t=[0-9.]+$//' "$tmp/w.out" > "$tmp/acc.txt"
{ awk -v T=$TALLY -v n=$n '{for (i = 3; i <= NF; i++) if ($i !~ /=PRUNE$/) {print; kept++; next}; pr++}
       END { if (T) printf "ROWSTALLY %d %d %d %d\n", n, n - NR, pr, kept }' "$tmp/acc.txt"; echo "DONE $n"; } > "$out.g6"
