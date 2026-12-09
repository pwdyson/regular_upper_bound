#!/bin/bash
# verify_window_log.sh -- independent re-check of an extend_range_k_i --window-log certificate record (2026-10-17).
#
#   verify_window_log.sh LOG --order N --cases D1,D2,... [--L 20 | --extremal] [--node-limit X] [--triple] [--a-degrees] [--quad] [--struct] [--struct-root] [--struct-root-fast]
#                            [--mu-cap 14] [--omega 6 --alpha 5] [--source FILE ...] [--require-d] [--require-closed]
#                            [--subgraph-order T]
#
# Each LOG line is "<k> <canonical g6> kappa=<v> cases=<d>:<c>,... decision=<kept|pruned>", or the compact form of
# --window-log-compact (scripts/window_log_expand.sh; its stage letters B C S E are checked as R) (generator target: --omega W
# --alpha A of the generated graphs, rows at target (W, A + 1)). For every line the rows are recomputed (glue_mac
# --list-rows) and each case re-checked with pool_filter, independently of the generator:
#   K (kappa < d): pool_filter --kappa (same --mu-cap) must give exactly the logged kappa (0 for a graph glue_mac finds no
#   depth-0 row for), and it must be < d; a logged
#   "kappa=<B" (the generator's incremental prefilter proved kappa < B, B <= d) needs pool_filter's kappa < B; X (dropped by
#   a kappa threshold above d) is a disagreement -- not a refutation;
#   R / P: the window test d : k+d+1-L : L-1 (--mu-window --demand-bounds, plus --triple-prop / --a-degrees / --quad-window / --struct-test / --struct-root if given) must
#   give PRUNE / PASS (a P it leaves UNKNOWN is counted, not a disagreement: a PASS refutes nothing, and whether the search
#   finds one within the node limit depends on the row order); U (node limit) may come out as anything; '-' must be a case with k > N - 1 - d; '.' (not tested
#   after a PASS) is not re-checked; D (refuted for an ancestor or, through --window-case-table, for a deletion): some
#   one-vertex deletion of the graph must have a line (in LOG or a --source file, e.g. the case table) with that case
#   K, R, D or I -- all canonicalised here with nauty's labelg; a D with no such deletion line is counted as unchecked
#   (a sampled log may lack the parent's line), a disagreement with --require-d (full logs). decision=pruned must have every applicable case K, R or D; kept
#   must not. With --subgraph-order T (extend_range_k_i --window-table-subgraphs) a D may also be confirmed by any
#   induced subgraph on T vertices having a line (a --source table) refuting that case. --window-nested codes: I (implied: the smallest case is K, R or D on the same line -- by the nesting lemma,
#   extend_range_k_i.c) and n (a larger case not tested below its final order N - 1 - d: only on kept lines, never at
#   the final order). End checks: every line at the final order N - 1 - d of case d whose case d is not K, R, D or I is
#   an open case-d candidate; counted per case, a disagreement with --require-closed.
# Prints one line per disagreement and a summary "verified L lines, C case checks, E disagreements"; exit 1 if any.
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; GL="$(cd "$HERE/.." && pwd)"
LOG="${1:?usage: verify_window_log.sh LOG --order N --cases D1,...}"; shift
N="" CASES="" L=20 NL=10000000 EXTRA="" MUCAP=14 OM=6 AL=5 SRCS=() REQD=0 REQC=0 SUBT=0 EXT=0   # EXT: --extremal (2026-11-15), windows d:k:d
while [[ $# -gt 0 ]]; do
    case "$1" in
        --order) N=$2; shift 2 ;; --cases) CASES=$2; shift 2 ;; --L) L=$2; shift 2 ;; --extremal) EXT=1; shift ;;
        --node-limit) NL=$2; shift 2 ;; --triple) EXTRA="$EXTRA --triple-prop"; shift ;;
        --a-degrees) EXTRA="$EXTRA --a-degrees"; shift ;;
        --quad) EXTRA="$EXTRA --triple-prop --quad-window"; shift ;; --struct) EXTRA="$EXTRA --triple-prop --struct-test"; shift ;;
        --struct-root) EXTRA="$EXTRA --triple-prop --struct-root"; shift ;;
        --struct-root-fast) EXTRA="$EXTRA --triple-prop --struct-root-fast"; shift ;;
        --mu-cap) MUCAP=$2; shift 2 ;;
        --omega) OM=$2; shift 2 ;; --alpha) AL=$2; shift 2 ;;
        --source) SRCS+=("$2"); shift 2 ;; --require-d) REQD=1; shift ;; --require-closed) REQC=1; shift ;;
        --subgraph-order) SUBT=$2; shift 2 ;;
        *) echo "verify_window_log: unknown option $1" >&2; exit 2 ;;
    esac
