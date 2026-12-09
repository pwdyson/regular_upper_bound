#!/bin/bash
# closure_step.sh -- worker "binary" (2026-12-07; the user: "make this run ready for the fleet"): closure of a complete list
# under delete-a-vertex and re-extend (TODO "Closure of Rge6(18)"; McKay-Radziszowski's check).
#
#   closure_step.sh <k> <batch> <out_base> --omega W --alpha A --list LIST [--ext-bin auto|NAME]
#
# The batch is a slice of LIST (one order n, canonical g6 = labelg's form, LC_ALL=C sorted). The step:
#   1. every one-vertex deletion of every batch graph (g6_deletions.py), labelg, sort -u: the distinct order-(n-1) graphs H
#      (duplicates removed within the batch only);
#   2. every one-vertex extension of every H in the family: rangeki <k> H ext --to n --omega W --alpha A
#      --skip-canonical-parent --no-min-degree-filter --threads 1 (the 2026-12-06 timing sample's command);
#   3. the order-n children, labelg, sort -u, looked up in LIST (comm -23): any child not in LIST is printed;
#   4. self-check: every batch graph must be among the children (it is a child of each of its deletions); any that is not
#      is printed too (a wrong labelg or rangeki on the host shows up here at once).
# Writes <out_base>.g6:
#   "MISSING <g6>"   a child not in LIST (the closure fails: LIST is incomplete) -- expected none
#   "NOTREGEN <g6>"  a batch graph not among the children (the step is broken on this host) -- expected none
#   "CLOSUM n=<n> graphs=<p> del_raw=<..> del=<..> children_raw=<..> children=<..> missing=<..> notregen=<..>"
#   "DONE <p>"
# Refuses (exit 1, no DONE) when a tool fails or is missing, a line is malformed, orders are mixed, rangeki's size-n count
# differs from the lines it wrote, LIST is missing, or the batch directory or / is short of space. Tools from this script's
# directory: rangeki_avx2 if the CPU has AVX2, else rangeki_sse42 (--ext-bin NAME forces one); labelg (the deployed nauty
# build) else LABELG_BIN; g6_deletions.py. LIST: a path, or a name in this script's directory. Temp files beside the batch,
# never /tmp. Test: tests/test_closure_step.sh.
set -u
export LC_ALL=C
DIR="$(cd "$(dirname "$0")" && pwd)"
[[ $# -ge 3 ]] || { echo "usage: $0 <k> <batch> <out_base> --omega W --alpha A --list LIST [--ext-bin auto|NAME]" >&2; exit 2; }
K=$1 in=$2 out=$3; shift 3
[[ "$K" =~ ^[0-9]+$ ]] || { echo "closure_step: bad k $K" >&2; exit 2; }
[[ "$out.g6" -ef "$in" ]] && { echo "closure_step: output $out.g6 is the input file -- refusing" >&2; exit 2; }
OM="" AL="" LIST="" EXTBIN=auto
while [[ $# -gt 0 ]]; do
    case "$1" in
        --omega|--alpha) [[ "${2:-}" =~ ^[0-9]+$ ]] || { echo "closure_step: bad $1 ${2:-}" >&2; exit 2; }
            case $1 in --omega) OM=$2;; --alpha) AL=$2;; esac; shift 2 ;;
        --list) [[ -n "${2:-}" ]] || { echo "closure_step: bad --list" >&2; exit 2; }; LIST=$2; shift 2 ;;
        --ext-bin) [[ "${2:-}" =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "closure_step: bad --ext-bin" >&2; exit 2; }; EXTBIN=$2; shift 2 ;;
        *) echo "closure_step: unknown option $1" >&2; exit 2 ;;
    esac
