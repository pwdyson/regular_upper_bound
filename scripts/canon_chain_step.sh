#!/bin/bash
# canon_chain_step.sh -- worker "binary" (2026-12-05, D14c; the user: "build it"): a catalogue chain by canonical parents.
#
#   canon_chain_step.sh <k> <batch> <out_base> --to T --omega W --alpha A [--max-k K] [--eg-bin auto|NAME]
#
# The batch holds pairwise non-isomorphic order-n parents (a slice of a complete catalogue). Each level n -> n+1:
#   extend_graphs K FILE OUT --max-k K --skip-base-check --no-complement-pruning   (every one-vertex extension; DPLL, not rangeki)
#   | check_clean --k K --max-k K --omega W --alpha A                              (the family's filter)
#   | canon_parent_filter                                                           (canonical parent + per-parent dedup)
# and the accepted children are the next level's parents, up to order T. The accepted graphs of each order are one per
# isomorphism class whose canonical parent is in the batch, so summed over a complete catalogue's batches the counts are
# the catalogue counts of orders n+1 .. T, each class once (no dedup across batches).
# Writes <out_base>.g6: the order-T accepted graphs (original labelling), then
#   "CHAINSUM from=<n> to=<T> parents=<p> c<n+1>=<count> ... c<T>=<count>" and "DONE <p>".
# k is the regularity size K (worker.py passes it first); --max-k defaults to k. Refuses (exit 1, no DONE) when a tool
# fails, a line is malformed, orders are mixed, check_clean's total differs from the extension count, or the batch
# directory or / is short of space. Tools from this script's directory (extend_graphs_avx2 if the CPU has AVX2, else
# extend_graphs_sse42, else extend_graphs; check_clean_sse42, else check_clean; canon_parent_filter). Temp files beside the batch, never /tmp.
# Test: tests/test_canon_chain.sh.
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
[[ $# -ge 3 ]] || { echo "usage: $0 <k> <batch> <out_base> --to T --omega W --alpha A [--max-k K]" >&2; exit 2; }
K=$1 in=$2 out=$3; shift 3
[[ "$K" =~ ^[0-9]+$ ]] || { echo "canon_chain_step: bad k $K" >&2; exit 2; }
[[ "$out.g6" -ef "$in" ]] && { echo "canon_chain_step: output $out.g6 is the input file -- refusing" >&2; exit 2; }
TO="" OM="" AL="" MK=$K EGBIN=auto CPF_OPTS=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --to|--omega|--alpha|--max-k) [[ "${2:-}" =~ ^[0-9]+$ ]] || { echo "canon_chain_step: bad $1 ${2:-}" >&2; exit 2; }
            case $1 in --to) TO=$2;; --omega) OM=$2;; --alpha) AL=$2;; --max-k) MK=$2;; esac; shift 2 ;;
        --eg-bin) [[ "${2:-}" =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "canon_chain_step: bad --eg-bin" >&2; exit 2; }; EGBIN=$2; shift 2 ;;
        --mutant-no-orbit|--mutant-no-dedup) CPF_OPTS+=("$1"); shift ;;   # tests only
        *) echo "canon_chain_step: unknown option $1" >&2; exit 2 ;;
    esac
done
[[ -n "$TO" && -n "$OM" && -n "$AL" ]] || { echo "canon_chain_step: --to, --omega, --alpha are required" >&2; exit 2; }
if [[ "$EGBIN" == auto ]]; then
    hasavx2=0; grep -qw avx2 /proc/cpuinfo 2>/dev/null && hasavx2=1
    if [[ $hasavx2 -eq 1 && -x "$DIR/extend_graphs_avx2" ]]; then EGBIN=extend_graphs_avx2
    elif [[ -x "$DIR/extend_graphs_sse42" ]]; then EGBIN=extend_graphs_sse42; else EGBIN=extend_graphs; fi
