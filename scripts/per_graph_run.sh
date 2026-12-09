#!/bin/bash
# per_graph_run.sh (2026-10-29, process item 3b) -- run a command once per graph of a g6 file, JOBS at a time, safely.
#
# Usage: per_graph_run.sh --input IN.g6 --cmd CMD --outdir DIR [--jobs J] [--mem-kb K] [--order N]
#            [--control FILE --control-expect REGEX]
#   CMD is an executable run as:  CMD <graph file> <output file>   (stderr goes to <output file>.err)
#   Each graph is written to DIR/<i>.g6 (i = its line number, from 1) by this script; only line numbers pass through
#   xargs, never g6 strings (xargs strips '\', a g6 character: JOURNAL 2026-10-29).
# Checks, any failure exits 1 with the reason:
#   before: IN exists; every line's first field is a valid g6 (order 1-62, length 1 + ceil(n(n-1)/12), characters
#           63-126); no repeated graph; DIR does not already hold results;
#   after:  every DIR/<i>.g6 equals line i of IN; one DIR/<i>.rc per graph; every rc is 0.
# Output: DIR/all.out = the per-graph outputs concatenated in input order; a summary line on stdout.
# --order N: every input graph must have order N.
# --control FILE --control-expect REGEX (positive control, process item 5): before the input, CMD runs on each graph of
#   FILE (in DIR/control/); every one must exit 0 and its output must match REGEX (grep -E), else STOP -- e.g. known
#   witnesses' splits that must PASS.
# --mem-kb: ulimit -v per graph (Linux; ignored where ulimit -v is unsupported, e.g. macOS).
# bash 3 / BSD tools only (runs on macOS too).
set -u
IN="" CMD="" DIR="" JOBS=4 MEM="" ORDER="" CTL="" CTLX=""
while [ $# -gt 0 ]; do
    case "$1" in
        --input) IN=$2; shift 2 ;; --cmd) CMD=$2; shift 2 ;; --outdir) DIR=$2; shift 2 ;;
        --jobs) JOBS=$2; shift 2 ;; --mem-kb) MEM=$2; shift 2 ;; --order) ORDER=$2; shift 2 ;;
        --control) CTL=$2; shift 2 ;; --control-expect) CTLX=$2; shift 2 ;;
        --one) shift; break ;;                               # internal: one graph (called through xargs)
        *) echo "per_graph_run: unknown option $1" >&2; exit 1 ;;
    esac
done
if [ "${1:-}" != "" ] && [ -n "$DIR" ] && [ -n "$CMD" ]; then   # --one mode: $1 = line number
    i=$1
    [ -n "$MEM" ] && ulimit -v "$MEM" 2>/dev/null
    "$CMD" "$DIR/$i.g6" "$DIR/$i.out" 2> "$DIR/$i.out.err"; echo $? > "$DIR/$i.rc"
    exit 0
fi
fail() { echo "per_graph_run: STOP: $*" >&2; exit 1; }
[ -s "$IN" ] || fail "no input file '$IN'"
[ -x "$CMD" ] || fail "command '$CMD' is not an executable file"
[ -n "$DIR" ] || fail "no --outdir"
case "$JOBS" in ''|*[!0-9]*) fail "--jobs must be a positive integer" ;; esac
[ -e "$DIR" ] && [ -n "$(ls -A "$DIR" 2>/dev/null)" ] && fail "$DIR is not empty (results of an earlier run?)"
mkdir -p "$DIR" || fail "cannot create $DIR"
# g6 validity of every line's first field (awk: order from the first character, expected length, character range)
bad=$(awk -f "$(dirname "$0")/g6_validate.awk" "$IN")
[ -z "$bad" ] || fail "bad g6 at line $bad of $IN"
if [ -n "$ORDER" ]; then
    wo=$(awk -v n="$ORDER" 'BEGIN { for (c = 63; c <= 126; c++) o[sprintf("%c", c)] = c - 63 } o[substr($1, 1, 1)] != n { print NR; exit }' "$IN")
    [ -z "$wo" ] || fail "line $wo of $IN is not of order $ORDER"
fi
if [ -n "$CTL$CTLX" ]; then
    [ -s "$CTL" ] && [ -n "$CTLX" ] || fail "--control needs a non-empty file and --control-expect"
    mkdir -p "$DIR/control"; i=0
    while IFS= read -r line; do
        set -- $line; [ -n "${1:-}" ] || continue; i=$((i + 1)); printf '%s\n' "$1" > "$DIR/control/$i.g6"
        "$CMD" "$DIR/control/$i.g6" "$DIR/control/$i.out" 2> "$DIR/control/$i.out.err" || fail "control graph $i: command failed"
        grep -qE "$CTLX" "$DIR/control/$i.out" || fail "positive control: graph $i of $CTL does not match '$CTLX' (see $DIR/control/$i.out)"
    done < "$CTL"
    echo "per_graph_run: control: $i graphs, all match '$CTLX'"
fi
n=$(awk 'END { print NR }' "$IN")
rep=$(awk '{ print $1 }' "$IN" | LC_ALL=C sort | uniq -d | head -1)
[ -z "$rep" ] || fail "repeated graph in $IN: $rep"
awk -v d="$DIR" '{ f = d "/" NR ".g6"; print $1 > f; close(f) }' "$IN"
awk '{ print NR }' "$IN" | xargs -P "$JOBS" -n 1 "$0" --cmd "$CMD" --outdir "$DIR" ${MEM:+--mem-kb "$MEM"} --one
# after: files, counts, return codes
wrong=$(awk -v d="$DIR" '{ f = d "/" NR ".g6"; if ((getline x < f) <= 0 || x != $1) { print NR; exit }; close(f) }' "$IN")
[ -z "$wrong" ] || fail "graph file $DIR/$wrong.g6 does not match line $wrong of $IN"
nrc=$(ls "$DIR" | grep -c '\.rc$'); [ "$nrc" -eq "$n" ] || fail "$nrc return codes for $n graphs"
nz=$(cat "$DIR"/*.rc | grep -vc '^0$'); [ "$nz" -eq 0 ] || fail "$nz graphs with a nonzero return code (see $DIR/<i>.rc, <i>.out.err)"
: > "$DIR/all.out"; i=1; while [ $i -le $n ]; do [ -f "$DIR/$i.out" ] && cat "$DIR/$i.out" >> "$DIR/all.out"; i=$((i + 1)); done
echo "per_graph_run: $n graphs, all rc 0, graph files checked; outputs in $DIR/all.out ($(awk 'END { print NR }' "$DIR/all.out") lines)"