done
[[ -n "$OM" && -n "$AL" && -n "$LIST" ]] || { echo "closure_step: --omega, --alpha, --list are required" >&2; exit 2; }
[[ "$LIST" == */* ]] || LIST=$DIR/$LIST
[[ -s "$LIST" ]] || { echo "closure_step: list $LIST missing on $(hostname)" >&2; exit 1; }
if [[ "$EXTBIN" == auto ]]; then
    if grep -qw avx2 /proc/cpuinfo 2>/dev/null && [[ -x "$DIR/rangeki_avx2" ]]; then EXTBIN=rangeki_avx2; else EXTBIN=rangeki_sse42; fi
fi
EXT=$DIR/$EXTBIN; LG=$DIR/labelg; [[ -x "$LG" ]] || LG=${LABELG_BIN:-}; DEL=$DIR/g6_deletions.py
for b in "$EXT" "$LG"; do [[ -n "$b" && -x "$b" ]] || { echo "closure_step: ${b:-labelg} missing on $(hostname)" >&2; exit 1; }; done
[[ -s "$DEL" ]] || { echo "closure_step: $DEL missing" >&2; exit 1; }
command -v python3 > /dev/null || { echo "closure_step: no python3 on $(hostname)" >&2; exit 1; }
tdir=$(cd "$(dirname "$in")" && pwd); MIN_FREE_MB=${MIN_FREE_MB:-2048}
for p in "$tdir" /; do
    free=$(df -Pm "$p" 2>/dev/null | awk 'NR==2 {print $4}')
    [[ -n "$free" && "$free" -ge "$MIN_FREE_MB" ]] || { echo "closure_step: only ${free:-?} MB free on $p (need $MIN_FREE_MB) -- refusing" >&2; exit 1; }
done
tmp=$(mktemp -d "$tdir/closure_step.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 143' TERM INT HUP
SORT="sort -S 128M -T $tmp"   # 128M: up to 20 steps may share one host; larger batches spill to $tmp
awk 'NF {print $1}' "$in" > "$tmp/b.g6"
p=$(wc -l < "$tmp/b.g6" | tr -d ' ')
if [[ $p -eq 0 ]]; then { echo "CLOSUM n=0 graphs=0 del_raw=0 del=0 children_raw=0 children=0 missing=0 notregen=0"; echo "DONE 0"; } > "$out.g6"; exit 0; fi
n=$(awk 'BEGIN{for (i = 63; i < 127; i++) o[sprintf("%c", i)] = i - 63}
         {c = o[substr($1, 1, 1)]; if (c == "" || c >= 63) {bad = 1; exit}; if (NR == 1) n = c; else if (c != n) {bad = 1; exit}}
         END {if (bad) exit 1; print n + 0}' "$tmp/b.g6") || { echo "closure_step: malformed or mixed-order batch" >&2; exit 1; }
[[ $n -ge 2 ]] || { echo "closure_step: order $n too small" >&2; exit 1; }
# 1. deletions
python3 -I "$DEL" --g6-only < "$tmp/b.g6" > "$tmp/d.raw" || { echo "closure_step: g6_deletions.py failed" >&2; exit 1; }
draw=$(wc -l < "$tmp/d.raw" | tr -d ' ')
[[ $draw -eq $((p * n)) ]] || { echo "closure_step: $draw deletions, expected $((p * n))" >&2; exit 1; }
"$LG" -q < "$tmp/d.raw" 2> "$tmp/lg1.err" | $SORT -u > "$tmp/h.g6"
rc=("${PIPESTATUS[@]}"); [[ ${rc[0]} -eq 0 && ${rc[1]} -eq 0 ]] || { echo "closure_step: labelg / sort failed on the deletions (rc ${rc[*]})" >&2; cat "$tmp/lg1.err" >&2; exit 1; }
rm -f "$tmp/d.raw"; nd=$(wc -l < "$tmp/h.g6" | tr -d ' ')
# 2. extensions
( cd "$tmp" && "$EXT" "$K" h.g6 ext --to "$n" --omega "$OM" --alpha "$AL" --skip-canonical-parent --no-min-degree-filter \
      --threads 1 > ext.out 2> ext.err ) || { echo "closure_step: $EXTBIN failed (rc $?)" >&2; tail -3 "$tmp/ext.err" >&2; exit 1; }
[[ -e "$tmp/ext.g6" ]] || : > "$tmp/ext.g6"
awk -v n=$n '$1 == n {print $2}' "$tmp/ext.g6" > "$tmp/c.raw"
craw=$(wc -l < "$tmp/c.raw" | tr -d ' ')
want=$(awk -v n=$n '$1 == "size" && $2 == n":" {print $3}' "$tmp/ext.err" | tail -1)
[[ "${want:-0}" == "$craw" ]] || { echo "closure_step: $EXTBIN reports ${want:-0} order-$n graphs, wrote $craw" >&2; exit 1; }
rm -f "$tmp/ext.g6"
"$LG" -q < "$tmp/c.raw" 2> "$tmp/lg2.err" | $SORT -u > "$tmp/c.can"
rc=("${PIPESTATUS[@]}"); [[ ${rc[0]} -eq 0 && ${rc[1]} -eq 0 ]] || { echo "closure_step: labelg / sort failed on the children (rc ${rc[*]})" >&2; cat "$tmp/lg2.err" >&2; exit 1; }
rm -f "$tmp/c.raw"; nc=$(wc -l < "$tmp/c.can" | tr -d ' ')
# 3. lookup, 4. self-check
comm --check-order -23 "$tmp/c.can" "$LIST" > "$tmp/miss.g6" || { echo "closure_step: comm failed (list unsorted?)" >&2; exit 1; }
$SORT -u "$tmp/b.g6" | comm -23 - "$tmp/c.can" > "$tmp/notregen.g6" || { echo "closure_step: comm failed (batch)" >&2; exit 1; }
nm=$(wc -l < "$tmp/miss.g6" | tr -d ' '); nr=$(wc -l < "$tmp/notregen.g6" | tr -d ' ')
{ sed 's/^/MISSING /' "$tmp/miss.g6"; sed 's/^/NOTREGEN /' "$tmp/notregen.g6"
  echo "CLOSUM n=$n graphs=$p del_raw=$draw del=$nd children_raw=$craw children=$nc missing=$nm notregen=$nr"
  echo "DONE $p"; } > "$out.g6.tmp" && mv "$out.g6.tmp" "$out.g6"
