#!/bin/bash
# extend_degree_filtered.sh -- one level of canonical-parent extension, streamed through a degree filter (2026-10-16).
#
#   extend_degree_filtered.sh --input PARENTS.g6 --to N --omega W --alpha A --min-degree M [--max-degree X] \
#                             --parts P --out DIR [--threads T] [--chunk C] [--mem-mb M] [--gap GLO GHI]
# --gap GLO GHI (2026-11-04): also drop children with a vertex degree in [GLO, GHI] (g6_degree_filter --gap); the
# hereditary condition below then concerns that degree set.
#
# Extends every graph of PARENTS (order N - 1) by one vertex with extend_range_k_i (--omega W --alpha A, canonical
# parents, --skip-base-check --no-masks) and keeps only the order-N children with every degree in [M, X] (X defaults to
# N - 1), via bin/g6_degree_filter. The children go through a named pipe, so only the kept ones reach the disk. The
# parents are split into P parts (line i to part i mod P), run in parallel, niced. extend_range_k_i holds its whole input
# in memory (~0.6 KB per order-11 parent), so each part runs its parents in sequential chunks of C (default 200,000), each
# extend process under ulimit -v M MB (default 2000); a chunk that hits the cap fails the run. Size P x M well under the
# free RAM (the coordinator host runs the fleet coordinator; 2026-10-16 an uncapped 6 x 7.9M-parent run filled its 15 GB). DIR/part_K.g6 holds part K's kept
# children, DIR/part_K.counts the extension and filter counts, and DIR/run_<ts>.log a timestamped log. Complete if the
# hereditary condition holds: every kept order-N graph must have every one-vertex deletion among the parents (e.g. the
# parents are all order-(N-1) graphs with minimum degree >= M - 1). Used for the (6,6) N = 20 Delta = 7 bound: parents =
# ge6_5_6_n11 with min degree >= 3, N = 12, M = 4 (the complements are the order-12 B with maximum degree <= 7).
# Test: tests/test_extend_degree_filtered.sh.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; GL="$(cd "$HERE/.." && pwd)"
IN="" TO="" OM="" AL="" MIN="" MAX="" PARTS=1 OUT="" THREADS=1 CHUNK=200000 MEM_MB=2000 GAP=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --input) IN=$2; shift 2 ;;
        --to) TO=$2; shift 2 ;;
        --omega) OM=$2; shift 2 ;;
        --alpha) AL=$2; shift 2 ;;
        --min-degree) MIN=$2; shift 2 ;;
        --max-degree) MAX=$2; shift 2 ;;
        --parts) PARTS=$2; shift 2 ;;
        --out) OUT=$2; shift 2 ;;
        --threads) THREADS=$2; shift 2 ;;
        --chunk) CHUNK=$2; shift 2 ;;
        --mem-mb) MEM_MB=$2; shift 2 ;;
        --gap) GAP=(--gap "$2" "$3"); shift 3 ;;
        *) echo "extend_degree_filtered: unknown option $1" >&2; exit 2 ;;
    esac
done
[[ -n "$IN" && -n "$TO" && -n "$OM" && -n "$AL" && -n "$MIN" && -n "$OUT" ]] || { echo "need --input --to --omega --alpha --min-degree --out" >&2; exit 2; }
[[ -z "$MAX" ]] && MAX=$((TO - 1))
EXT=${EXTEND_BIN:-$GL/bin/extend_range_k_i_omp}; FLT=${FILTER_BIN:-$GL/bin/g6_degree_filter}
[[ -x "$EXT" && -x "$FLT" ]] || { echo "missing $EXT or $FLT (make bin/extend_range_k_i_omp bin/g6_degree_filter)" >&2; exit 1; }
[[ -e "$OUT" ]] && { echo "$OUT exists; use a new directory" >&2; exit 1; }
# 2026-11-23: the input must have no K_W / I_A (it runs with --skip-base-check; a complemented catalogue fails here)
CHK=$(python3 -I "$HERE/check_input_omega_alpha.py" "$IN" "$OM" "$AL") \
    || { echo "extend_degree_filtered: input fails --omega $OM --alpha $AL: $CHK" >&2; exit 1; }
