#!/bin/bash
# Test for scripts/parent_route_step.sh (2026-11-02, the delta 5 parent route). Positive controls: 3 known order-18
# ge6_5_6 witnesses H with minimum degree 5 and maximum degree 14 (tests/data/parent_route/ctl_n18_mindeg5_maxdeg14.g6):
# u of degree 5, B = H - N[u] (order 12), and the batch = every one-vertex deletion P of each B (order 11, labelg); with
# windows 5:4:14 / 5:5:14, ext (5,5), glue x the 29 order-5 ge6_4_6 [5, 14]: each B is among the glued children (K lines)
# and each H (or its complement) among the completions. Decomposition check on 200 order-11 P (delta 5 windows 5:4:10 /
# 5:5:10): the kept P lines = pool_filter's non-PRUNE, EXT = rangeki's children of them, K lines = the children
# pool_filter does not PRUNE, GLUED = K count; only kept-P lines carry " rows=" (what fleet_run_output.sh collects), and
# they are batch graphs. Also: a batch the parent window prunes entirely; refusals.
set -u
cd "$(dirname "$0")"
T=$(mktemp -d "${TMPDIR:-/tmp}/prs_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
L=/usr/bin/nauty-labelg; C=/usr/bin/nauty-complg; D=data/parent_route
[ -x $L ] && [ -x $C ] || { echo "SKIP: no nauty-labelg / nauty-complg"; exit 0; }
[ -x ../bin/rangeki_sse42 ] || { echo "SKIP: no bin/rangeki_sse42"; exit 0; }
mkdir -p $T/w; cp ../scripts/parent_route_step.sh ../scripts/window_glue_step.sh $D/a5.g6 $T/w/; cp ../bin/rangeki_sse42 $T/w/rangeki
${CC:-cc} -O3 -mpopcnt -I../src -o $T/w/glue_mac ../src/glue_mac.c 2>/dev/null && ${CC:-cc} -O3 -mpopcnt -I../src -o $T/w/pool_filter ../src/pool_filter.c 2>/dev/null || { echo "FAIL: build"; exit 1; }
V3="--omega 5 --alpha 6 --node-limit 1000000 --mu-window --demand-bounds --triple-prop --quad-window"
# controls
python3 -I - $D/ctl_n18_mindeg5_maxdeg14.g6 $T/B.g6 $T/P_raw.g6 <<'PY'
import sys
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
fb = open(sys.argv[2], 'w'); fp = open(sys.argv[3], 'w')
for s in open(sys.argv[1]):
    n, adj = dec(s.strip())
    u = next(v for v in range(n) if bin(adj[v]).count('1') == 5)
    bv = [v for v in range(n) if v != u and not adj[u] >> v & 1]
    fb.write(ind(adj, bv) + '\n')
    for x in bv: fp.write(ind(adj, [v for v in bv if v != x]) + '\n')
PY
$L -q < $T/P_raw.g6 | LC_ALL=C sort -u > $T/P.g6
A14="$V3 --parent-window 5:4:14 --window 5:5:14 --ext-omega 5 --ext-alpha 5 --glue-pool a5.g6 --glue-lo 5 --glue-hi 14 --glue-aut-break"
bash $T/w/parent_route_step.sh 6 $T/P.g6 $T/c $A14 2> $T/c.err; rc=$?
check "controls: rc 0, ends DONE <batch size>" "0 DONE $(grep -c . $T/P.g6)" "$rc $(tail -1 $T/c.g6)"
awk '$1 == "K" {print $2}' $T/c.g6 | $L -q | LC_ALL=C sort -u > $T/K.can
$L -q < $T/B.g6 | LC_ALL=C sort -u > $T/B.can
check "controls: all 3 B among the glued children" "0" "$(LC_ALL=C comm -23 $T/B.can $T/K.can | grep -c .)"
awk '$1 == "C" {print $2}' $T/c.g6 | $L -q | LC_ALL=C sort -u > $T/comp.can
$L -q < $D/ctl_n18_mindeg5_maxdeg14.g6 | LC_ALL=C sort -u > $T/H.can
$C -q < $D/ctl_n18_mindeg5_maxdeg14.g6 | $L -q | LC_ALL=C sort -u > $T/Hc.can
f1=$(LC_ALL=C comm -12 $T/H.can $T/comp.can | grep -c .); f2=$(LC_ALL=C comm -12 $T/Hc.can $T/comp.can | grep -c .)
check "controls: all 3 H (or their complements) among the completions" "3" "$(( f1 > f2 ? f1 : f2 ))"
check "controls: GLUED = K lines, completions = C lines" "GLUED $(grep -c '^K ' $T/c.g6) $(grep -c '^C ' $T/c.g6)" "$(grep '^GLUED' $T/c.g6)"
# decomposition on 200 P (delta 5)
A10="$V3 --parent-window 5:4:10 --window 5:5:10 --ext-omega 5 --ext-alpha 5 --glue-pool a5.g6 --glue-lo 5 --glue-hi 10 --glue-aut-break"
cp $D/p11_200.g6 $T/p.g6
bash $T/w/parent_route_step.sh 6 $T/p.g6 $T/d $A10 2> $T/d.err; rc=$?
check "200 P: rc 0, DONE 200" "0 DONE 200" "$rc $(tail -1 $T/d.g6)"
$T/w/glue_mac --omega 5 --alpha 6 --list-rows $T/p.g6 > $T/p.rows 2> /dev/null
$T/w/pool_filter --windows 5:4:10 $V3 < $T/p.rows 2> /dev/null | awk '$0 !~ /=PRUNE/ {print $1}' > $T/pk.g6
check "200 P: kept-P lines = pool_filter 5:4:10 non-PRUNE" "same" "$(cmp -s <(awk '/ rows=/ {print $1}' $T/d.g6) $T/pk.g6 && echo same)"
$T/w/rangeki 6 $T/pk.g6 $T/x --to 12 --save-from 12 --omega 5 --alpha 5 --skip-base-check --threads 1 > /dev/null 2>&1
awk '$1 == 12 {print $2}' $T/x.g6 > $T/ch.g6
check "200 P: EXT = kept P and rangeki's children" "EXT $(grep -c . $T/pk.g6) $(grep -c . $T/ch.g6)" "$(grep '^EXT' $T/d.g6)"
$T/w/glue_mac --omega 5 --alpha 6 --list-rows $T/ch.g6 > $T/ch.rows 2> /dev/null
$T/w/pool_filter --windows 5:5:10 $V3 < $T/ch.rows 2> /dev/null | awk '$0 !~ /=PRUNE/ {print $1}' > $T/chk.g6
check "200 P: K lines = children pool_filter 5:5:10 does not PRUNE" "same" "$(cmp -s <(awk '$1 == "K" {print $2}' $T/d.g6) $T/chk.g6 && echo same)"
check "200 P: GLUED = K count" "GLUED $(grep -c . $T/chk.g6)" "$(grep '^GLUED' $T/d.g6 | cut -d' ' -f1-2)"
check "200 P: ' rows=' only on kept-P lines, all batch graphs" "0" "$(awk '/ rows=/ {print $1}' $T/d.g6 | LC_ALL=C sort | LC_ALL=C comm -23 - <(LC_ALL=C sort $T/p.g6) | grep -c .)"
# a batch the parent window prunes entirely
paste -d' ' $T/p.g6 <($T/w/pool_filter --windows 5:4:10 $V3 < $T/p.rows 2> /dev/null) | awk '$0 ~ /=PRUNE/ {print $1}' | head -20 > $T/pr.g6
bash $T/w/parent_route_step.sh 6 $T/pr.g6 $T/e $A10 2> /dev/null; rc=$?
check "all pruned: rc 0, EXT 0 0, GLUED 0 0, DONE 20" "0 EXT 0 0|GLUED 0 0|DONE 20" "$rc $(tr '\n' '|' < $T/e.g6 | sed 's/|$//')"
# refusals
bash $T/w/parent_route_step.sh 6 $T/p.g6 $T/f $V3 --window 5:5:10 --ext-omega 5 --ext-alpha 5 --glue-pool a5.g6 --glue-lo 5 --glue-hi 10 2> $T/f.err; rc=$?
check "no --parent-window: refused (rc 2)" "2" "$rc"
bash $T/w/parent_route_step.sh 6 $T/p.g6 $T/p $A10 2> /dev/null; rc=$?
check "output base = the input: refused (rc 2)" "2" "$rc"
rm $T/w/rangeki; bash $T/w/parent_route_step.sh 6 $T/p.g6 $T/g $A10 2> $T/g.err; rc=$?
check "no rangeki in the step's directory: refused (rc 2)" "2 1" "$rc $(grep -c 'rangeki missing' $T/g.err)"
# 2026-11-12: window only (no --glue-pool), eq rules (--maxreg 6, --ext-max-k 6), --merged: 300 order-11 eq6_5_5 parents
# (data/parent_route/eq655_n11_sample300.g6, every 296,375th line of the sorted order-11 list), parent window 6:4:9, children
# window 6:5:9 at (5,6). The K lines must equal a direct screen of every child (all children by rangeki, window_rows_step.sh).
cp ../bin/rangeki_sse42 $T/w/rangeki; cp ../scripts/window_rows_step.sh $T/w/   # (the check above removed rangeki)
E=$D/eq655_n11_sample300.g6; EQ="--omega 5 --alpha 6 --maxreg 6 --node-limit 100000 --mu-window --demand-bounds --triple-prop"
bash $T/w/parent_route_step.sh 6 $E $T/eq $EQ --merged --ext-omega 5 --ext-alpha 5 --ext-max-k 6 --parent-window 6:4:9 --window 6:5:9 2> $T/eq.err; rc=$?
check "window only, eq: rc 0, P kept, EXT, K lines, GLUED 0 0, DONE 300" "0 61 EXT 61 264 3 GLUED 0 0 DONE 300" \
    "$rc $(grep -c ' rows=' $T/eq.g6) $(grep '^EXT' $T/eq.g6) $(grep -c '^K ' $T/eq.g6) $(grep '^GLUED' $T/eq.g6) $(tail -1 $T/eq.g6)"
$T/w/rangeki 6 $E $T/gen --to 12 --save-from 12 --omega 5 --alpha 5 --max-k 6 --skip-base-check --threads 1 > $T/gen.err 2>&1
awk '$1 == 12 {print $2}' $T/gen.g6 | LC_ALL=C sort -u > $T/ch.g6
bash $T/w/window_rows_step.sh 6 $T/ch.g6 $T/dir $EQ --merged --window 6:5:9 2> /dev/null
check "window only: K lines = the direct screen of all $(wc -l < $T/ch.g6) children" "same" \
    "$(cmp -s <(awk '$1 == "K" {print $2}' $T/eq.g6 | LC_ALL=C sort) <(awk '$1 != "DONE" {print $1}' $T/dir.g6 | LC_ALL=C sort) && echo same || echo differ)"
bash $T/w/parent_route_step.sh 6 $E $T/eq2 $EQ --merged --ext-omega 5 --ext-alpha 5 --parent-window 6:4:9 --window 6:5:9 --glue-pool a5.g6 --glue-lo 5 --glue-hi 10 2> $T/eq2.err; rc=$?
check "--merged with --glue-pool: refused (rc 2)" "2" "$rc"
echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
