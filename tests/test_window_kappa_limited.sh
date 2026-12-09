#!/bin/bash
# extend_range_k_i: window test and record for kappa-node-limited graphs (2026-11-17; the user: "fix the code so that records are
# written so that none are missing"). Before, a graph whose kappa clique search hit its node limit got no window test and no
# --window-log record (kept, extended, unrecorded): T29 q00's V1 found 2 such seeds and 7 such order-12 children. Now the window
# test runs (rows and pair table are complete) with K off (kappa only a lower bound, logged with "+").
# Fixtures: tests/data/l18/kappa_limited_seed.g6 (J?NMEC~Nx~_, a T29 q00 seed node-limited at the production limit 5e7; its 18
# order-12 children are all refuted), tests/data/l18/s18_order11.g6 (18 seeds; a build with -DKAPPA_NL=20 makes some limited).
#  (1) the limited seed at the production limit: an order-11 record exists, its kappa ends "+" below the cap, decision kept or
#      pruned by the window; every saved graph has a k record. (Fails on the old code: no order-11 record.)
#  (2) -DKAPPA_NL=20 on s18: every seed has an order-11 record; saved = k records at orders 12-14 (seeds are not re-saved); some records carry "+" below
#      the cap (limited); no K letter on a "+" line; verify_window_log.sh --L 18 re-derives the record with 0 disagreements.
set -u
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/avx2}
[ -f $NB/nauty.a ] || { echo "SKIP: no $NB/nauty.a"; exit 0; }
grep -q avx2 /proc/cpuinfo || { echo "SKIP: no AVX2"; exit 0; }
T=$(mktemp -d "${TMPDIR:-/tmp}/kappa_limited_XXXXXX"); trap 'rm -rf $T' EXIT
ulimit -v 4000000; export OMP_NUM_THREADS=1
SRC=${SRC:-../src/extend_range_k_i.c}
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -I$NB -o $T/erk "$SRC" $NB/nauty.a -lm 2> $T/b.err || { echo "FAIL: build"; cat $T/b.err; exit 1; }
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -DKAPPA_NL=20 -I$NB -o $T/erk_nl "$SRC" $NB/nauty.a -lm 2> $T/b2.err || { echo "FAIL: build NL"; cat $T/b2.err; exit 1; }
K="--omega 6 --alpha 5 --skip-base-check --prune-depth0 --kappa-colour-clique --kappa-cap 20 --no-masks"
X="--window-row-order degree --window-end-deletions --window-struct-root-fast --window-triple --window-prune-from 11 --window-seeds"
P="--window-node-limit 100000 --window-end-node-limit 1000000 --to 14 --save-from 11 --kappa-min-at 11:14,12:14,13:14,14:14 --kappa-prune-from 11 --kappa-incremental-from 11 --window-prune 14,16 --window-L 18 --window-nested --window-all-cases --window-order 29"
# records per order (non-aux) vs saved graphs per order
savedk() {   # out.g6 record: "n saved k" per order where either is non-zero
    for n in 12 13 14; do s=$(awk -v n=$n '$1 == n && NF == 2' $1 | wc -l); k=$(awk -v n=$n '$1 == n && $NF == "decision=kept"' $2 | wc -l)
        [ $s -gt 0 ] || [ $k -gt 0 ] && echo "$n $s $k"; done; return 0; }
# (1)
$T/erk 6 data/l18/kappa_limited_seed.g6 $T/o1 $K $X $P --window-log $T/r1.log > $T/r1.err 2>&1; check "(1) runs" "0" "$?"
check "(1) the limited seed has an order-11 record" "1" "$(awk '$1 == 11 && $NF != "decision=aux"' $T/r1.log | wc -l)"
check "(1) its kappa is a lower bound (\"+\", below the cap 20)" "1" "$(awk '$1 == 11 {for (i = 1; i <= NF; i++) if ($i ~ /^kappa=/) print substr($i, 7)}' $T/r1.log | awk '/\+$/ && $1 + 0 < 20' | wc -l)"
check "(1) every saved graph has a k record" "" "$(savedk $T/o1.g6 $T/r1.log | awk '$2 != $3' | tr '\n' ' ')"
check "(1) no K on a \"+\" line" "0" "$(awk '/kappa=[0-9]+\+/ && /:K/' $T/r1.log | wc -l)"
# (2)
$T/erk_nl 6 data/l18/s18_order11.g6 $T/o2 $K $X $P --window-log $T/r2.log > $T/r2.err 2>&1; check "(2) runs (KAPPA_NL 20)" "0" "$?"
check "(2) every seed has an order-11 record" "18" "$(awk '$1 == 11 && $NF != "decision=aux" {print $2}' $T/r2.log | sort -u | wc -l)"
check "(2) saved = k records at every order" "" "$(savedk $T/o2.g6 $T/r2.log | awk '$2 != $3' | tr '\n' ' ')"
check "(2) some records node-limited (\"+\" below the cap)" "1" "$(awk '{for (i = 1; i <= NF; i++) if ($i ~ /^kappa=/) print substr($i, 7)}' $T/r2.log | awk '/\+$/ && $1 + 0 < 20' | wc -l | awk '{print ($1 > 0)}')"
check "(2) no K on a \"+\" line" "0" "$(awk '/kappa=[0-9]+\+/ && /:K/' $T/r2.log | wc -l)"
bash ../scripts/verify_window_log.sh $T/r2.log --order 29 --cases 14,16 --L 18 --triple --struct-root-fast > $T/v.out 2>&1
check "(2) verifier --L 18: 0 disagreements" "0" "$(grep -o 'case checks, [0-9]* disagreements' $T/v.out | awk '{print $3}')"
echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
