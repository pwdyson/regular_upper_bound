#!/bin/bash
# extend_range_k_i --window-log and scripts/verify_window_log.sh (2026-10-17; the certificate record asked for by the audit,
# chatgpt_ideas30 (b)). 10 spread complemented ge6_5_6_n11 seeds to order 13 at (6,6), kappa >= 14, window cases 15, 14,
# order 33:
# (1) the full log (node limit 1e7) is verified by pool_filter with 0 disagreements, and covers every tested graph;
# (2) --window-log-every 3 writes a subset of the full log;
# (3) node limit 1000 (UNKNOWNs injected), re-checked at node limit 1e7: every R / P decided at the low limit is confirmed
#     and every pruned graph has only K / R cases (no UNKNOWN turned into a rejection); UNKNOWNs occur. (At the same low
#     limit the verifier, whose rows come in a different order, may leave cases UNKNOWN that the generator decided.)
# (4) corrupted logs are caught: an R turned into P; a K with a wrong kappa; a pruned decision turned into kept.
# SRC=<other extend_range_k_i.c> tests another copy (mutants). About 4 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}; NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/skylake_threads}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/wlog_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -I$NB -I../src -o $T/erk "${SRC:-../src/extend_range_k_i.c}" $NB/nauty.a -lm 2>/dev/null
gcc -O3 -march=x86-64-v2 -I../src -o $T/pf ../src/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
export PF_BIN=$T/pf GM_BIN=$T/gm
TO="timeout ${TEST_TIMEOUT:-900}"
cat data/seeds/ge6_5_6_n11_nr13470000_4321.g6 | cut -d' ' -f1 | head -10 | $N/complg -q > $T/seeds.g6   # fixture = awk 'NR % 13470000 == 4321' of the unsorted ge6_5_6_n11 (2026-11-07)
E="--omega 6 --alpha 5 --to 13 --save-from 12 --skip-base-check --prune-depth0 --kappa-min-at 12:14,13:14 --kappa-prune-from 12 --kappa-cap 20 --kappa-colour-clique --no-masks"
W="--window-prune 15,14 --window-order 33 --window-prune-from 12"
V="--order 33 --cases 15,14"
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/a $E $W --window-node-limit 10000000 --window-log $T/full.log > $T/a.err 2>&1
tested=$(sed -n '/^Window prune/,/^Elapsed/p' $T/a.err | awk '/size/{s+=$3} END{print s+0}')
out=$($TO bash ../scripts/verify_window_log.sh $T/full.log $V --node-limit 10000000 2>&1 | tail -1)
check "full log: every tested graph logged ($tested), pool_filter re-check 0 disagreements" "$tested 0" \
    "$(wc -l < $T/full.log) $(sed -n 's/.*, \([0-9]*\) disagreements/\1/p' <<< "$out")"
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/b $E $W --window-node-limit 10000000 --window-log $T/s3.log --window-log-every 3 > /dev/null 2>&1
check "--window-log-every 3: a non-empty proper subset of the full log" "yes yes" \
    "$([ -z "$(comm -23 <(sort $T/s3.log) <(sort $T/full.log))" ] && echo yes) $([ $(wc -l < $T/s3.log) -gt 0 ] && [ $(wc -l < $T/s3.log) -lt $(wc -l < $T/full.log) ] && echo yes)"
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/c $E $W --window-node-limit 1000 --window-log $T/low.log > /dev/null 2>&1
out=$($TO bash ../scripts/verify_window_log.sh $T/low.log $V --node-limit 10000000 2>&1 | tail -1)   # re-checked at a high limit: every decided case confirmed
check "node limit 1000: UNKNOWNs occur, every pruned graph has only K/R cases, re-check 0 disagreements" "yes 0" \
    "$([ $(grep -c ':U' $T/low.log) -gt 0 ] && echo yes) $(sed -n 's/.*, \([0-9]*\) disagreements/\1/p' <<< "$out")"
r1=$(grep -n 'cases=15:R' $T/full.log | head -1 | cut -d: -f1); sed "${r1}s/cases=15:R/cases=15:P/" $T/full.log > $T/x1.log
r2=$(grep -n ':K' $T/full.log | head -1 | cut -d: -f1); sed -E "${r2}s/kappa=([0-9]+) /kappa=99 /" $T/full.log > $T/x2.log
r3=$(grep -n 'decision=pruned' $T/full.log | head -1 | cut -d: -f1); sed "${r3}s/decision=pruned/decision=kept/" $T/full.log > $T/x3.log
c=0; for x in x1 x2 x3; do rc=0; $TO bash ../scripts/verify_window_log.sh $T/$x.log $V --node-limit 10000000 > /dev/null 2>&1 || rc=$?; [ $rc = 1 ] && c=$((c+1)); done
check "corrupted logs caught (R->P, wrong kappa on a K case, pruned->kept)" 3 "$c"
echo "window log: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
