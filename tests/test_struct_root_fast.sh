#!/bin/bash
# The fast root structure check (2026-10-25): pool_filter --struct-root-fast, extend_range_k_i --window-struct-root-fast,
# verify_window_log.sh --struct-root-fast (window_core.h max_set_fast: a bitset candidate search over rows with use
# counts, the K3,3 / B-only order-6 rules as cheap filters and a relaxed first pass for independent sets).
# Fixtures (tests/data/struct_root_fast/): case18.rows -- 17 T <= 31 case-18 end checks of quarter 2 (18:11:19): 10 the
#   root check refutes, 4 with an I5 found, 1 refuted although the relaxed rules alone allow an I5 (catches a version that
#   skips the exact pass), 2 the old check runs out of budget on (fast: one refuted, one found); case18_expected.txt
#   the fast verdicts, case18_old.txt the old ones (? = over budget); case1617.rows -- 15 case-17 windows at order 13
#   (17:11:19) and 15 case-16 windows at order 12 (16:9:19) from quarter 1's stage sample.
# (1) case 18: the fast verdicts are the expected ones (12 F, 5 found, none over budget) and equal the old check's on
#     every graph the old check finishes (run here);
# (2) cases 17 / 16: --struct-root-fast gives the same window verdicts as --struct-root on all 30;
# (3) every vertex split of the 324 order-19 ge6_5_6 witnesses with T >= 13 (297) PASSes with --struct-root-fast;
# (4) generator, cases 18, 17 at the T <= 31 settings (as tests/test_extend_window_struct_root.sh): the same graphs as
#     --window-struct-root; its log verifies with --struct-root-fast (0 disagreements); stderr names the option.
# WC=<other window_core.h> tests another copy (mutants). About 10 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}; NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/skylake_threads}; DATA=../data; D=data/struct_root_fast
T=$(mktemp -d "${TMPDIR:-/tmp}/srfast_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/kappa_core.h ../src/pool_filter.c ../src/extend_range_k_i.c $T/; cp "${WC:-../src/window_core.h}" $T/window_core.h
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -I$NB -I$T -I../src -o $T/erk $T/extend_range_k_i.c $NB/nauty.a -lm 2>/dev/null
gcc -O3 -march=x86-64-v2 -I$T -I../src -o $T/pf $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
export PF_BIN=$T/pf GM_BIN=$T/gm LABELG_BIN=$N/labelg
TO="timeout ${TEST_TIMEOUT:-1800}"
ulimit -v 4000000
sr() { awk '{for (i = 1; i <= NF; i++) if ($i ~ /^sroot=/) print $1, substr($i, 7, 1)}' | sort; }
# (1)
O="--windows 18:11:19 --omega 6 --alpha 6 --mu-window --demand-bounds --triple-prop --node-limit 1"
$TO $T/pf $O --struct-root-stats --struct-root-fast < $D/case18.rows 2>/dev/null | sr > $T/f18.txt || true
awk '$2 != "?" {print $1}' $D/case18_old.txt > $T/fin.g6
awk 'FILENAME == ARGV[1] {w[$1] = 1; next} ($1 in w)' $T/fin.g6 $D/case18.rows > $T/fin.rows
$TO $T/pf $O --struct-root-stats < $T/fin.rows 2>/dev/null | sr > $T/o18.txt || true
check "(1) case 18: fast verdicts as expected ($(awk '{print $2}' $T/f18.txt | sort | uniq -c | tr -s ' ' | tr '\n' ' ')); = the old check on the $(wc -l < $T/o18.txt) it finishes" \
    "same same" "$(cmp -s $T/f18.txt <(sort $D/case18_expected.txt) && echo same || echo differ) $(join $T/o18.txt $T/f18.txt | awk '$2 != $3 {n++} END {print (n ? "differ" : "same")}')"
# (2)
v() { awk '{print $1, $3}' | sed 's/w[0-9:]*=//' | sort; }
head -15 $D/case1617.rows > $T/c17.rows; tail -15 $D/case1617.rows > $T/c16.rows
for w in 17:11:19:c17 16:9:19:c16; do f=${w##*:}; W=${w%:*}
    $TO $T/pf --windows $W --omega 6 --alpha 6 --mu-window --demand-bounds --triple-prop --node-limit 1000 --struct-root < $T/$f.rows 2>/dev/null | v > $T/$f.old || true
    $TO $T/pf --windows $W --omega 6 --alpha 6 --mu-window --demand-bounds --triple-prop --node-limit 1000 --struct-root-fast < $T/$f.rows 2>/dev/null | v > $T/$f.fast || true
done
check "(2) cases 17 / 16: --struct-root-fast = --struct-root on all 30 windows ($(cat $T/c17.fast $T/c16.fast | awk '{print $2}' | sort | uniq -c | tr -s ' ' | tr '\n' ' '))" \
    "30 same" "$(cat $T/c17.fast $T/c16.fast | wc -l) $(cmp -s <(cat $T/c17.old $T/c16.old) <(cat $T/c17.fast $T/c16.fast) && echo same || echo differ)"
# (3)
python3 -I pool_filter_witness_splits.py $DATA/ge6_5_6/ge6_5_6_n19.g6 > $T/sp.txt
: > $T/w13.txt
for w in $(awk '$1 >= 13 {print $1":"$2":"$3}' $T/sp.txt | sort -u); do
    awk -v w=$w '$1":"$2":"$3==w {print $4}' $T/sp.txt > $T/b.g6
    $T/gm --omega 5 --alpha 6 --list-rows $T/b.g6 > $T/b.rows 2>/dev/null
    $TO $T/pf --windows $w --omega 5 --alpha 6 --node-limit 5000000 --mu-window --demand-bounds --triple-prop --struct-root-fast \
        < $T/b.rows 2>/dev/null | v >> $T/w13.txt || true
done
check "(3) all $(wc -l < $T/w13.txt) witness splits with T >= 13 PASS with --struct-root-fast" "297 0" \
    "$(wc -l < $T/w13.txt) $(grep -vc ' PASS$' $T/w13.txt || true)"
# (4)
python3 -I vertex_deletions.py < data/struct_root/planG31_q1_case18_order12_10.g6 | $N/labelg -q | sort -u > $T/seeds.g6
E="--omega 6 --alpha 5 --to 12 --save-from 12 --skip-base-check --prune-depth0 --kappa-min-at 11:16,12:16 --kappa-prune-from 11 --kappa-colour-clique --kappa-cap 20 --no-masks"
W2="--window-prune 18,17 --window-order 31 --window-prune-from 12 --window-node-limit 300"
OMP_NUM_THREADS=4 $TO $T/erk 6 $T/seeds.g6 $T/sr $E $W2 --window-struct-root > /dev/null 2>&1 || true
OMP_NUM_THREADS=4 $TO $T/erk 6 $T/seeds.g6 $T/sf $E $W2 --window-struct-root-fast --window-log $T/sf.log > $T/sf.err 2>&1 || true
g() { grep "^12 " $T/$1.g6 | cut -d' ' -f2 | sort; }
o=$($TO bash ../scripts/verify_window_log.sh $T/sf.log --order 31 --cases 18,17 --node-limit 10000000 --struct-root-fast 2>&1 | tail -1)
check "(4) generator: --window-struct-root-fast keeps the same $(g sr | wc -l) graphs as --window-struct-root; its log verifies with --struct-root-fast (0); stderr names it" \
    "same 0 yes" "$(cmp -s <(g sr) <(g sf) && echo same || echo differ) $(echo "$o" | sed -n 's/.* \([0-9]*\) disagreements.*/\1/p') $(grep -q 'struct-root-fast' $T/sf.err && echo yes || echo no)"
echo "struct root fast: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
