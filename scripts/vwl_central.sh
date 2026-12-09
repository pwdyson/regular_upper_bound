#!/bin/bash
# vwl_central.sh (2026-11-26, T29-V2 on the fleet) -- the coordinator-side half of a fleet verify_window_log.sh run
# (pool_filter_deep.sh --verify-log, worker step scripts/vwl_step.sh): what one batch cannot settle on its own.
#
#   vwl_central.sh RUN.g6 RECORD OUTDIR --total N --rerun-node-limit X [--nested] -- <verify_window_log.sh options>
#
# RUN.g6: the run's output (DISAGREE, VWLSUM lines). RECORD: the run's input (order-prefixed record lines; streamed, read
# only to fetch the lines of the graphs re-run in (b)). N: RECORD's line count. The options after "--" are the workers'
# (they must contain --order, --cases, --L, --omega, --alpha, --mu-cap and the stage options; --node-limit is replaced in (b)).
#   (0) the VWLSUM lines must count exactly N lines (every line verified once; coord.py hands each batch out until done);
#   (a) DISAGREE lines are sorted by kind: "D: no one-vertex deletion with a line refuting it" (the deletion's line was in
#       another batch, or was never written: the generator's --window-end-deletions tests deletions without a record line)
#       -> (c); "end check: case d open at its final order" -> the open list (d); "logged R, pool_filter UNKNOWN" -> (b);
#       anything else is a disagreement as it stands;
#   (b) the R / UNKNOWN lines: their record lines re-run by verify_window_log.sh at --rerun-node-limit X; a line still
#       UNKNOWN (or anything but PRUNE) stays a disagreement;
#   (c) each D line re-checked directly: every one-vertex deletion (g6_deletions.py) gets its depth-0 rows (glue_mac
#       --list-rows), the window test of case d at the deletion's order (and, with --nested, of every
#       smaller case: a refuted smaller case implies d by the nesting lemma); the D line is confirmed if some deletion has
#       no row, kappa < d, or a PRUNE -- else a disagreement; windows first at --d-node-limit (default 1e6, the generator's
#       end-check limit), then the deletions of the lines still unconfirmed at --rerun-node-limit, then pool_filter --kappa
#       (same --mu-cap) on the deletions of what is left (1 h cap: kappa can take hours on some graphs);
#   (d) open end checks written to OUTDIR/open_endchecks.txt ("<g6> <order> <case> <code>"), counted per case; matching
#       them against the post-pass records is a separate step.
# Writes OUTDIR/summary.txt (+ the files above, disagree_final.txt); exit 0 only if no disagreement is left. Tools from
# $GL/bin (glue_mac, pool_filter) and $LABELG_BIN (else ~/nauty2_9_3/labelg). Test: tests/test_vwl_step.sh.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; GL="$(cd "$HERE/.." && pwd)"
RUN=${1:?RUN.g6}; REC=${2:?RECORD}; OUT=${3:?OUTDIR}; shift 3
TOTAL="" RNL="" NESTED=0 DNL=1000000
while [[ $# -gt 0 && "$1" != "--" ]]; do
    case "$1" in --total) TOTAL=$2; shift 2 ;; --rerun-node-limit) RNL=$2; shift 2 ;; --nested) NESTED=1; shift ;;
        --d-node-limit) DNL=$2; shift 2 ;;
        *) echo "vwl_central: unknown option $1" >&2; exit 2 ;; esac; done
[[ "${1:-}" == "--" ]] || { echo "vwl_central: need -- <verify_window_log.sh options>" >&2; exit 2; }; shift
V=("$@")
[[ "$TOTAL" =~ ^[0-9]+$ && -n "$RNL" ]] || { echo "vwl_central: need --total N and --rerun-node-limit X" >&2; exit 2; }
opt() { local i; for ((i = 0; i < ${#V[@]}; i++)); do [[ "${V[$i]}" == "$1" ]] && { echo "${V[$((i + 1))]}"; return; }; done; }
N=$(opt --order); CASES=$(opt --cases); L=$(opt --L); OM=$(opt --omega); AL=$(opt --alpha); MU=$(opt --mu-cap)
[[ -n "$N" && -n "$CASES" && -n "$L" && -n "$OM" && -n "$AL" && -n "$MU" ]] || { echo "vwl_central: options need --order --cases --L --omega --alpha --mu-cap" >&2; exit 2; }
EXTRA=(); for o in "${V[@]}"; do case "$o" in
    --triple) EXTRA+=(--triple-prop) ;; --struct-root-fast) EXTRA+=(--triple-prop --struct-root-fast) ;;
    --struct-root) EXTRA+=(--triple-prop --struct-root) ;; --a-degrees) EXTRA+=(--a-degrees) ;;
    --quad) EXTRA+=(--triple-prop --quad-window) ;; --struct) EXTRA+=(--triple-prop --struct-test) ;; esac; done
