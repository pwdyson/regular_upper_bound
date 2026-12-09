#!/bin/bash
# parent_route_step.sh -- worker "binary" (2026-11-02; the user: build the delta 5 parent-route step for the fleet,
# plans/N18.md details d2-6): the B side is one order above the stored catalogue, so each batch holds PARENTS P (order
# n) and the step tests their children B = P + one vertex (order n + 1) without the order-(n+1) catalogue.
#
#   parent_route_step.sh <k> <batch.g6> <out_base> --omega W --alpha A [--node-limit N] [pool_filter window options]
#                        --parent-window T:LO:HI --window T:LO:HI --ext-omega EW --ext-alpha EA
#                        --glue-pool FILE --glue-lo L --glue-hi H [--glue-aut-break]
#   2026-11-12 (eq N = 27 degree 14 B side, plans/eq56_order28.md d14): --maxreg M (eq rules: glue_mac / pool_filter of the parent
#   window and of the children), --ext-max-k K (rangeki --max-k K for the extension); without --glue-pool the children get the
#   window only (window_rows_step.sh, deployed alongside, on the children sorted; --merged, --pf-bin X, --require-sorted passed to it):
#   K lines are the kept children, "GLUED 0 0".
#
# Steps: (1) depth-0 rows of each P (glue_mac --list-rows) and the parent window (pool_filter, one window; with the
# 2026-10-10 lemma, a child passing T:LO:HI has every one-vertex deletion passing T:(LO-1):HI, so a P the parent window
# PRUNEs has no child that passes); (2) the kept P (PASS or UNKNOWN) extended by one vertex with this directory's
# `rangeki` (extend_range_k_i: k, --omega EW --alpha EA, --to n+1, canonical parent -- each child is written only from its
# canonical parent, so over a complete, complement-closed order-n catalogue every order-(n+1) graph is generated exactly
# once, and its canonical parent is kept whenever it passes); (3) the children through window_glue_step.sh (this
# directory's copy: rows, --window, every child not PRUNEd glued exactly to FILE with --glue-lo / --glue-hi).
# Writes <out_base>.g6:
#   "<P g6> rows=N wT:LO:HI=PASS|UNKNOWN"   one line per kept P (the parent window's verdict; P is a batch graph)
#   "K <child g6> wT:LO:HI=PASS|UNKNOWN"   one line per child glued (not " rows=": the child is not a batch graph)
#   "C <g6>"                               one line per completion (glue_mac's frame, as window_glue_step.sh)
#   "EXT <kept P> <children>"
#   "GLUED <children glued> <completions>"
#   "DONE <graphs in the batch>"
# Checks: rangeki's DONE count = kept P; window_glue_step.sh's DONE = children and rc 0. Any failure: non-zero exit, no
# DONE line (worker.py refuses the batch). Temp files next to the batch file, with a free-space check. Test:
# tests/test_parent_route_step.sh.
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
[[ $# -ge 4 ]] || { echo "usage: $0 <k> <batch.g6> <out_base> --omega W --alpha A --parent-window T:LO:HI --window T:LO:HI --ext-omega EW --ext-alpha EA --glue-pool F --glue-lo L --glue-hi H ..." >&2; exit 2; }
k=$1 in=$2 out=$3; shift 3
[[ "$out.g6" -ef "$in" ]] && { echo "parent_route_step: output $out.g6 is the input file $in -- refusing" >&2; exit 2; }
common=() pfo=() nl=() wg=() pwin="" win="" ew="" ea="" mr=() emk=() cst=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --omega|--alpha) common+=("$1" "$2"); shift 2 ;;
        --maxreg) mr=(--maxreg "$2"); shift 2 ;;                 # 2026-11-12: eq rules (parent window, children)
        --ext-max-k) emk=(--max-k "$2"); shift 2 ;;              # 2026-11-12: eq rules for the extension (rangeki --max-k)
        --merged|--require-sorted) cst+=("$1"); shift ;;        # 2026-11-12: children step without glue only
        --pf-bin) cst+=(--pf-bin "$2"); shift 2 ;;
        --node-limit) nl=(--node-limit "$2"); shift 2 ;;
        --mu-window|--demand-bounds|--triple-prop|--triple-window|--quad-window|--struct-test|--struct-root|--struct-root-fast|--a-degrees)
                  pfo+=("$1"); shift ;;
        --parent-window) pwin=$2; shift 2 ;;
        --window) win=$2; shift 2 ;;
        --ext-omega) ew=$2; shift 2 ;;
        --ext-alpha) ea=$2; shift 2 ;;
        --glue-pool|--glue-lo|--glue-hi) wg+=("$1" "$2"); shift 2 ;;
        --glue-aut-break) wg+=("$1"); shift ;;
        *) echo "parent_route_step: unknown option $1" >&2; exit 2 ;;
    esac