done
[[ -n "$N" && -n "$CASES" ]] || { echo "need --order and --cases" >&2; exit 2; }
PF=${PF_BIN:-$GL/bin/pool_filter}; GM=${GM_BIN:-$GL/bin/glue_mac}; LABELG=${LABELG_BIN:-$HOME/nauty2_9_3/labelg}
T=$(mktemp -d "${TMPDIR:-/tmp}/vwl_XXXXXX"); trap 'rm -rf $T' EXIT
# compact records (extend_range_k_i --window-log-compact) are expanded to the long format first (stage letters B, C, S,
# E -> R: all window refutations, re-run below with the options given); a file with no compact line is read as it is
longform() { if grep -qvm1 ' kappa=' "$1"; then bash "$HERE/window_log_expand.sh" "$1" > "$2" || exit 2; echo "$2"; else echo "$1"; fi; }
LOG=$(longform "$LOG" $T/log.long) || exit 2
for i in "${!SRCS[@]}"; do SRCS[$i]=$(longform "${SRCS[$i]}" $T/src_$i.long) || exit 2; done
TA=$((AL + 1))
awk '$4 ~ /:[KRP]/ {print $2}' "$LOG" > $T/g.g6   # rows of the graphs with a decided case (U, D, '.', '-': no rows)
awk '$4 ~ /:K/ {print $2}' "$LOG" > $T/gk.g6
: > $T/dsrc; : > $T/ddel
if grep -q ':D' "$LOG"; then   # D cases: canonical forms of every line (LOG + sources) and of each D line's deletions
    cat "$LOG" "${SRCS[@]}" | awk '{c=$0; sub(/.* cases=/, "", c); sub(/ .*/, "", c); print $2, c}' > $T/src.raw
    cut -d' ' -f1 $T/src.raw | "$LABELG" -q > $T/src.can
    paste -d' ' $T/src.can <(cut -d' ' -f2 $T/src.raw) > $T/dsrc
    grep ':D' "$LOG" | python3 -I "$HERE/g6_deletions.py" --field 2 > $T/del.raw
    [[ ${PIPESTATUS[1]} -eq 0 ]] || { echo "verify_window_log: g6_deletions.py failed" >&2; exit 2; }
    cut -d' ' -f1 $T/del.raw | "$LABELG" -q > $T/del.can
    paste -d' ' $T/del.can <(cut -d' ' -f2- $T/del.raw) > $T/ddel
    if [[ $SUBT -gt 0 ]]; then   # every SUBT-vertex induced subgraph of the D lines (above the deletion order)
        grep ':D' "$LOG" | awk -v t=$SUBT '$1 > t + 1' | python3 -I "$HERE/g6_deletions.py" --field 2 --keep $SUBT > $T/sub.raw
        [[ ${PIPESTATUS[2]} -eq 0 ]] || { echo "verify_window_log: g6_deletions.py --keep failed" >&2; exit 2; }
        # line numbers of sub.raw count among the ':D' lines of order > SUBT + 1; map them back to all ':D' lines
        grep ':D' "$LOG" | awk -v t=$SUBT '{n++} $1 > t + 1 {m++; print m, n}' > $T/sub.map
        cut -d' ' -f1 $T/sub.raw | "$LABELG" -q > $T/sub.can
        paste -d' ' $T/sub.can <(cut -d' ' -f2 $T/sub.raw) > $T/dsub
    fi