VR=(); skip=0; for o in "${V[@]}"; do   # the options with the node limit replaced
    [[ $skip -eq 1 ]] && { skip=0; continue; }; [[ "$o" == --node-limit ]] && { skip=1; continue; }; VR+=("$o"); done
VR+=(--node-limit "$RNL")
PF=${PF_BIN:-$GL/bin/pool_filter}; GM=${GM_BIN:-$GL/bin/glue_mac}; export LABELG_BIN=${LABELG_BIN:-$HOME/nauty2_9_3/labelg}
mkdir -p "$OUT" || exit 2; T=$(mktemp -d "$OUT/tmp.XXXXXX"); trap 'rm -rf "$T"' EXIT
S=$OUT/summary.txt; : > "$S"; say() { echo "$*" | tee -a "$S"; }
# (0) totals
awk '$1 == "VWLSUM" {for (i = 2; i <= NF; i++) {split($i, a, "="); s[a[1]] += a[2]}} END {for (k in s) print k, s[k]}' "$RUN" | sort > "$T/sums"
lines=$(awk '$1 == "lines" {print $2}' "$T/sums"); say "VWLSUM totals: $(tr '\n' ' ' < "$T/sums")"
[[ "${lines:-0}" == "$TOTAL" ]] || { say "FAIL: the batches verified ${lines:-0} lines, the record has $TOTAL"; exit 1; }
# (a) sort the DISAGREE lines
python3 -I - "$RUN" "$T" <<'EOF'
import re, sys
run, T = sys.argv[1], sys.argv[2]
f = {k: open(f"{T}/{k}", 'w') for k in ('d', 'open', 'runk', 'other')}
for l in open(run):
    if not l.startswith('DISAGREE '): continue
    m = re.match(r'DISAGREE (\S+) \(size (\d+)\): (.*)$', l.rstrip('\n'))
    if not m: f['other'].write(l); continue
    g, k, msg = m.groups()
    if (x := re.match(r'case (\d+) D: no one-vertex deletion with a line refuting it$', msg)): f['d'].write(f"{k} {g} {x[1]}\n")
    elif (x := re.match(r'end check: case (\d+) open at its final order \d+ \((.*)\)$', msg)): f['open'].write(f"{g} {k} {x[1]} {x[2]}\n")
    elif (x := re.match(r'case (\d+): logged R, pool_filter UNKNOWN$', msg)): f['runk'].write(f"{k} {g} {x[1]}\n")
    else: f['other'].write(l)
EOF
say "DISAGREE lines: D unconfirmed in batch $(wc -l < "$T/d"), open end checks $(wc -l < "$T/open"), R/UNKNOWN $(wc -l < "$T/runk"), other $(wc -l < "$T/other")"
cp "$T/other" "$OUT/disagree_final.txt"
# (b) R / UNKNOWN at the higher node limit
if [[ -s "$T/runk" ]]; then
    awk 'FILENAME == ARGV[1] {w[$1 " " $2] = 1; next} ($1 " " $2) in w' "$T/runk" "$REC" > "$T/runk.rec"
    [[ $(wc -l < "$T/runk.rec") -ge $(sort -u "$T/runk" | awk '{print $1, $2}' | sort -u | wc -l) ]] || { say "FAIL: not every R/UNKNOWN line found in $REC"; exit 1; }
    PF_BIN=$PF GM_BIN=$GM bash "$HERE/verify_window_log.sh" "$T/runk.rec" "${VR[@]}" > "$T/runk.out" 2>&1
    grep -E '^DISAGREE .*logged R, pool_filter' "$T/runk.out" > "$T/runk.left" || true
    say "(b) R/UNKNOWN re-run at node limit $RNL: $(sort -u "$T/runk" | wc -l) checks, still not PRUNE $(wc -l < "$T/runk.left")"
    cat "$T/runk.left" >> "$OUT/disagree_final.txt"
