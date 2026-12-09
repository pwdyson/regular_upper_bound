#!/bin/bash
# pc_sides_step.sh -- worker "binary" (2026-12-04, T3-PC2 on the fleet; Fable audit 3.6 PC-ge): the positive control of the
# ge window screens on one batch of side lines. Each line is one side X of a known (6,6) witness W at a vertex u:
#
#   <S> <T> <LO> <HI> <D1/D2/...> <X g6>      (scripts/pairs66.py's format; S = B: X = W - N[u]; S = A: X = W[N(u)] as stored,
#                                               complemented by pool_filter --complement-graph)
#
#   pc_sides_step.sh <k> <batch> <out_base> --omega W --alpha A --maxreg M --node-limit N [window options] [--pf-bin auto|NAME]
#
# Each side goes through pool_filter --compute-rows with the two windows T:LO:HI (W's interval) and T:D1/D2/.. (W's exact
# degree set) and the given options (T3-PC2: the T29 pass options --mu-window --demand-bounds --triple-prop
# --struct-root-fast). The true side always has a solution in both windows, so PRUNE in either window, or no row at all
# (pool_filter prints no line), is a wrong refutation. Consecutive lines with the same S T LO HI D share one pool_filter
# call; when that call prints fewer lines than it was given, the group is re-run one line at a time to find the side(s)
# with no row. k is ignored (worker.py's convention).
# Writes <out_base>.g6: one line per input side, in input order,
#   "<S> <T> <X g6 as input> <v1><v2>"   v = P (PASS) / U (UNKNOWN) / X (PRUNE) for the two windows; "NOROW" if no row;
# then "PCSUM sides=<n> pp=<both PASS> unk=<some UNKNOWN, no PRUNE> prune=<some PRUNE> norow=<no row>" and "DONE <n>".
# A batch is refused (exit 1, no DONE: worker.py reassigns it) when pool_filter fails, a line is malformed, the output does
# not account for every input line, or the batch's directory or / is short of space. pool_filter from this script's
# directory (--pf-bin auto: pool_filter_avx2 if the CPU has AVX2, else pool_filter_sse42, else pool_filter). Temp files
# beside the batch (worker.py's tmp/), never /tmp. Test: tests/test_pc_sides_step.sh.
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
[[ $# -ge 3 ]] || { echo "usage: $0 <k> <batch> <out_base> --omega W --alpha A --maxreg M --node-limit N [options]" >&2; exit 2; }
in=$2 out=$3; shift 3
[[ "$out.g6" -ef "$in" ]] && { echo "pc_sides_step: output $out.g6 is the input file $in -- refusing" >&2; exit 2; }
opts=() PFBIN=pool_filter
while [[ $# -gt 0 ]]; do
    case "$1" in
        --omega|--alpha|--maxreg|--node-limit) [[ "${2:-}" =~ ^[0-9e]+$ ]] || { echo "pc_sides_step: bad $1 ${2:-}" >&2; exit 2; }
                  opts+=("$1" "$2"); shift 2 ;;
        --mu-window|--demand-bounds|--triple-prop|--triple-window|--quad-window|--struct-test|--struct-root|--struct-root-fast|--a-degrees)
                  opts+=("$1"); shift ;;
        --pf-bin) [[ "${2:-}" =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "pc_sides_step: bad --pf-bin ${2:-}" >&2; exit 2; }
                  PFBIN=$2; shift 2 ;;
        *) echo "pc_sides_step: unknown option $1" >&2; exit 2 ;;
    esac
done
for o in --omega --alpha --maxreg --node-limit; do
    [[ " ${opts[*]} " == *" $o "* ]] || { echo "pc_sides_step: $o is required" >&2; exit 2; }; done
if [[ "$PFBIN" == auto ]]; then
    hasavx2=0; grep -qw avx2 /proc/cpuinfo 2>/dev/null && hasavx2=1
    sysctl -n machdep.cpu.leaf7_features 2>/dev/null | grep -qw AVX2 && hasavx2=1
    if [[ $hasavx2 -eq 1 && -x "$DIR/pool_filter_avx2" ]]; then PFBIN=pool_filter_avx2
    elif [[ -x "$DIR/pool_filter_sse42" ]]; then PFBIN=pool_filter_sse42; else PFBIN=pool_filter; fi
fi
PF=$DIR/$PFBIN; [[ -x "$PF" ]] || { echo "pc_sides_step: $PF missing" >&2; exit 1; }
tdir=$(cd "$(dirname "$in")" && pwd); MIN_FREE_MB=${MIN_FREE_MB:-1024}
for p in "$tdir" /; do
    free=$(df -Pm "$p" 2>/dev/null | awk 'NR==2 {print $4}')
    [[ -n "$free" && "$free" -ge "$MIN_FREE_MB" ]] || { echo "pc_sides_step: only ${free:-?} MB free on $p (need $MIN_FREE_MB) -- refusing" >&2; exit 1; }
done
tmp=$(mktemp -d "$tdir/pc_sides_step.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 143' TERM INT HUP
# malformed lines refuse the batch
awk 'NF == 0 {next} NF != 6 || ($1 != "A" && $1 != "B") || $2 !~ /^[0-9]+$/ || $3 !~ /^[0-9]+$/ || $4 !~ /^[0-9]+$/ || $5 !~ /^[0-9]+(\/[0-9]+)+$/ {bad++}
     END {exit bad > 0}' "$in" || { echo "pc_sides_step: malformed side line(s) in $in" >&2; exit 1; }
n=$(awk 'NF' "$in" | wc -l | tr -d ' ')
# pf FILE S T LO HI DS -> pool_filter output on FILE (g6 lines) in FILE.out; rc of pool_filter
pf() { local c=(); [[ $2 == A ]] && c=(--complement-graph)
    "$PF" --compute-rows ${c[@]+"${c[@]}"} --windows "$3:$4:$5,$3:$6" "${opts[@]}" < "$1" > "$1.out" 2> "$1.err"; }
# verdict line from one pool_filter output line: the two window results
vv() { awk '{a = ""; for (i = 2; i <= NF; i++) if ($i ~ /^w[0-9]+:/) { r = $i; sub(/.*=/, "", r)
         a = a (r == "PASS" ? "P" : r == "UNKNOWN" ? "U" : r == "PRUNE" ? "X" : "?") }; print a}'; }
: > "$tmp/res"; key="" gi=0
flush() {   # the group in $tmp/g (sides) / $tmp/g.g6 (X)
    [[ -s "$tmp/g.g6" ]] || return 0
    local m x1; m=$(wc -l < "$tmp/g.g6" | tr -d ' ')   # x1, not x: x holds the caller's next side
    pf "$tmp/g.g6" $key || { echo "pc_sides_step: $PFBIN failed (rc $?) on key $key" >&2; cat "$tmp/g.g6.err" >&2; return 1; }
    if [[ $(wc -l < "$tmp/g.g6.out" | tr -d ' ') == "$m" ]]; then
        vv < "$tmp/g.g6.out" > "$tmp/g.v"
    else   # some side has no row: one line at a time
        : > "$tmp/g.v"
        while IFS= read -r x1; do printf '%s\n' "$x1" > "$tmp/one.g6"
            pf "$tmp/one.g6" $key || { echo "pc_sides_step: $PFBIN failed (rc $?) on key $key" >&2; return 1; }
            case $(wc -l < "$tmp/one.g6.out" | tr -d ' ') in
                0) echo NOROW >> "$tmp/g.v" ;; 1) vv < "$tmp/one.g6.out" >> "$tmp/g.v" ;;
                *) echo "pc_sides_step: more than one output line for one side" >&2; return 1 ;; esac
        done < "$tmp/g.g6"
    fi
    [[ $(wc -l < "$tmp/g.v" | tr -d ' ') == "$m" ]] || { echo "pc_sides_step: verdict count differs on key $key" >&2; return 1; }
    paste -d' ' "$tmp/g" "$tmp/g.v" >> "$tmp/res"; : > "$tmp/g"; : > "$tmp/g.g6"
}
: > "$tmp/g"; : > "$tmp/g.g6"
while read -r s t lo hi ds x; do
    [[ -n "${s:-}" ]] || continue
    k="$s $t $lo $hi $ds"
    if [[ "$k" != "$key" ]]; then flush || exit 1; key=$k; fi
    printf '%s %s %s\n' "$s" "$t" "$x" >> "$tmp/g"; printf '%s\n' "$x" >> "$tmp/g.g6"
done < "$in"
flush || exit 1
[[ $(wc -l < "$tmp/res" | tr -d ' ') == "$n" ]] || { echo "pc_sides_step: $(wc -l < "$tmp/res") verdicts for $n sides" >&2; exit 1; }
awk '$4 != "NOROW" && $4 !~ /^[PUX][PUX]$/ {print "pc_sides_step: unparsed window result: " $0 > "/dev/stderr"; b++} END {exit b > 0}' "$tmp/res" || exit 1
{ cat "$tmp/res"
  awk '{v = $4; if (v == "NOROW") nr++; else if (v ~ /X/) pr++; else if (v ~ /U/) u++; else if (v == "PP") pp++}
       END {printf "PCSUM sides=%d pp=%d unk=%d prune=%d norow=%d\n", NR, pp, u, pr, nr}' "$tmp/res"
  echo "DONE $n"; } > "$out.g6"
