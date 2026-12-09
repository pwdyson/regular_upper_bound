#!/bin/bash
# window_glue_step.sh -- worker "binary" (2026-10-29; the user: "get this ready for the fleet", N = 18 by maximum degree):
# window_rows_step.sh's rows + window test, then the glue of the survivors, in one batch, so every graph of the batch
# ends final (refuted, or its completions listed).
#
#   window_glue_step.sh <k> <batch.g6> <out_base> --omega W --alpha A [--maxreg M] [--node-limit N]
#                       [pool_filter window options] [--kappa-min K] --window T:LO:HI
#                       --glue-pool FILE --glue-lo L --glue-hi H [--glue-parents COVER] [--glue-aut-break]
#
# --window-log (2026-10-30; the user: tune the node limit from the run's own window-vs-glue trade-off): also write
# <out_base>.win (before <out_base>.g6): pool_filter's line for every graph (verdict, nodes= -- --show-nodes is implied --
# and t=), then "NODE_LIMIT <n>" and "GLUE_T <whole seconds> <graphs glued>".
#
# --glue-aut-break (2026-10-31): glue_mac --aut-break (one completion per Aut orbit of each glue-pool graph -- the same
# graphs up to isomorphism, fewer lines; N = 18 Delta 11: 6.2x fewer lines, 1.7x faster).
# --glue-parents COVER (2026-10-29): glue_mac --parents COVER (parent sharing over the glue pool; COVER from
# scripts/parent_cover.py for that exact pool file -- same completions, faster when the pool shares subgraphs).
#
# Steps: depth-0 rows of each batch graph (glue_mac --list-rows); the window test (one window); every graph the window
# does not PRUNE (PASS or UNKNOWN) is glued -- glue_mac --lo L --hi H with FILE (the fixed side, a file in this script's
# directory, deployed with it) as its A pool and the survivors' row lists as B lists. The glue is exact (no node
# limit), so UNKNOWN in the window does not leave a graph open.
# Writes <out_base>.g6:
#   "<g6> rows=N wT:LO:HI=PASS|UNKNOWN"     one line per graph glued (as window_rows_step.sh)
#   "C <g6>"                                one line per completion (glue_mac's output graph, in glue_mac's frame;
#                                           "COMPLETION <g6>" before 2026-10-30: the user, Delta 12 run.g6 2.3 GB, 95% of it
#                                           completion lines)
#   "GLUED <graphs glued> <completions>"
#   "DONE <graphs in the batch>"
# Checks: pool_filter's output has a line per row-list line; glue_mac exits 0 and its DONE pair count equals
# (graphs glued) x (pool size). Any failure: non-zero exit, no DONE line (worker.py refuses the batch, the coordinator
# reassigns it). Temp files next to the batch file, with a free-space check (as window_rows_step.sh).
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
[[ $# -ge 4 ]] || { echo "usage: $0 <k> <batch.g6> <out_base> --omega W --alpha A --window T:LO:HI --glue-pool F --glue-lo L --glue-hi H ..." >&2; exit 2; }
k=$1 in=$2 out=$3; shift 3
# 2026-10-29: <out_base>.g6 must not be the batch file (a test once overwrote its own input this way)
[[ "$out.g6" -ef "$in" ]] && { echo "window_glue_step: output $out.g6 is the input file $in -- refusing" >&2; exit 2; }
common=() windows=() nl=() pfo=() gpool="" glo="" ghi="" gpar="" gab=0 wlog=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --omega|--alpha|--maxreg) common+=("$1" "$2"); shift 2 ;;
        --node-limit) nl=(--node-limit "$2"); shift 2 ;;
        --mu-window|--demand-bounds|--triple-prop|--triple-window|--quad-window|--struct-test|--struct-root|--struct-root-fast|--a-degrees|--show-nodes)
                  pfo+=("$1"); shift ;;
        --kappa-min) [[ "$2" =~ ^[0-9]+$ ]] || { echo "window_glue_step: bad --kappa-min $2" >&2; exit 2; }
                  pfo+=("$1" "$2"); shift 2 ;;   # pool_filter --kappa-min (2026-10-30, N = 18 Delta 13: kappa' >= 4)
        --window) [[ "$2" =~ ^[0-9]+:[0-9]+:[0-9]+$ ]] || { echo "window_glue_step: bad --window $2" >&2; exit 2; }
                  windows+=("$2"); shift 2 ;;
        --glue-pool) gpool=$2; shift 2 ;;
        --glue-lo) glo=$2; shift 2 ;;
        --glue-hi) ghi=$2; shift 2 ;;
        --glue-parents) gpar=$2; shift 2 ;;
        --glue-aut-break) gab=1; shift ;;
        --window-log) wlog=1; shift ;;
        *) echo "window_glue_step: unknown option $1" >&2; exit 2 ;;
    esac
