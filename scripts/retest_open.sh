#!/bin/bash
# retest_open.sh (2026-11-08) -- retest the A graphs a window screen left open (PASS / UNKNOWN) with stronger options, in
# stages of rising node limit; each stage takes only the graphs some window left open in the stage before. Written for
# the eq N = 27 / 28 screens (plans/eq56_order28.md: degree 12's 15 open; degree 11's PASS later): the stage-2 options of
# E3b / runs/eq_n27_sample_20261105_185404/retest10.sh, --quad-window --a-degrees --struct-root --struct-test.
#
# Usage: retest_open.sh --open FILE --out DIR --windows W1[,W2...] --base "POOL_FILTER OPTIONS"
#                       [--glue "GLUE_MAC OPTIONS"] [--limits 10000000,100000000] [--jobs J]
#   --open    the screen's open lines ("<g6> ..."; the first field is used) or a plain g6 list
#   --base    the screen's pool_filter options without --windows / --node-limit / --show-nodes (they are set here)
#   --glue    glue_mac options for the rows (default "--omega 6 --alpha 5 --maxreg 6", the eq6_5_6 screens)
#   --extra   added to --base (default "--quad-window --a-degrees --struct-root --struct-test")
# Each stage: glue_mac <glue> --list-rows | pool_filter <base> <extra> --windows <W> --node-limit L --show-nodes, in J
# chunks. A graph PRUNEd by a window stays PRUNEd for it (a refutation at any limit is final); one still open in some
# window goes on to the next stage. Output in DIR: stage_<L>.win (verdict lines), open_<window>.g6 (open after the last
# stage, per window), summary_<ts>.log and cert_<ts>.txt (timestamped lines: inputs md5, binaries md5, commands, per-stage
# counts, outputs md5), command_<ts>.log (this command), bin/ (copies of glue_mac and pool_filter, taken at the start).
# G=<gluing dir> overrides the source of the binaries (tests). Exit 0 when every stage ran (open graphs are a result).
set -u -o pipefail; export LC_ALL=C
G=${G:-$(cd "$(dirname "$0")/.." && pwd)}
OPEN="" OUT="" WIN="" BASE="" GLUE="--omega 6 --alpha 5 --maxreg 6" LIMITS="10000000,100000000" JOBS=1
EXTRA="--quad-window --a-degrees --struct-root --struct-test"; ARGS=("$@")
while [[ $# -gt 0 ]]; do case "$1" in
    --open) OPEN=$2; shift 2 ;; --out) OUT=$2; shift 2 ;; --windows) WIN=$2; shift 2 ;; --base) BASE=$2; shift 2 ;;
    --glue) GLUE=$2; shift 2 ;; --extra) EXTRA=$2; shift 2 ;; --limits) LIMITS=$2; shift 2 ;; --jobs) JOBS=$2; shift 2 ;;
    *) echo "retest_open: unknown option $1" >&2; exit 2 ;; esac; done