fi
# (c) D lines: their deletions tested directly
if [[ -s "$T/d" ]]; then
    awk '{print $2}' "$T/d" | python3 -I "$HERE/g6_deletions.py" > "$T/del.raw" || { say "FAIL: g6_deletions.py"; exit 1; }
    awk '{print $1}' "$T/del.raw" | sort -u > "$T/del.g6"
    "$GM" --omega "$OM" --alpha $((AL + 1)) --list-rows "$T/del.g6" > "$T/del.rows" 2> "$T/gm.err" || { say "FAIL: glue_mac --list-rows"; exit 1; }
    : > "$T/del.kap"   # kappa only last, for what the window tests leave (it can take hours on some graphs)
    k1=$(awk 'NR == 1 {print $1}' "$T/d"); W=""
    IFS=, read -ra DS <<< "$CASES"
    for d in "${DS[@]}"; do W="$W,$d:$((k1 - 1 + d + 1 - L)):$((L - 1))"; done
    [[ $(awk '{print $1}' "$T/d" | sort -u | wc -l) -eq 1 ]] || { say "FAIL: D lines of more than one order (one window set per run here)"; exit 1; }
    # first at the generator's end-check limit (DNL, 1e6); the deletions of D lines still unconfirmed then again at RNL
    "$PF" --windows "${W#,}" --omega "$OM" --alpha $((AL + 1)) --node-limit "$DNL" --mu-window --demand-bounds "${EXTRA[@]}" < "$T/del.rows" > "$T/del.win" 2> /dev/null
    dcheck() { python3 -I - "$T" "$NESTED" <<'EOF'
import sys
T, nested = sys.argv[1], sys.argv[2] == '1'
rowed = set(l.split()[0] for l in open(f"{T}/del.rows"))
kap = {}
for l in open(f"{T}/del.kap"):
    f = l.split(); v = next((x.split('=')[1] for x in f if x.startswith('kappa=')), None)
    if v is not None: kap[f[0]] = v
win = {}
for l in open(f"{T}/del.win"):
    f = l.split(); win[f[0]] = {int(x[1:].split(':')[0]): x.split('=')[1] for x in f if x.startswith('w')}
dels = {}
for l in open(f"{T}/del.raw"):
    g, ln, v = l.split(); dels.setdefault(int(ln), []).append(g)
def refuted(h, d):
    if h not in rowed: return True                          # no depth-0 row: kappa 0
    kv = kap.get(h)
    if kv is not None and not kv.endswith('+') and int(kv) < d: return True
    w = win.get(h, {})
    return any(w.get(c) == 'PRUNE' for c in w if c == d or (nested and c < d))
ok = 0
for i, l in enumerate(open(f"{T}/d"), 1):
    k, g, d = l.split()
    if any(refuted(h, int(d)) for h in dels.get(i, [])): ok += 1
    else:
        print(f"DISAGREE {g} (size {k}): case {d} D: no deletion refuted by the direct re-check")
        with open(f"{T}/del.again", 'a') as f:
            for h in dels.get(i, []): print(h, file=f)
EOF
    }
    : > "$T/del.again"; dcheck > "$T/d.left"
    if [[ -s "$T/d.left" ]]; then
        sort -u "$T/del.again" > "$T/del.again.g6"
        awk 'FILENAME == ARGV[1] {w[$1] = 1; next} $1 in w' "$T/del.again.g6" "$T/del.rows" > "$T/del.rows2"
        "$PF" --windows "${W#,}" --omega "$OM" --alpha $((AL + 1)) --node-limit "$RNL" --mu-window --demand-bounds "${EXTRA[@]}" < "$T/del.rows2" > "$T/del.win2" 2> /dev/null
        awk 'FILENAME == ARGV[1] {w[$1] = $0; next} {print ($1 in w) ? w[$1] : $0}' "$T/del.win2" "$T/del.win" > "$T/del.win3"
        mv "$T/del.win3" "$T/del.win"; : > "$T/del.again"; dcheck > "$T/d.left"
    fi
    if [[ -s "$T/d.left" ]]; then   # last: pool_filter --kappa on the deletions of what is left (1 h cap)
        sort -u "$T/del.again" > "$T/del.again.g6"
        awk 'FILENAME == ARGV[1] {w[$1] = 1; next} $1 in w' "$T/del.again.g6" "$T/del.rows" \
            | timeout 3600 "$PF" --kappa --omega "$OM" --alpha $((AL + 1)) --mu-cap "$MU" --colour-clique > "$T/del.kap" 2> /dev/null
        : > "$T/del.again"; dcheck > "$T/d.left"
    fi
    say "(c) D lines re-checked directly: $(wc -l < "$T/d"), not confirmed $(wc -l < "$T/d.left")"
    cat "$T/d.left" >> "$OUT/disagree_final.txt"
fi
# (d) open end checks
cp "$T/open" "$OUT/open_endchecks.txt"
say "(d) open end checks: $(wc -l < "$OUT/open_endchecks.txt") ($(awk '{c[$3]++} END {for (d in c) printf "case %s: %d ", d, c[d]}' "$OUT/open_endchecks.txt"))"
left=$(wc -l < "$OUT/disagree_final.txt")
say "disagreements left: $left (disagree_final.txt)"
[[ $left -eq 0 ]]