done
[[ ${#windows[@]} -eq 1 ]] || { echo "window_glue_step: need exactly one --window" >&2; exit 2; }
[[ -n "$gpool" && "$glo" =~ ^[0-9]+$ && "$ghi" =~ ^[0-9]+$ ]] || { echo "window_glue_step: need --glue-pool, --glue-lo, --glue-hi" >&2; exit 2; }
case "$gpool" in /*) pool=$gpool ;; *) pool=$DIR/$gpool ;; esac
[[ -s "$pool" ]] || { echo "window_glue_step: no glue pool $pool" >&2; exit 2; }
[[ $wlog -eq 1 ]] && pfo+=(--show-nodes)
par=()
if [[ -n "$gpar" ]]; then
    case "$gpar" in /*) cov=$gpar ;; *) cov=$DIR/$gpar ;; esac
    [[ -s "$cov" ]] || { echo "window_glue_step: no parents file $cov" >&2; exit 2; }
    par=(--parents "$cov")
fi
[[ $gab -eq 1 ]] && par+=(--aut-break)
tdir=$(dirname "$in"); MIN_FREE_MB=${MIN_FREE_MB:-1024}
for p in "$tdir" /; do
    free=$(df -Pm "$p" 2>/dev/null | awk 'NR==2 {print $4}')
    [[ -n "$free" && "$free" -ge "$MIN_FREE_MB" ]] || { echo "window_glue_step: only ${free:-?} MB free on $p (need $MIN_FREE_MB) -- refusing" >&2; exit 1; }
done
tmp=$(mktemp -d "$tdir/window_glue_step.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 143' TERM INT HUP
awk 'NF {print $1}' "$in" > "$tmp/in.g6"
n=$(( $(wc -l < "$tmp/in.g6") ))   # $(( )): BSD wc pads with spaces (macOS: "DONE      5" would not match)
"$DIR/glue_mac" ${common[@]+"${common[@]}"} --list-rows "$tmp/in.g6" > "$tmp/rows.m" 2> "$tmp/rows.err" \
    || { echo "window_glue_step: glue_mac --list-rows failed" >&2; cat "$tmp/rows.err" >&2; exit 1; }
"$DIR/pool_filter" --windows "${windows[0]}" ${common[@]+"${common[@]}"} ${nl[@]+"${nl[@]}"} ${pfo[@]+"${pfo[@]}"} < "$tmp/rows.m" > "$tmp/w.out" 2> "$tmp/w.err" \
    || { echo "window_glue_step: pool_filter failed" >&2; cat "$tmp/w.err" >&2; exit 1; }
[[ $(wc -l < "$tmp/w.out") -eq $(wc -l < "$tmp/rows.m") ]] || { echo "window_glue_step: pool_filter output length differs" >&2; exit 1; }
# survivors (not PRUNE) and their row lists, matched by line (pool_filter writes one line per input line, in order)
paste -d'\t' "$tmp/w.out" "$tmp/rows.m" | awk -F'\t' '$1 !~ /=PRUNE/ {
        split($1, v, " "); split($2, r, " "); if (v[1] != r[1]) { exit 3 }
        print $2 > "'"$tmp"'/keep.m"; print $1 > "'"$tmp"'/keep.w" }' || { echo "window_glue_step: verdict / row lines out of step" >&2; exit 1; }
touch "$tmp/keep.m" "$tmp/keep.w"
kept=$(( $(wc -l < "$tmp/keep.m") )); np=$(grep -c . "$pool"); comps=0
: > "$tmp/glue.out"; g0=$SECONDS
if [[ $kept -gt 0 ]]; then
    "$DIR/glue_mac" ${common[@]+"${common[@]}"} --lo "$glo" --hi "$ghi" ${par[@]+"${par[@]}"} "$pool" "$tmp/keep.m" > "$tmp/glue.out" 2> "$tmp/glue.err" \
        || { echo "window_glue_step: glue_mac failed" >&2; tail -3 "$tmp/glue.err" >&2; exit 1; }
    pairs=$(awk '$1 == "DONE" {print $2}' "$tmp/glue.out")
    [[ "$pairs" == $((kept * np)) ]] || { echo "window_glue_step: glue_mac DONE '$pairs', expected $kept x $np" >&2; exit 1; }
    comps=$(grep -cvE '^(COUNT|DONE)' "$tmp/glue.out")
fi
if [[ $wlog -eq 1 ]]; then
    { cat "$tmp/w.out"; echo "NODE_LIMIT ${nl[1]:-default}"; echo "GLUE_T $((SECONDS - g0)) $kept"; } > "$out.win"
fi
{ sed -E 's/ masks=([0-9]+)/ rows=\1/; s/ t=[0-9.]+$//' "$tmp/keep.w"
  grep -vE '^(COUNT|DONE)' "$tmp/glue.out" | awk '{print "C", $1}'
  echo "GLUED $kept $comps"; echo "DONE $n"; } > "$out.g6"
