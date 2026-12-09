#!/bin/bash
# Test for scripts/ext_window_step.sh (2026-11-03; N = 18 minimum degree d, the window inside extend_range_k_i).
# Positive controls (maximum degree 14, so --max-degree 14): 3 known order-18 ge6_5_6 witnesses H with minimum degree 5
# (one level: B = H - N[u] of order 12; the batch = every one-vertex deletion of each B) and 3 with minimum degree 4 (two
# levels: B of order 13; the batch = every two-vertex deletion, labelg, distinct): each B among the glued graphs (K lines),
# each H (or its complement) among the completions. Decomposition on 100 order-11 seeds (delta 5, --max-degree 10): EXT =
# extend_range_k_i with the same window options run by hand; K lines = those graphs pool_filter 5:5:10 (V3) does not
# PRUNE; GLUED = K count; DONE = batch size. Also: a batch pruned entirely; refusals.
set -u
cd "$(dirname "$0")"
export LC_ALL=C
T=$(mktemp -d "${TMPDIR:-/tmp}/ews_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
L=/usr/bin/nauty-labelg; C=/usr/bin/nauty-complg; D=data/parent_route; NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/sse42}
[ -x $L ] && [ -x $C ] && [ -f $NB/nauty.a ] || { echo "SKIP: no nauty-labelg / nauty-complg / $NB/nauty.a"; exit 0; }
mkdir -p $T/w; cp ../scripts/ext_window_step.sh ../scripts/window_glue_step.sh $D/a5.g6 $D/a4.g6 $T/w/
gcc -O3 -mpopcnt -msse4.2 -DUSE_SSE42 -I$NB -I../src -o $T/w/rangeki ../src/extend_range_k_i.c $NB/nauty.a -lm 2> /dev/null \
  && ${CC:-cc} -O3 -mpopcnt -I../src -o $T/w/glue_mac ../src/glue_mac.c 2> /dev/null \
  && ${CC:-cc} -O3 -mpopcnt -I../src -o $T/w/pool_filter ../src/pool_filter.c 2> /dev/null || { echo "FAIL: build"; exit 1; }
V3="--omega 5 --alpha 6 --node-limit 1000000 --mu-window --demand-bounds --triple-prop --quad-window"
mk() {   # mk <witness file> <degree> <deletions> <B out> <batch out>
python3 -I - "$@" <<'PY'
import sys, itertools
def dec(s):
    n = ord(s[0]) - 63; adj = [0] * n; bits = []
    for ch in s[1:]:
        v = ord(ch) - 63; bits += [(v >> (5 - i)) & 1 for i in range(6)]
    k = 0
    for j in range(1, n):
        for i in range(j):
            if bits[k]: adj[i] |= 1 << j; adj[j] |= 1 << i
            k += 1
    return n, adj
def enc(n, adj):
    bits = [(adj[i] >> j) & 1 for j in range(1, n) for i in range(j)]
    bits += [0] * (-len(bits) % 6)
    return chr(n + 63) + ''.join(chr(63 + int(''.join(map(str, bits[i:i + 6])), 2)) for i in range(0, len(bits), 6))
def ind(adj, vs):
    ix = {v: i for i, v in enumerate(vs)}; out = [0] * len(vs)
    for v in vs:
        for w in vs:
            if adj[v] >> w & 1: out[ix[v]] |= 1 << ix[w]
    return enc(len(vs), out)
src, deg, dels, fb, fp = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]), open(sys.argv[4], 'w'), open(sys.argv[5], 'w')
for s in open(src):
    n, adj = dec(s.strip())
    u = next(v for v in range(n) if bin(adj[v]).count('1') == deg)
    bv = [v for v in range(n) if v != u and not adj[u] >> v & 1]
    fb.write(ind(adj, bv) + '\n')
    for xs in itertools.combinations(bv, dels): fp.write(ind(adj, [v for v in bv if v not in xs]) + '\n')