fi
"$GM" --omega $OM --alpha $TA --list-rows $T/g.g6 > $T/rows 2> $T/gm.err \
    || { echo "verify_window_log: glue_mac --list-rows failed (rc $?): $(head -c 300 $T/gm.err)" >&2; exit 2; }
# glue_mac writes no line for a graph with no depth-0 row (its kappa is 0); it ran to completion, so a graph missing
# from $T/rows has no row
grep -F -f $T/gk.g6 -w $T/rows > $T/rowsk || true
"$PF" --kappa --omega $OM --alpha $TA --mu-cap $MUCAP --colour-clique < $T/rowsk > $T/kap 2>/dev/null
IFS=, read -ra DS <<< "$CASES"
for k in $(awk '{print $1}' "$LOG" | sort -un); do      # window verdicts per order (each applicable case)
    awk -v k=$k '$1 == k && $4 ~ /:[RP]/ {print $2}' "$LOG" > $T/g$k.g6   # only graphs with a decided case (U needs no re-check)
    [[ -s $T/g$k.g6 ]] || continue
    grep -F -f $T/g$k.g6 -w $T/rows > $T/rows$k || true
    W=""; for d in "${DS[@]}"; do [[ $k -le $((N - 1 - d)) ]] || continue
        if [[ $EXT -eq 1 ]]; then W="$W,$d:$k:$d"; else W="$W,$d:$((k + d + 1 - L)):$((L - 1))"; fi; done; W=${W#,}
    [[ -n "${VERIFY_SHOW_WINDOWS:-}" && -n "$W" ]] && echo "windows at order $k: $W" >&2   # tests: the windows passed to pool_filter
    [[ -n "$W" ]] && "$PF" --windows $W --omega $OM --alpha $TA --node-limit $NL --mu-window --demand-bounds $EXTRA < $T/rows$k > $T/win$k 2>/dev/null
done
python3 -I - "$LOG" "$T" "$N" "$CASES" "$REQD" "$REQC" <<'EOF'
import sys
log, T, N, cases = sys.argv[1], sys.argv[2], int(sys.argv[3]), [int(x) for x in sys.argv[4].split(',')]
reqd = sys.argv[5] == '1'; reqc = sys.argv[6] == '1'
dmin = min(cases); end_seen = {d: 0 for d in cases}; end_open = {d: 0 for d in cases}
refuted = {}                       # canonical g6 -> cases refuted (K, R, D) on some line
for l in open(T + '/dsrc'):
    g, cs = l.split()
    s = refuted.setdefault(g, set())
    for x in cs.split(','):
        d, c = x.split(':')
        if c in 'KRDI': s.add(int(d))   # I (implied by the line's smallest case) refutes too; checked where that line is verified
dels = {}                          # D line number (among the ':D' lines) -> canonical deletions
for l in open(T + '/ddel'):
    g, ln, v = l.split(); dels.setdefault(int(ln), []).append(g)
dline = 0; d_ok = 0; d_unchk = 0; p_unk = 0; dec_skip = 0
import os
subs = {}                          # D line number -> canonical SUBT-vertex induced subgraphs
if os.path.exists(T + '/dsub'):
    mp = dict(tuple(map(int, l.split())) for l in open(T + '/sub.map'))
    for l in open(T + '/dsub'):
        g, ln = l.split(); subs.setdefault(mp[int(ln)], []).append(g)
rowed = set(l.split()[0] for l in open(T + '/rowsk'))   # K-case graphs that have a depth-0 row
kap = {}
for l in open(T + '/kap'):
    f = l.split(); kap[f[0]] = next((x.split('=')[1] for x in f if x.startswith('kappa=')), None)
win = {}
import glob, re
for fn in glob.glob(T + '/win*'):
    for l in open(fn):
        f = l.split(); win[f[0]] = {int(x[1:].split(':')[0]): x.split('=')[1] for x in f if x.startswith('w')}
bad = 0; nl = 0; nc = 0
for l in open(log):
    f = l.split(); k = int(f[0]); g = f[1]; nl += 1
    kv = f[2].split('=')[1]; cs = dict((int(a), b) for a, b in (x.split(':') for x in f[3].split('=')[1].split(',')))
    dec = f[4].split('=')[1]
    def err(m):
        global bad; bad += 1; print(f"DISAGREE {g} (size {k}): {m}")
    applicable = [d for d in cases if k <= N - 1 - d]
    if ':D' in f[3]: dline += 1
    for d, c in cs.items():
        if d not in cases: continue          # only the cases asked for (--cases); the others are not checked
        nc += 1
        if c == '-':
            if d in applicable: err(f"case {d} marked not applicable")
        elif c == 'K':
            pk = kap.get(g)
            if pk is None and g not in rowed: pk = '0'          # no depth-0 row at all: kappa 0
            if kv.startswith('<'):   # kappa < bound proved by the incremental prefilter: the true kappa must be below it
                if pk is None or pk.endswith('+') or int(pk) >= int(kv[1:]) or int(kv[1:]) > d:
                    err(f"case {d} K: logged kappa {kv}, pool_filter {pk}")
            elif pk is None or pk.rstrip('+') != kv.rstrip('+') or kv.endswith('+') or int(kv) >= d:
                err(f"case {d} K: logged kappa {kv}, pool_filter {pk}")
        elif c == 'I':
            dl = min(cs)                          # the line's smallest case (it implies the larger ones)
            if cs.get(dl) not in ('K', 'R', 'D'): err(f"case {d} I: the smallest case {dl} is {cs.get(dl)}, not refuted")
        elif c == 'n':
            if dec != 'kept': err(f"case {d} n (not tested) on a pruned line")
            if k == N - 1 - d: err(f"case {d} n at its final order")
        elif c == 'X':
            err(f"case {d} X: dropped by a kappa threshold above d, not refuted")
        elif c in 'RP':
            got = win.get(g, {}).get(d)
            want = 'PRUNE' if c == 'R' else 'PASS'
            if c == 'P' and got == 'UNKNOWN': p_unk += 1     # a PASS refutes nothing; finding one depends on the row order
            elif got != want: err(f"case {d}: logged {c}, pool_filter {got}")
        elif c == 'U':
            pass
        elif c == '.':
            pass
        elif c == 'D':
            ds = dels.get(dline, [])
            if any(d in refuted.get(h, ()) for h in ds) or any(d in refuted.get(h, ()) for h in subs.get(dline, ())): d_ok += 1
            elif reqd: err(f"case {d} D: no one-vertex deletion with a line refuting it")
            else: d_unchk += 1
        else: err(f"case {d}: unknown code {c}")
    for d in applicable:
        if k == N - 1 - d:
            end_seen[d] += 1
            if cs.get(d) not in ('K', 'R', 'D', 'I'):
                end_open[d] += 1
                if reqc: err(f"end check: case {d} open at its final order {k} ({cs.get(d)})")
    if set(cs) <= set(cases):                # the decision depends on every case on the line: check it only then
        allrej = all(cs.get(d) in ('K', 'R', 'D', 'I') for d in applicable) and applicable
        if dec == 'pruned' and not allrej: err("pruned but some applicable case is not K/R/D/I")
        if dec == 'kept' and allrej: err("kept but every applicable case is K/R/D/I")
    else: dec_skip += 1
for d in cases:
    if end_seen[d]: print(f"end check, case {d} at order {N - 1 - d}: {end_seen[d]} lines, {end_open[d]} open")
if p_unk: print(f"P cases left UNKNOWN by pool_filter (not refutations, not disagreements): {p_unk}")
if d_ok or d_unchk: print(f"D cases: {d_ok} confirmed by a deletion's line, {d_unchk} unchecked (no deletion has a line)")
if dec_skip: print(f"decisions not checked (line has cases outside --cases): {dec_skip}")
print(f"verified {nl} lines, {nc} case checks, {bad} disagreements")
sys.exit(1 if bad else 0)
EOF