[[ -s $OPEN && -n $OUT && -n $WIN && -n $BASE ]] || { echo "usage: retest_open.sh --open FILE --out DIR --windows W[,W] --base \"OPTS\" [--glue ..] [--extra ..] [--limits L1,L2] [--jobs J]" >&2; exit 2; }
[[ $BASE == *--windows* || $BASE == *--node-limit* ]] && { echo "retest_open: --base must not hold --windows / --node-limit" >&2; exit 2; }
[[ $JOBS =~ ^[1-9][0-9]*$ ]] || { echo "retest_open: --jobs must be a positive integer" >&2; exit 2; }
[[ -e $OUT ]] && { echo "retest_open: $OUT exists (choose a new directory)" >&2; exit 2; }
mkdir -p "$OUT/bin"; OUT=$(cd "$OUT" && pwd); TS=$(date +%Y%m%d_%H%M%S)
SUM=$OUT/summary_$TS.log; CERT=$OUT/cert_$TS.txt
say() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$SUM"; }; cert() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$CERT"; }
md5() { md5sum < "$1" | cut -c1-32; }; cnt() { awk 'END { print NR }' "$1"; }
echo "[$(date '+%Y-%m-%d %H:%M:%S')] cd $(printf '%q' "$PWD") && bash $(printf '%q' "$(cd "$(dirname "$0")" && pwd)/$(basename "$0")")$(printf ' %q' "${ARGS[@]}")" > "$OUT/command_$TS.log"
cp -p "$G/bin/glue_mac" "$G/bin/pool_filter" "$OUT/bin/" || { say "FAIL: cannot copy the binaries from $G/bin"; exit 1; }
awk 'NF { print $1 }' "$OPEN" | sort -u > "$OUT/in.g6"
IFS=, read -r -a WS <<< "$WIN"; IFS=, read -r -a LS <<< "$LIMITS"
cert "host $(hostname); git $(git -C "$G" rev-parse HEAD 2>/dev/null); script md5 $(md5 "$0")"
cert "binaries: glue_mac $(md5 "$OUT/bin/glue_mac"), pool_filter $(md5 "$OUT/bin/pool_filter")"
cert "input $OPEN md5 $(md5 "$OPEN"); distinct graphs $(cnt "$OUT/in.g6") (in.g6 md5 $(md5 "$OUT/in.g6"))"
say "start: $(cnt "$OUT/in.g6") graphs, windows ${WS[*]}, limits ${LS[*]}, $JOBS jobs"
: > "$OUT/pruned.txt"   # "<window> <g6>": refuted at some stage
cur=$OUT/in.g6
for L in "${LS[@]}"; do
    n=$(cnt "$cur"); [ "$n" -gt 0 ] || { say "stage $L: nothing open, stop"; break; }
    PF="$BASE $EXTRA --windows $WIN --node-limit $L --show-nodes"
    cert "stage $L: $n graphs; cmd: bin/glue_mac $GLUE --list-rows <chunk> | bin/pool_filter $PF"
    d=$OUT/stage_$L; mkdir -p "$d"; split -n l/"$JOBS" -d -a 3 "$cur" "$d/c_"
    t0=$(date +%s)
    for c in "$d"/c_???; do
        ( "$OUT/bin/glue_mac" $GLUE --list-rows "$c" 2> "$c.gm.err" | "$OUT/bin/pool_filter" $PF > "$c.win" 2> "$c.pf.err"
          echo "${PIPESTATUS[*]}" > "$c.rc" ) &
    done; wait
    bad=$(cat "$d"/c_???.rc | grep -vc '^0 0$'); [ "$bad" -eq 0 ] || { say "FAIL: stage $L: $bad chunk(s) failed (see $d/*.err)"; exit 1; }
    cat "$d"/c_???.win > "$OUT/stage_$L.win"
    nv=$(awk 'NF' "$OUT/stage_$L.win" | grep -c .)
    [ "$nv" -eq "$n" ] || say "note: stage $L: $nv verdict lines for $n graphs (graphs without a row are refuted outright and print no line)"
    line="stage $L: $n graphs, $(( $(date +%s) - t0 )) s wall"
    for w in "${WS[@]}"; do
        line+="; w$w $(grep -oE "w$w=[A-Z]+" "$OUT/stage_$L.win" | sed "s/w$w=//" | sort | uniq -c | awk '{ printf "%s %s ", $2, $1 }')"
        awk -v w="w$w" '{ for (i = 2; i <= NF; i++) if ($i == w "=PRUNE") print substr(w, 2), $1 }' "$OUT/stage_$L.win" >> "$OUT/pruned.txt"
    done
    say "$line"; cert "$line; stage_$L.win md5 $(md5 "$OUT/stage_$L.win")"
    # open for some window = not yet PRUNEd for that window (no verdict line = no row = refuted for all)
    awk -v ws="$WIN" 'BEGIN { nw = split(ws, W, ",") }
        FILENAME == ARGV[1] { p[$1 " " $2] = 1; next }
        { for (k = 1; k <= nw; k++) if (!((W[k] " " $1) in p)) { print $1; break } }' "$OUT/pruned.txt" \
        <(awk 'NF { print $1 }' "$OUT/stage_$L.win") | sort -u > "$OUT/open_after_$L.g6"
    cur=$OUT/open_after_$L.g6
done
for w in "${WS[@]}"; do
    awk 'NF { print $1 }' "$OUT/in.g6" | awk -v w="$w" 'FILENAME == ARGV[1] { if ($1 == w) p[$2] = 1; next } !($1 in p)' "$OUT/pruned.txt" - > "$OUT/open_$w.g6"
    # graphs with no verdict line at the first stage had no row: refuted for every window
    first=$OUT/stage_${LS[0]}.win
    awk 'FILENAME == ARGV[1] { s[$1] = 1; next } ($1 in s)' <(awk 'NF { print $1 }' "$first") "$OUT/open_$w.g6" > "$OUT/open_$w.tmp" && mv "$OUT/open_$w.tmp" "$OUT/open_$w.g6"
    say "window $w: open after the last stage $(cnt "$OUT/open_$w.g6") -> open_$w.g6"; cert "open_$w.g6 lines $(cnt "$OUT/open_$w.g6") md5 $(md5 "$OUT/open_$w.g6")"
done
say done