done
for w in "$pwin" "$win"; do [[ "$w" =~ ^[0-9]+:[0-9]+:[0-9]+$ ]] || { echo "parent_route_step: need --parent-window and --window T:LO:HI (got '$w')" >&2; exit 2; }; done
[[ "$ew" =~ ^[0-9]+$ && "$ea" =~ ^[0-9]+$ ]] || { echo "parent_route_step: need --ext-omega and --ext-alpha" >&2; exit 2; }
[[ ${#common[@]} -eq 4 ]] || { echo "parent_route_step: need --omega and --alpha" >&2; exit 2; }
CSTEP=window_glue_step.sh; [[ ${#wg[@]} -eq 0 ]] && CSTEP=window_rows_step.sh   # 2026-11-12: no --glue-pool = window only
[[ ${#wg[@]} -gt 0 && ${#cst[@]} -gt 0 ]] && { echo "parent_route_step: --merged / --pf-bin / --require-sorted only without --glue-pool" >&2; exit 2; }
for f in glue_mac pool_filter rangeki $CSTEP; do [[ -x "$DIR/$f" ]] || { echo "parent_route_step: $DIR/$f missing" >&2; exit 2; }; done
tdir=$(dirname "$in"); MIN_FREE_MB=${MIN_FREE_MB:-1024}
for p in "$tdir" /; do
    free=$(df -Pm "$p" 2>/dev/null | awk 'NR==2 {print $4}')
    [[ -n "$free" && "$free" -ge "$MIN_FREE_MB" ]] || { echo "parent_route_step: only ${free:-?} MB free on $p (need $MIN_FREE_MB) -- refusing" >&2; exit 1; }
done
tmp=$(mktemp -d "$tdir/parent_route_step.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 143' TERM INT HUP
awk 'NF {print $1}' "$in" > "$tmp/in.g6"
n=$(( $(wc -l < "$tmp/in.g6") ))
[[ $(cut -c1 "$tmp/in.g6" | sort -u | wc -l) -le 1 ]] || { echo "parent_route_step: batch graphs of different orders" >&2; exit 1; }
# (1) parent window
"$DIR/glue_mac" "${common[@]}" "${mr[@]}" --list-rows "$tmp/in.g6" > "$tmp/rows.m" 2> "$tmp/rows.err" \
    || { echo "parent_route_step: glue_mac --list-rows failed" >&2; cat "$tmp/rows.err" >&2; exit 1; }
"$DIR/pool_filter" --windows "$pwin" "${common[@]}" "${mr[@]}" "${nl[@]}" "${pfo[@]}" < "$tmp/rows.m" > "$tmp/w.out" 2> "$tmp/w.err" \
    || { echo "parent_route_step: pool_filter failed" >&2; cat "$tmp/w.err" >&2; exit 1; }
[[ $(( $(wc -l < "$tmp/w.out") )) -eq $(( $(wc -l < "$tmp/rows.m") )) ]] || { echo "parent_route_step: pool_filter output length differs" >&2; exit 1; }
awk '$0 !~ /=PRUNE/' "$tmp/w.out" > "$tmp/keep.w"
awk '{print $1}' "$tmp/keep.w" > "$tmp/keep.g6"
kept=$(( $(wc -l < "$tmp/keep.g6") )); nch=0
: > "$tmp/c.g6"
# (2) children of the kept P
if [[ $kept -gt 0 ]]; then
    m=$(head -c 1 "$tmp/keep.g6" | od -An -tu1 | tr -d ' '); m=$(( m - 63 + 1 ))   # order of P (g6 first byte) + 1
    "$DIR/rangeki" "$k" "$tmp/keep.g6" "$tmp/ext" --to $m --save-from $m --omega "$ew" --alpha "$ea" "${emk[@]}" --skip-base-check --threads 1 > "$tmp/ext.err" 2>&1 \
        || { echo "parent_route_step: rangeki failed" >&2; tail -3 "$tmp/ext.err" >&2; exit 1; }
    d=$(awk '$1 == "DONE" {print $2}' "$tmp/ext.g6")
    [[ "$d" == "$kept" ]] || { echo "parent_route_step: rangeki DONE '$d', expected $kept" >&2; exit 1; }
    awk -v m=$m '$1 == m {print $2}' "$tmp/ext.g6" > "$tmp/c.g6"
    nch=$(( $(wc -l < "$tmp/c.g6") ))
fi
# (3) the children: window + glue (window_glue_step.sh), or, without --glue-pool, the window only (window_rows_step.sh on the
# children sorted, so --merged's prefix reuse applies; the kept children are listed as K lines, nothing glued)
if [[ $nch -gt 0 ]]; then
    if [[ ${#wg[@]} -gt 0 ]]; then
        "$DIR/window_glue_step.sh" "$k" "$tmp/c.g6" "$tmp/cg" "${common[@]}" "${mr[@]}" "${nl[@]}" "${pfo[@]}" --window "$win" "${wg[@]}" 2> "$tmp/cg.err" \
            || { echo "parent_route_step: window_glue_step.sh failed" >&2; tail -3 "$tmp/cg.err" >&2; exit 1; }
    else
        LC_ALL=C sort -u -o "$tmp/c.g6" "$tmp/c.g6"
        [[ $(( $(wc -l < "$tmp/c.g6") )) -eq $nch ]] || { echo "parent_route_step: children not distinct (canonical-parent extension)" >&2; exit 1; }
        "$DIR/window_rows_step.sh" "$k" "$tmp/c.g6" "$tmp/cg" "${common[@]}" "${mr[@]}" "${nl[@]}" "${pfo[@]}" "${cst[@]}" --window "$win" 2> "$tmp/cg.err" \
            || { echo "parent_route_step: window_rows_step.sh failed" >&2; tail -3 "$tmp/cg.err" >&2; exit 1; }
    fi
    [[ "$(tail -1 "$tmp/cg.g6")" == "DONE $nch" ]] || { echo "parent_route_step: $CSTEP did not end 'DONE $nch'" >&2; exit 1; }
fi
{ sed -E 's/ masks=([0-9]+)/ rows=\1/; s/ t=[0-9.]+$//' "$tmp/keep.w"
  if [[ $nch -gt 0 ]]; then
      awk '$1 == "C" || $1 == "GLUED" || $1 == "DONE" {next} { w = ""; for (i = 2; i <= NF; i++) if ($i ~ /^w[0-9:]+=/) w = $i; print "K", $1, w }' "$tmp/cg.g6"
      awk '$1 == "C"' "$tmp/cg.g6"
  fi
  echo "EXT $kept $nch"
  if [[ $nch -gt 0 && ${#wg[@]} -gt 0 ]]; then grep '^GLUED ' "$tmp/cg.g6"; else echo "GLUED 0 0"; fi
  echo "DONE $n"; } > "$out.g6"