fi
CC=$DIR/check_clean_sse42; [[ -x "$CC" ]] || CC=$DIR/check_clean   # the fleet build (scalar, SSE4.2) if deployed
EG=$DIR/$EGBIN CPF=$DIR/canon_parent_filter
for b in "$EG" "$CC" "$CPF"; do [[ -x "$b" ]] || { echo "canon_chain_step: $b missing" >&2; exit 1; }; done
tdir=$(cd "$(dirname "$in")" && pwd); MIN_FREE_MB=${MIN_FREE_MB:-1024}
for p in "$tdir" /; do
    free=$(df -Pm "$p" 2>/dev/null | awk 'NR==2 {print $4}')
    [[ -n "$free" && "$free" -ge "$MIN_FREE_MB" ]] || { echo "canon_chain_step: only ${free:-?} MB free on $p (need $MIN_FREE_MB) -- refusing" >&2; exit 1; }
done
tmp=$(mktemp -d "$tdir/canon_chain_step.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 143' TERM INT HUP
awk 'NF' "$in" > "$tmp/l0.g6"
p=$(wc -l < "$tmp/l0.g6" | tr -d ' ')
# order of the parents (all equal; g6 orders < 63 are one byte: n = ord(c) - 63)
n=$(awk 'BEGIN{for (i = 63; i < 127; i++) o[sprintf("%c", i)] = i - 63}
         {c = o[substr($1, 1, 1)]; if (c == "" || c >= 63) {bad = 1; exit}; if (NR == 1) n = c; else if (c != n) {bad = 1; exit}}
         END {if (bad) exit 1; print n + 0}' "$tmp/l0.g6") || { echo "canon_chain_step: malformed or mixed-order parents" >&2; exit 1; }
[[ $p -eq 0 ]] && n=0
[[ $p -eq 0 || $TO -gt $n ]] || { echo "canon_chain_step: --to $TO is not above the parents' order $n" >&2; exit 1; }
sum="CHAINSUM from=$n to=$TO parents=$p"
cur=$tmp/l0.g6
for ((o = n + 1; p > 0 && o <= TO; o++)); do
    nx=$tmp/l$o.g6
    if [[ -s "$cur" ]]; then
        "$EG" "$K" "$cur" "$tmp/x.g6" --max-k "$MK" --skip-base-check --no-complement-pruning > "$tmp/eg.log" 2>&1 \
            || { echo "canon_chain_step: $EGBIN failed at order $o" >&2; tail -3 "$tmp/eg.log" >&2; exit 1; }
        [[ -e "$tmp/x.g6" ]] || : > "$tmp/x.g6"
        ne=$(wc -l < "$tmp/x.g6" | tr -d ' ')
        "$CC" "$tmp/x.g6" --k "$K" --max-k "$MK" --omega "$OM" --alpha "$AL" --threads 1 2> "$tmp/cc.err" \
            | "$CPF" ${CPF_OPTS[@]+"${CPF_OPTS[@]}"} > "$nx" 2> "$tmp/cpf.err"
        rc=("${PIPESTATUS[@]}")
        [[ ${rc[0]} -eq 0 && ${rc[1]} -eq 0 ]] || { echo "canon_chain_step: check_clean / canon_parent_filter failed at order $o (rc ${rc[*]})" >&2; cat "$tmp/cc.err" "$tmp/cpf.err" >&2; exit 1; }
        tot=$(grep -o 'total=[0-9]*' "$tmp/cc.err" | head -1 | cut -d= -f2)
        [[ "$tot" == "$ne" ]] || { echo "canon_chain_step: check_clean total ${tot:-?} != $ne extensions at order $o" >&2; exit 1; }
        grep -q '^canon_parent_filter: in=' "$tmp/cpf.err" || { echo "canon_chain_step: no canon_parent_filter summary at order $o" >&2; exit 1; }
        rm -f "$tmp/x.g6"
    else
        : > "$nx"
    fi
    sum="$sum c$o=$(wc -l < "$nx" | tr -d ' ')"
    rm -f "$cur"; cur=$nx
done
{ [[ $p -gt 0 ]] && cat "$cur"; echo "$sum"; echo "DONE $p"; } > "$out.g6.tmp" && mv "$out.g6.tmp" "$out.g6"