PY
}
ctl() {   # ctl <name> <witness file> <degree> <deletions> <pool>
  mk $2 $3 $4 $T/$1_B.g6 $T/$1_raw.g6; $L -q < $T/$1_raw.g6 | sort -u > $T/$1_P.g6
  bash $T/w/ext_window_step.sh 6 $T/$1_P.g6 $T/$1 --case $3 --target-order 18 --max-degree 14 --window-from 11 $V3 \
       --ext-omega 5 --ext-alpha 5 --glue-pool $5 --glue-lo $3 --glue-hi 14 --glue-aut-break 2> $T/$1.err; rc=$?
  check "$1: rc 0, ends DONE <batch size>" "0 DONE $(grep -c . $T/$1_P.g6)" "$rc $(tail -1 $T/$1.g6)"
  awk '$1 == "K" {print $2}' $T/$1.g6 | $L -q | sort -u > $T/$1_K.can; $L -q < $T/$1_B.g6 | sort -u > $T/$1_B.can
  check "$1: all 3 B among the glued graphs" "0" "$(comm -23 $T/$1_B.can $T/$1_K.can | grep -c .)"
  awk '$1 == "C" {print $2}' $T/$1.g6 | $L -q | sort -u > $T/$1_comp.can
  f1=$($L -q < $2 | sort -u | comm -12 - $T/$1_comp.can | grep -c .); f2=$($C -q < $2 | $L -q | sort -u | comm -12 - $T/$1_comp.can | grep -c .)
  check "$1: all 3 H (or complements) among the completions" "3" "$(( f1 > f2 ? f1 : f2 ))"
}
ctl d5 $D/ctl_n18_mindeg5_maxdeg14.g6 5 1 a5.g6
ctl d4 $D/ctl_n18_mindeg4_maxdeg14.g6 4 2 a4.g6
# decomposition, delta 5, maximum degree 10
cp $D/p11_100.g6 $T/p.g6
A10="--case 5 --target-order 18 --max-degree 10 --window-from 11 $V3 --ext-omega 5 --ext-alpha 5 --glue-pool a5.g6 --glue-lo 5 --glue-hi 10 --glue-aut-break"
bash $T/w/ext_window_step.sh 6 $T/p.g6 $T/e $A10 2> $T/e.err; rc=$?
check "100 seeds: rc 0, DONE 100" "0 DONE 100" "$rc $(tail -1 $T/e.g6)"
$T/w/rangeki 6 $T/p.g6 $T/x --to 12 --save-from 12 --omega 5 --alpha 5 --skip-base-check --threads 1 --prune-depth0 --kappa-min 5 --kappa-cap 5 \
  --kappa-prune-from 11 --window-prune 5 --window-order 18 --window-L 13 --window-hi 10 --window-prune-from 11 --window-seeds --window-node-limit 1000000 > /dev/null 2>&1
awk '$1 == 12 {print $2}' $T/x.g6 > $T/x12.g6
check "100 seeds: EXT = seeds and rangeki's order-12 output by hand" "EXT 100 $(grep -c . $T/x12.g6)" "$(grep '^EXT' $T/e.g6)"
$T/w/glue_mac --omega 5 --alpha 6 --list-rows $T/x12.g6 > $T/x12.rows 2> /dev/null
$T/w/pool_filter --windows 5:5:10 $V3 < $T/x12.rows 2> /dev/null | awk '$0 !~ /=PRUNE/ {print $1}' > $T/xk.g6
check "100 seeds: K lines = the graphs pool_filter 5:5:10 (V3) keeps (as sets: the step's incremental tables may change the order)" "same" "$(cmp -s <(awk '$1 == "K" {print $2}' $T/e.g6 | sort) <(sort $T/xk.g6) && echo same)"
check "100 seeds: GLUED = K count; no ' rows=' lines" "GLUED $(grep -c . $T/xk.g6) 0" "$(grep '^GLUED' $T/e.g6 | cut -d' ' -f1-2) $(grep -c ' rows=' $T/e.g6)"
# a batch pruned entirely: --max-degree 5 (no order-12 graph fits). Was --max-degree 4 until 2026-11-19: since the generator's
# guard "case exceeds the window's upper bound" (case 5 > min(L - 1, --window-hi) = 4) that setting is refused (rc 1).
bash $T/w/ext_window_step.sh 6 $T/p.g6 $T/z ${A10/--max-degree 10/--max-degree 5} 2> /dev/null; rc=$?
check "all pruned: rc 0, EXT 100 0, GLUED 0 0, DONE 100" "0 EXT 100 0|GLUED 0 0|DONE 100" "$rc $(tr '\n' '|' < $T/z.g6 | sed 's/|$//')"
# refusals
bash $T/w/ext_window_step.sh 6 $T/p.g6 $T/r1 ${A10/--case 5 /} 2> /dev/null; check "no --case: refused (rc 2)" "2" "$?"
bash $T/w/ext_window_step.sh 6 $T/p.g6 $T/r2 ${A10/--case 5/--case 6} 2> $T/r2.err; check "B order not above the seed order: refused (rc 2)" "2 1" "$? $(grep -c 'not above the seed order' $T/r2.err)"
bash $T/w/ext_window_step.sh 6 $T/p.g6 $T/p $A10 2> /dev/null; check "output base = the input: refused (rc 2)" "2" "$?"
rm $T/w/rangeki; bash $T/w/ext_window_step.sh 6 $T/p.g6 $T/r3 $A10 2> $T/r3.err; check "no rangeki: refused (rc 2)" "2 1" "$? $(grep -c 'rangeki missing' $T/r3.err)"
echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
