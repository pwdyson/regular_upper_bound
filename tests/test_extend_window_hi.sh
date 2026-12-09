#!/bin/bash
# extend_range_k_i --window-hi H (2026-11-02): the window prune's upper degree bound min(L - 1, H). N = 18, minimum degree
# 4, maximum <= 10: --window-order 18 --window-L 14 --window-hi 10, case 4, so the windows are 4:2:10 (order 11) and 4:3:10
# (order 12). On 100 order-11 ge6_5_5 seeds (tests/data/parent_route/p11_100.g6), extension to order 12 at (5,5) with
# --window-seeds: (1) the kept order-12 graphs = the children (same extension, no window) of the seeds pool_filter keeps at
# 4:2:10, then those children pool_filter keeps at 4:3:10 (pool_filter with the window prune's flags: --mu-window
# --clique-bound --demand-bounds, node limit 1e6; up to isomorphism); (2) --window-hi 13 (= L - 1) and --window-hi 20 give the
# same output as no --window-hi; (3) --window-hi 10 keeps fewer graphs than no --window-hi (the bound bites).
set -u
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/sse42}; L=/usr/bin/nauty-labelg
[ -f $NB/nauty.a ] && [ -x $L ] || { echo "SKIP: no $NB/nauty.a or nauty-labelg"; exit 0; }
T=$(mktemp -d "${TMPDIR:-/tmp}/ewh_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -mpopcnt -msse4.2 -DUSE_SSE42 -I$NB -I../src -o $T/erk "${SRC:-../src/extend_range_k_i.c}" $NB/nauty.a -lm 2> /dev/null || { echo "FAIL: build"; exit 1; }
gcc -O3 -march=x86-64-v2 -I../src -o $T/pf ../src/pool_filter.c && gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c || { echo "FAIL: build pf/gm"; exit 1; }
cp data/parent_route/p11_100.g6 $T/s.g6
E="--omega 5 --alpha 5 --to 12 --save-from 12 --skip-base-check --threads 1"
W="--prune-depth0 --kappa-min 4 --kappa-cap 4 --kappa-prune-from 11 --window-prune 4 --window-order 18 --window-L 14 --window-prune-from 11 --window-seeds --window-node-limit 1000000"
PF="--omega 5 --alpha 6 --mu-window --clique-bound --demand-bounds --node-limit 1000000"
can() { awk '$1 == 12 {print $2}' $1 | $L -q 2> /dev/null | sort -u; }
$T/erk 6 $T/s.g6 $T/w10 $E $W --window-hi 10 > $T/w10.err 2>&1
can $T/w10.g6 > $T/w10.can
# independent: pool_filter on the seeds, plain extension of the kept, pool_filter on the children
$T/gm --omega 5 --alpha 6 --list-rows $T/s.g6 > $T/s.rows 2> /dev/null
$T/pf --windows 4:2:10 $PF < $T/s.rows 2> /dev/null | awk '$0 !~ /=PRUNE/ {print $1}' > $T/sk.g6
$T/erk 6 $T/sk.g6 $T/ch $E > /dev/null 2>&1; awk '$1 == 12 {print $2}' $T/ch.g6 > $T/ch12.g6
$T/gm --omega 5 --alpha 6 --list-rows $T/ch12.g6 > $T/ch.rows 2> /dev/null
$T/pf --windows 4:3:10 $PF < $T/ch.rows 2> /dev/null | awk '$0 !~ /=PRUNE/ {print $1}' | $L -q 2> /dev/null | sort -u > $T/ind.can
check "--window-hi 10: kept order-12 graphs = pool_filter 4:2:10 on the seeds, extension, pool_filter 4:3:10 (up to isomorphism)" "same" "$(cmp -s $T/w10.can $T/ind.can && echo same)"
check "some kept, some pruned" "yes" "$( [ -s $T/w10.can ] && [ $(grep -c . $T/w10.can) -lt $(grep -c . $T/ch12.g6) ] && echo yes)"
$T/erk 6 $T/s.g6 $T/w0 $E $W > /dev/null 2>&1
$T/erk 6 $T/s.g6 $T/w13 $E $W --window-hi 13 > /dev/null 2>&1
$T/erk 6 $T/s.g6 $T/w20 $E $W --window-hi 20 > /dev/null 2>&1
check "--window-hi 13 (= L - 1) and 20: output identical to no --window-hi" "same same" "$(cmp -s $T/w0.g6 $T/w13.g6 && echo same) $(cmp -s $T/w0.g6 $T/w20.g6 && echo same)"
check "--window-hi 10 keeps fewer than no --window-hi" "yes" "$( [ $(grep -c . $T/w10.can) -lt $(can $T/w0.g6 | grep -c .) ] && echo yes)"
check "the run reports 'hi 10'" "1" "$(grep -c 'Window prune (order 18, L 14, hi 10' $T/w10.err)"
echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
