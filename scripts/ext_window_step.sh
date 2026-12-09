#!/bin/bash
# ext_window_step.sh -- worker "binary" (2026-11-03; the user: the delta 2-5 step with the window inside extend_range_k_i):
# N = 18, minimum degree d, maximum degree <= H. Each batch holds order-n ge6_5_5 seeds (the stored order-11 catalogue);
# B = non-N(u) of a degree-d vertex u has order m = N - 1 - d and is reached by canonical one-vertex extensions.
#
#   ext_window_step.sh <k> <batch.g6> <out_base> --case d --target-order N --max-degree H --window-from F
#                      --omega W --alpha A [--node-limit X] [pool_filter window options for the last level]
#                      --ext-omega EW --ext-alpha EA [--ext-node-limit Y]
#                      --glue-pool FILE --glue-lo L --glue-hi H2 [--glue-aut-break]
#
# Steps: (1) this directory's `rangeki` (extend_range_k_i) from the seeds to order m at (EW, EA), canonical parent, with the
# window prune for case d inside it: --prune-depth0 --kappa-min d --kappa-cap d --kappa-prune-from F --window-prune d
# --window-order N --window-L N - d --window-hi H --window-prune-from F (+ --window-seeds when F <= n), node limit Y
# (default 1e6), --kappa-incremental-from <seed order> (each child's pair table from its parent's, only the forbidden sets
# through the new vertex rechecked: the same graphs, ~1.4x faster on the delta 4 sample, 2026-11-03). At order j the window is d : d - (m - j) : H (sound by the 2026-10-10 lemma: an induced subgraph of B
# missing m - j vertices), with mu caps and the colouring / demand bounds; F: the first order where it is applied (where it
# bites); kappa >= d is necessary for d compatible rows. (2) The order-m graphs left -> window_glue_step.sh (this directory's
# copy): rows, --window d:d:H with the given pool_filter options (e.g. V3), every graph not PRUNEd glued exactly to FILE.
# Writes <out_base>.g6:
#   "K <g6> wT:LO:HI=PASS|UNKNOWN"   one line per order-m graph glued (not " rows=": not a batch graph)
#   "C <g6>"                         one line per completion (glue_mac's frame)
#   "EXT <seeds> <order-m graphs left by the in-extension window>"
#   "GLUED <graphs glued> <completions>"
#   "DONE <graphs in the batch>"
# Checks: rangeki rc 0 and its DONE = the batch size; window_glue_step.sh rc 0 and its DONE = the order-m count. Any
# failure: non-zero exit, no DONE line. Temp files next to the batch file, with a free-space check.
# Test: tests/test_ext_window_step.sh.
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
[[ $# -ge 4 ]] || { echo "usage: $0 <k> <batch.g6> <out_base> --case d --target-order N --max-degree H --window-from F --omega W --alpha A --ext-omega EW --ext-alpha EA --glue-pool F --glue-lo L --glue-hi H2 ..." >&2; exit 2; }
k=$1 in=$2 out=$3; shift 3
[[ "$out.g6" -ef "$in" ]] && { echo "ext_window_step: output $out.g6 is the input file $in -- refusing" >&2; exit 2; }
common=() pfo=() nl=() wg=() d="" N="" H="" F="" ew="" ea="" enl=1000000
while [[ $# -gt 0 ]]; do
    case "$1" in
        --omega|--alpha) common+=("$1" "$2"); shift 2 ;;
        --node-limit) nl=(--node-limit "$2"); shift 2 ;;
        --mu-window|--demand-bounds|--triple-prop|--triple-window|--quad-window|--struct-test|--struct-root|--struct-root-fast|--a-degrees)
                  pfo+=("$1"); shift ;;
        --case) d=$2; shift 2 ;;
        --target-order) N=$2; shift 2 ;;
        --max-degree) H=$2; shift 2 ;;
        --window-from) F=$2; shift 2 ;;
        --ext-omega) ew=$2; shift 2 ;;
        --ext-alpha) ea=$2; shift 2 ;;
        --ext-node-limit) enl=$2; shift 2 ;;
        --glue-pool|--glue-lo|--glue-hi) wg+=("$1" "$2"); shift 2 ;;
        --glue-aut-break) wg+=("$1"); shift ;;
        *) echo "ext_window_step: unknown option $1" >&2; exit 2 ;;
    esac
