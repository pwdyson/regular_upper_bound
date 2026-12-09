#!/bin/bash
# extend_range_k_i --window-prune (2026-10-17): the direct-B window test inside the generator, on its own rows and pair table.
# 10 spread complemented ge6_5_6_n11 seeds extended to order 13 at target (6,6) with kappa >= 14 from order 12; window
# cases d = 15, 14 (the stricter first, so a "prune if ANY case fails" bug shows), target order N = 33, L = 20 (windows 14:k+15-20:19 and 15:k+16-20:19 at order k), node limit 1e7 (at a
# lower limit the generator and pool_filter, whose rows come in different orders, can differ on UNKNOWN cases).
# (1) the graphs written with --window-prune are a subset of those written without it, and some are pruned, some kept;
# (2) at order 12 (the first pruned order, so both runs see the same graphs): kept with --window-prune exactly when
#     pool_filter (same options and node limit) has some window case not PRUNE;
# (3) every order-13 graph kept is also kept by pool_filter's window test;
# (4) 4 threads write the same graphs as 1; (5) --window-triple prunes at least as much and agrees with pool_filter
#     --triple-prop at order 12; (6) --window-prune without --window-order or kappa thresholds is refused.
# SRC=<other extend_range_k_i.c> tests another copy (mutants). About 3 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}; NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/skylake_threads}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/ewp_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -I$NB -I../src -o $T/erk "${SRC:-../src/extend_range_k_i.c}" $NB/nauty.a -lm 2>/dev/null
gcc -O3 -march=x86-64-v2 -I../src -o $T/pf ../src/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
TO="timeout ${TEST_TIMEOUT:-900}"
cat data/seeds/ge6_5_6_n11_nr13470000_4321.g6 | cut -d' ' -f1 | head -10 | $N/complg -q > $T/seeds.g6   # fixture = awk 'NR % 13470000 == 4321' of the unsorted ge6_5_6_n11 (2026-11-07)
E="--omega 6 --alpha 5 --to 13 --save-from 12 --skip-base-check --prune-depth0 --kappa-min-at 12:14,13:14 --kappa-prune-from 12 --kappa-cap 20 --kappa-colour-clique --no-masks"
W="--window-prune 15,14 --window-order 33 --window-prune-from 12 --window-node-limit 10000000"   # high: every graph decided, so the row order does not matter
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/seeds.g6 $T/off $E > $T/off.err 2>&1
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/seeds.g6 $T/on $E $W > $T/on.err 2>&1
OMP_NUM_THREADS=4 $TO $T/erk 6 $T/seeds.g6 $T/on4 $E $W > $T/on4.err 2>&1
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/seeds.g6 $T/tri $E $W --window-triple > $T/tri.err 2>&1
g() { grep "^$2 " $T/$1.g6 | cut -d' ' -f2 | sort; }
sub=1; for k in 12 13; do [ -z "$(comm -23 <(g on $k) <(g off $k))" ] || sub=0; done
check "written with --window-prune is a subset of written without (orders 12, 13); some pruned, some kept" "1 yes yes" \
    "$sub $([ $(g off 12 | wc -l) -gt $(g on 12 | wc -l) ] && echo yes) $([ $(g on 12 | wc -l) -gt 0 ] && echo yes)"
# pool_filter on the order-12 graphs of the plain run
keep() { awk '{k=0; for (i=2;i<=NF;i++) if ($i ~ /^w/ && $i !~ /PRUNE/) k=1; if (k) print $1}' $1 | sort; }
g off 12 > $T/o12.g6; $T/gm --omega 6 --alpha 6 --list-rows $T/o12.g6 > $T/o12.rows 2>/dev/null
$T/pf --windows 14:7:19,15:8:19 --omega 6 --alpha 6 --node-limit 10000000 --mu-window --demand-bounds < $T/o12.rows > $T/o12.win 2>/dev/null
check "order 12: kept by the generator = kept by pool_filter's window test ($(g off 12 | wc -l) graphs)" same \
    "$(cmp -s <(keep $T/o12.win) <(g on 12) && echo same)"
g on 13 > $T/n13.g6; $T/gm --omega 6 --alpha 6 --list-rows $T/n13.g6 > $T/n13.rows 2>/dev/null
$T/pf --windows 14:8:19,15:9:19 --omega 6 --alpha 6 --node-limit 10000000 --mu-window --demand-bounds < $T/n13.rows > $T/n13.win 2>/dev/null
check "order 13: every graph kept by the generator is kept by pool_filter" same \
    "$(cmp -s <(keep $T/n13.win) <(g on 13) && echo same)"
check "4 threads write the same graphs as 1" "same same" \
    "$(cmp -s <(g on 12) <(g on4 12) && echo same) $(cmp -s <(g on 13) <(g on4 13) && echo same)"
$T/pf --windows 14:7:19,15:8:19 --omega 6 --alpha 6 --node-limit 10000000 --mu-window --demand-bounds --triple-prop < $T/o12.rows > $T/t12.win 2>/dev/null
check "--window-triple: a subset of --window-prune, and order 12 = pool_filter --triple-prop" "1 same" \
    "$([ -z "$(comm -23 <(g tri 12) <(g on 12))" ] && echo 1 || echo 0) $(cmp -s <(keep $T/t12.win) <(g tri 12) && echo same)"
# a single case d = 13 with kappa >= 13: graphs whose kappa is exactly d and that pass the window must be kept
E2="--omega 6 --alpha 5 --to 12 --save-from 12 --skip-base-check --prune-depth0 --kappa-min-at 12:13 --kappa-prune-from 12 --kappa-cap 20 --kappa-colour-clique --no-masks"
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/seeds.g6 $T/off2 $E2 > /dev/null 2>&1
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/seeds.g6 $T/on2 $E2 --window-prune 13 --window-order 33 --window-prune-from 12 --window-node-limit 10000000 > /dev/null 2>&1
g off2 12 > $T/o2.g6; $T/gm --omega 6 --alpha 6 --list-rows $T/o2.g6 > $T/o2.rows 2>/dev/null
$T/pf --windows 13:6:19 --omega 6 --alpha 6 --node-limit 10000000 --mu-window --demand-bounds < $T/o2.rows > $T/o2.win 2>/dev/null
check "single case d = 13 (kappa >= 13): kept by the generator = kept by pool_filter, some with kappa exactly 13" "same yes" \
    "$(cmp -s <(keep $T/o2.win) <(g on2 12) && echo same) $([ $(grep '^12 ' $T/on2.g6 | grep -c 'kappa=13\b') -gt 0 ] && echo yes)"
rc1=0; $T/erk 6 $T/seeds.g6 $T/bad1 $E --window-prune 14 > /dev/null 2>&1 || rc1=$?
rc2=0; $T/erk 6 $T/seeds.g6 $T/bad2 --omega 6 --alpha 5 --to 12 --skip-base-check --window-prune 14 --window-order 33 > /dev/null 2>&1 || rc2=$?
check "refused: --window-prune without --window-order; without kappa thresholds" "1 1" "$rc1 $rc2"
echo "extend window prune: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