mkdir -p "$OUT"; LOG="$OUT/run_$(date +%Y%m%d_%H%M%S).log"
log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"; }
log "input $IN ($(wc -l < "$IN") parents), to $TO, --omega $OM --alpha $AL, degrees [$MIN, $MAX]${GAP[@]+ ${GAP[*]}}, $PARTS parts, $THREADS threads each, chunks of $CHUNK, cap $MEM_MB MB per process"
awk -v D="$OUT" -v P="$PARTS" '{print $1 > (D "/in_" (NR-1)%P)}' "$IN"
for ((k = 0; k < PARTS; k++)); do
    (
        [[ -s "$OUT/in_$k" ]] || { echo "extended 0 filtered_lines 0 kept 0 extend_rc 0 filter_rc 0 chunks 0" > "$OUT/part_$k.counts"; exit 0; }
        mkfifo "$OUT/fifo_$k.g6"; : > "$OUT/part_$k.g6"
        split -l "$CHUNK" -d -a 6 "$OUT/in_$k" "$OUT/in_${k}_c"
        ext=0 lines=0 kept=0 rc=0 frc=0 nch=0
        for c in "$OUT/in_${k}_c"*; do
            nch=$((nch + 1))
            "$FLT" "$MIN" "$MAX" --skip-field ${GAP[@]+"${GAP[@]}"} <"$OUT/fifo_$k.g6" >> "$OUT/part_$k.g6" 2> "$OUT/part_$k.filter" &
            fp=$!
            ( ulimit -v $((MEM_MB * 1024)); OMP_NUM_THREADS=$THREADS exec nice "$EXT" 6 "$c" "$OUT/fifo_$k" --omega "$OM" --alpha "$AL" \
                --to "$TO" --save-from "$TO" --skip-base-check --no-masks ) > "$OUT/part_$k.ext" 2>&1
            r=$?
            ( exec 3<> "$OUT/fifo_$k.g6" )    # unblock the filter if extend died before opening its output
            wait $fp; fr=$?
            [[ $r != 0 ]] && rc=$r; [[ $fr != 0 ]] && frc=$fr
            e=$(grep -o "size $TO: [0-9]*" "$OUT/part_$k.ext" | tail -1 | cut -d' ' -f3)
            kp=$(sed -n 's/.*kept \([0-9]*\).*/\1/p' "$OUT/part_$k.filter"); l=$(sed -n 's/.*lines \([0-9]*\) .*/\1/p' "$OUT/part_$k.filter")
            [[ "${e:-0}" != "${l:-0}" && $rc == 0 ]] && rc=99    # counts disagree
            ext=$((ext + ${e:-0})); lines=$((lines + ${l:-0})); kept=$((kept + ${kp:-0}))
            mv "$c" "$c.done"
            [[ $rc != 0 || $frc != 0 ]] && break
        done
        echo "extended $ext filtered_lines $lines kept $kept extend_rc $rc filter_rc $frc chunks $nch" > "$OUT/part_$k.counts"
    ) &
done
wait
tot_ext=0; tot_kept=0; bad=0
for ((k = 0; k < PARTS; k++)); do
    read -r _ e _ l _ kp _ rc _ frc _ nch < "$OUT/part_$k.counts" 2>/dev/null || { e=0; l=0; kp=0; rc=1; frc=1; nch=0; }
    [[ "$e" == "$l" && "$rc" == 0 && "$frc" == 0 ]] || bad=1
    log "part $k: extended $e, filter read $l, kept $kp, rc $rc/$frc, $nch chunks"
    tot_ext=$((tot_ext + e)); tot_kept=$((tot_kept + kp))
done
log "total: extended $tot_ext, kept $tot_kept$([[ $bad == 1 ]] && echo ', ERROR: a part failed or its counts disagree')"
echo "extended $tot_ext kept $tot_kept$([[ $bad == 1 ]] && echo ' ERROR')"
[[ $bad == 0 ]]