done
for v in d N H F ew ea enl; do [[ "${!v}" =~ ^[0-9]+$ ]] || { echo "ext_window_step: need --case, --target-order, --max-degree, --window-from, --ext-omega, --ext-alpha (integers; got $v='${!v}')" >&2; exit 2; }; done
[[ ${#common[@]} -eq 4 ]] || { echo "ext_window_step: need --omega and --alpha" >&2; exit 2; }
for f in glue_mac pool_filter rangeki window_glue_step.sh; do [[ -x "$DIR/$f" ]] || { echo "ext_window_step: $DIR/$f missing" >&2; exit 2; }; done
tdir=$(dirname "$in"); MIN_FREE_MB=${MIN_FREE_MB:-1024}
for p in "$tdir" /; do
    free=$(df -Pm "$p" 2>/dev/null | awk 'NR==2 {print $4}')
    [[ -n "$free" && "$free" -ge "$MIN_FREE_MB" ]] || { echo "ext_window_step: only ${free:-?} MB free on $p (need $MIN_FREE_MB) -- refusing" >&2; exit 1; }
done
tmp=$(mktemp -d "$tdir/ext_window_step.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 143' TERM INT HUP
awk 'NF {print $1}' "$in" > "$tmp/in.g6"
n=$(( $(wc -l < "$tmp/in.g6") ))
[[ $(cut -c1 "$tmp/in.g6" | sort -u | wc -l) -le 1 ]] || { echo "ext_window_step: batch graphs of different orders" >&2; exit 1; }
nm=0
if [[ $n -gt 0 ]]; then
    s0=$(( $(head -c 1 "$tmp/in.g6" | od -An -tu1 | tr -d ' ') - 63 ))   # seed order
    m=$(( N - 1 - d ))
    [[ $m -gt $s0 ]] || { echo "ext_window_step: B order $m is not above the seed order $s0" >&2; exit 2; }
    seeds=(); [[ $F -le $s0 ]] && seeds=(--window-seeds)
    "$DIR/rangeki" "$k" "$tmp/in.g6" "$tmp/ext" --to $m --save-from $m --omega "$ew" --alpha "$ea" --skip-base-check --threads 1 \
        --prune-depth0 --kappa-min "$d" --kappa-cap "$d" --kappa-prune-from "$F" --window-prune "$d" --window-order "$N" \
        --window-L $(( N - d )) --window-hi "$H" --window-prune-from "$F" "${seeds[@]}" --window-node-limit "$enl" \
        --kappa-incremental-from "$s0" > "$tmp/ext.err" 2>&1 \
        || { echo "ext_window_step: rangeki failed" >&2; tail -3 "$tmp/ext.err" >&2; exit 1; }
    dn=$(awk '$1 == "DONE" {print $2}' "$tmp/ext.g6")
    [[ "$dn" == "$n" ]] || { echo "ext_window_step: rangeki DONE '$dn', expected $n" >&2; exit 1; }
    awk -v m=$m '$1 == m {print $2}' "$tmp/ext.g6" > "$tmp/b.g6"
    nm=$(( $(wc -l < "$tmp/b.g6") ))
fi
if [[ $nm -gt 0 ]]; then
    "$DIR/window_glue_step.sh" "$k" "$tmp/b.g6" "$tmp/bg" "${common[@]}" "${nl[@]}" "${pfo[@]}" --window "$d:$d:$H" "${wg[@]}" 2> "$tmp/bg.err" \
        || { echo "ext_window_step: window_glue_step.sh failed" >&2; tail -3 "$tmp/bg.err" >&2; exit 1; }
    [[ "$(tail -1 "$tmp/bg.g6")" == "DONE $nm" ]] || { echo "ext_window_step: window_glue_step.sh did not end 'DONE $nm'" >&2; exit 1; }
fi
{ if [[ $nm -gt 0 ]]; then
      awk '$1 == "C" || $1 == "GLUED" || $1 == "DONE" {next} { w = ""; for (i = 2; i <= NF; i++) if ($i ~ /^w[0-9:]+=/) w = $i; print "K", $1, w }' "$tmp/bg.g6"
      awk '$1 == "C"' "$tmp/bg.g6"
  fi
  echo "EXT $n $nm"
  if [[ $nm -gt 0 ]]; then grep '^GLUED ' "$tmp/bg.g6"; else echo "GLUED 0 0"; fi
  echo "DONE $n"; } > "$out.g6"
