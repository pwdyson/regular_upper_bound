#!/bin/bash
# extend_range_k_i --window-quad / --window-struct (2026-10-23): pool_filter's --quad-window / --struct-test inside the
# generator's window prune. 10 spread complemented ge6_5_6_n11 seeds extended to order 12 at (6,6), kappa >= 13, window
# case d = 10, target order 23 (window 10:3:19 at order 12, its end check), L = 20, node limit 1e7. In this setting
# --window-triple alone keeps some order-12 graphs (15 of 652 on 2026-10-23), --window-struct fewer (7) and with
# --window-quad none, so every comparison below has graphs on both sides.
# (1) not vacuous: --window-triple keeps some graphs; --window-struct keeps a proper subset of them; with both options
#     a proper subset of --window-struct's;
# (2) kept by the generator = kept by pool_filter --triple-prop (+ the same options): for --window-triple on all order-12
#     graphs; for --window-struct and both options on the graphs pool_filter's triple check keeps (the others are pruned
#     by the triple check, which the new options include, at the same node limit);
# (3) --window-struct: 2 threads write the same graphs as 4;
# (4) a --window-log-every 10 log of the run with both options is verified by scripts/verify_window_log.sh --quad
#     --struct with 0 disagreements; the stderr summary names the options.
# SRC=<other extend_range_k_i.c> tests another copy (mutants). About 50 minutes (the quadruple check is the slow part).
set -e
trap 'echo "FAIL: command at line $LINENO exited $? (set -e stops the test here)"' ERR   # (2026-11-19) it failed silently before
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}; NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/skylake_threads}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/ewq_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -I$NB -I../src -o $T/erk "${SRC:-../src/extend_range_k_i.c}" $NB/nauty.a -lm 2>/dev/null
gcc -O3 -march=x86-64-v2 -I../src -o $T/pf ../src/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
export PF_BIN=$T/pf GM_BIN=$T/gm
TO="timeout ${TEST_TIMEOUT:-3600}"
cat data/seeds/ge6_5_6_n11_nr13470000_4321.g6 | cut -d' ' -f1 | head -10 | $N/complg -q > $T/seeds.g6   # fixture = awk 'NR % 13470000 == 4321' of the unsorted ge6_5_6_n11 (2026-11-07)
# kappa threshold 10 (was 13 until 2026-11-19: since the generator's guard "kappa threshold exceeds the smallest case" (case 10)
# that set is refused, rc 1, and the test printed nothing). Same counts at 10: triple 15, struct 7, both 0 (2026-11-19).
E="--omega 6 --alpha 5 --to 12 --save-from 12 --skip-base-check --prune-depth0 --kappa-min-at 12:10 --kappa-prune-from 12 --kappa-cap 20 --kappa-colour-clique --no-masks"
W="--window-prune 10 --window-order 23 --window-prune-from 12 --window-node-limit 10000000"
OMP_NUM_THREADS=4 $TO $T/erk 6 $T/seeds.g6 $T/off $E > /dev/null 2>&1
OMP_NUM_THREADS=4 $TO $T/erk 6 $T/seeds.g6 $T/tri $E $W --window-triple > /dev/null 2>&1
OMP_NUM_THREADS=4 $TO $T/erk 6 $T/seeds.g6 $T/s $E $W --window-struct > /dev/null 2>&1
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/s2 $E $W --window-struct > /dev/null 2>&1
OMP_NUM_THREADS=4 $TO $T/erk 6 $T/seeds.g6 $T/qs $E $W --window-quad --window-struct --window-log $T/qs.log --window-log-every 10 > $T/qs.err 2>&1
g() { grep "^12 " $T/$1.g6 | cut -d' ' -f2 | sort; }
nt=$(g tri | wc -l); ns=$(g s | wc -l); nq=$(g qs | wc -l)
psub() { [ -z "$(comm -23 <(g $1) <(g $2))" ] && [ $(g $1 | wc -l) -lt $(g $2 | wc -l) ] && echo yes || echo no; }
check "(1) not vacuous: triple keeps $nt of $(g off | wc -l); struct keeps a proper subset ($ns); both a proper subset of struct's ($nq)" \
    "yes yes yes" "$([ $nt -gt 0 ] && echo yes || echo no) $(psub s tri) $([ $ns -gt 0 ] && psub qs s || echo no)"
keep() { awk '{k=0; for (i=2;i<=NF;i++) if ($i ~ /^w/ && $i !~ /PRUNE/) k=1; if (k) print $1}' $1 | sort; }
g off > $T/o12.g6; $T/gm --omega 6 --alpha 6 --list-rows $T/o12.g6 > $T/o12.rows 2>/dev/null
P="--windows 10:3:19 --omega 6 --alpha 6 --node-limit 10000000 --mu-window --demand-bounds --triple-prop"
split -n l/4 -d $T/o12.rows $T/o12p_
for f in $T/o12p_0?; do $T/pf $P < $f > $f.win 2>/dev/null & done; wait
cat $T/o12p_0?.win > $T/tri.win
check "(2) --window-triple: kept by the generator = kept by pool_filter --triple-prop ($(g off | wc -l) graphs)" same \
    "$(cmp -s <(keep $T/tri.win) <(g tri) && echo same || echo differ)"
grep -wFf <(keep $T/tri.win) $T/o12.rows > $T/k.rows
$T/pf $P --struct-test < $T/k.rows > $T/s.win 2>/dev/null &
$T/pf $P --quad-window --struct-test < $T/k.rows > $T/qs.win 2>/dev/null &
wait
check "(2) --window-struct: kept by the generator = kept by pool_filter --struct-test" same \
    "$(cmp -s <(keep $T/s.win) <(g s) && echo same || echo differ)"
check "(2) --window-quad --window-struct: kept by the generator = kept by pool_filter --quad-window --struct-test" same \
    "$(cmp -s <(keep $T/qs.win) <(g qs) && echo same || echo differ)"
check "(3) --window-struct: 2 threads write the same graphs as 4" same "$(cmp -s <(g s) <(g s2) && echo same || echo differ)"
out=$($TO bash ../scripts/verify_window_log.sh $T/qs.log --order 23 --cases 10 --node-limit 10000000 --quad --struct 2>&1 | tail -1)
check "(4) the log ($(grep -c . $T/qs.log) lines) verified with --quad --struct: 0 disagreements; stderr names the options" \
    "0 yes" "$(echo "$out" | sed -n 's/.* \([0-9]*\) disagreements.*/\1/p') $(grep -q 'cases 10, triple, quad, struct' $T/qs.err && echo yes || echo no)"
echo "extend window quad: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
