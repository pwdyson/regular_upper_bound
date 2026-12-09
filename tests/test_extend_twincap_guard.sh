#!/bin/bash
# extend_range_k_i twin-cap guard (2026-11-14; Fable prune review A1; plans/ge66_degrees.md "twincap"). kappa weighs a
# self-compatible row by its twin count capped at MUCAP (14; --kappa-mu-cap C for tests), so "kappa < d" proves nothing
# for d > C once a weight is at the cap. The guard: no K refutation, no --kappa-min-at drop and no incremental-prefilter
# drop for a threshold above the cap unless every weight is below it. Fixture: 20 order-11 ge6_5_6 seeds (head of the T29
# pilot's seeds_in.g6), grown to order 12 at T31-style options with case 16, at --kappa-mu-cap 2 (weights hit the cap often):
#  (1) the guard fires on all three paths (its counters > 0);
#  (2) every K for case 16 in the log is proven: pool_filter --kappa --mu-cap 2 gives that graph maxmu < 2 and kappa < 16;
#  (3) the mutant build (-DTWINCAP_GUARD_OFF = the code before the guard) logs K for graphs with maxmu >= 2 (so (2) bites);
#  (4) the guarded build keeps every order-12 graph the mutant keeps (it only refutes less);
#  (5) at the production cap 14 the guarded and mutant builds give byte-identical logs and outputs (no change on this data).
set -u
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/avx2}
[ -f $NB/nauty.a ] || { echo "SKIP: no $NB/nauty.a"; exit 0; }
grep -q avx2 /proc/cpuinfo || { echo "SKIP: no AVX2"; exit 0; }
T=$(mktemp -d "${TMPDIR:-/tmp}/twincap_test_XXXXXX"); trap 'rm -rf $T' EXIT
ulimit -v 4000000
SRC=${SRC:-../src/extend_range_k_i.c}
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -I$NB -o $T/erk "$SRC" $NB/nauty.a -lm 2> $T/b1.err || { echo "FAIL: build"; cat $T/b1.err; exit 1; }
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -DTWINCAP_GUARD_OFF -I$NB -o $T/mut "$SRC" $NB/nauty.a -lm 2> $T/b2.err || { echo "FAIL: build mutant"; exit 1; }
gcc -O3 -march=x86-64-v2 -I../src -o $T/pf ../src/pool_filter.c && gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c || { echo "FAIL: build pf/gm"; exit 1; }
cp data/twincap/s20_order11.g6 $T/s.g6
K="--omega 6 --alpha 5 --skip-base-check --prune-depth0 --kappa-colour-clique --kappa-cap 20 --no-masks --threads 1"
W="--to 12 --save-from 11 --kappa-min-at 11:16,12:16 --kappa-prune-from 11 --kappa-incremental-from 11 --window-prune 16 --window-order 30 --window-triple --window-node-limit 300 --window-end-node-limit 10000 --window-prune-from 11 --window-seeds"
run() { "$T/$1" 6 $T/s.g6 $T/o_$2 $K $W $3 --window-log $T/l_$2.log > $T/e_$2.txt 2>&1; }
run erk g2 "--kappa-mu-cap 2"; rg=$?
run mut m2 "--kappa-mu-cap 2"; rm=$?
check "runs at --kappa-mu-cap 2 succeed" "0 0" "$rg $rm"
c=$(grep 'Twin-cap guard:' $T/e_g2.txt | awk '{ print ($3 > 0) + ($6 > 0) + ($9 > 0) }')
check "(1) guard fires on the K, kappa-threshold and prefilter paths" "3" "$c"
# maxmu / kappa at cap 2 of every graph logged with 16:K
kcheck() {   # log -> "proven unproven"
    awk '$0 ~ /16:K/ && $3 != "kappa=0" { print $2 }' "$1" | sort -u > $T/k.g6
    $T/gm --omega 6 --alpha 6 --list-rows $T/k.g6 2> /dev/null | $T/pf --kappa --omega 6 --alpha 6 --mu-cap 2 --colour-clique 2> /dev/null \
        | awk '{ for (i = 2; i <= NF; i++) { split($i, a, "="); v[a[1]] = a[2] } if (v["maxmu"] < 2 && v["kappa"] < 16) p++; else u++ }
               END { print p + 0, u + 0 }'
}
read -r gp gu <<< "$(kcheck $T/l_g2.log)"
check "(2) guarded: every case-16 K proven (maxmu < 2, kappa < 16)" "0" "$gu"
read -r mp mu <<< "$(kcheck $T/l_m2.log)"
check "(3) mutant: some case-16 K unproven (the check bites)" "1" "$([ "$mu" -gt 0 ] && echo 1 || echo 0)"
awk '$1 == 12 { print $2 }' $T/o_g2.g6 | sort -u > $T/g12; awk '$1 == 12 { print $2 }' $T/o_m2.g6 | sort -u > $T/m12
check "(4) guarded keeps every order-12 graph the mutant keeps, and more" "0 1" "$(comm -13 $T/g12 $T/m12 | wc -l) $([ $(wc -l < $T/g12) -gt $(wc -l < $T/m12) ] && echo 1 || echo 0)"
run erk g14 ""; run mut m14 ""
check "(5) production cap 14: guarded = mutant (log and output byte-identical)" "same same" "$(cmp -s $T/l_g14.log $T/l_m14.log && echo same) $(cmp -s $T/o_g14.g6 $T/o_m14.g6 && echo same)"
check "--kappa-mu-cap out of range refused" "1" "$("$T/erk" 6 $T/s.g6 $T/o_bad $K $W --kappa-mu-cap 0 > /dev/null 2>&1; echo $?)"
echo "twincap guard: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
