#!/bin/bash
# The root structure check (2026-10-23): pool_filter --struct-root, extend_range_k_i --window-struct-root and
# verify_window_log.sh --struct-root. Before the search, the K_s / I_t that A must contain (see --struct-test) are looked
# for among all candidate rows; if they are not there the window is PRUNEd.
# (1) pool_filter, targets (3,7), (3,6), T = 5, 6 (A has no edge, so an I5 is needed): the windows PRUNEd with
#     --struct-root are exactly those PRUNEd by the triple check or marked F by --struct-root-stats; some are only F;
# (2) pool_filter: every vertex split of the 324 order-19 ge6_5_6 witnesses with T >= 13 (297) PASSes with --struct-root;
# Generator, at the T <= 31 settings: case 18 (and 17), order 31, L = 20, window node limit 300, kappa >= 16; seeds = the
# one-vertex deletions of 10 order-12 case-18 end-check graphs of quarter 1 (data/struct_root/), extended to order 12:
# (3) case 18 alone: --window-triple keeps every order-12 graph; --window-struct-root drops exactly those that
#     pool_filter --struct-root-stats marks F at 18:11:19 (all of them on 2026-10-23);
# (4) cases 18, 17: --window-struct-root keeps a non-empty proper subset of --window-triple's; 2 threads = 4 threads;
# (5) its --window-log is verified with --struct-root (0 disagreements) and not without it (disagreements).
# SRC=<other extend_range_k_i.c>, WC=<other window_core.h> test other copies (mutants). About 15 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}; NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/skylake_threads}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/sroot_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/kappa_core.h ../src/pool_filter.c ../src/extend_range_k_i.c $T/; cp "${WC:-../src/window_core.h}" $T/window_core.h
if [ -n "${SRC:-}" ]; then cp "$SRC" $T/extend_range_k_i.c; fi
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -I$NB -I$T -I../src -o $T/erk $T/extend_range_k_i.c $NB/nauty.a -lm 2>/dev/null
gcc -O3 -march=x86-64-v2 -I$T -I../src -o $T/pf $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
export PF_BIN=$T/pf GM_BIN=$T/gm
TO="timeout ${TEST_TIMEOUT:-1800}"
v() { awk '{print $1, $3}' | sed 's/w[0-9:]*=//'; }
# (1)
for spec in "3 7" "3 6"; do set -- $spec
    for n in 3 4 5; do $N/geng -q $n; done > $T/all.g6
    $T/gm --omega $1 --alpha $2 --list-rows $T/all.g6 2>/dev/null | awk 'NF > 1 && NF <= 13' > $T/ra.txt
    python3 -I window_triple_ref.py $1 $2 6 3 --bu-clean < $T/ra.txt > $T/r.txt
    for t in 5 6; do P="--windows $t:0:99 --omega $1 --alpha $2 --node-limit 100000000 --triple-window"
        $T/pf $P --struct-root-stats < $T/r.txt 2>/dev/null > $T/st.txt
        $T/pf $P --struct-root < $T/r.txt 2>/dev/null | v > $T/sr.txt
        awk '{v=$3; sub(/.*=/,"",v); print $1, (v=="PRUNE" || $4 ~ /F/) ? "PRUNE" : v}' $T/st.txt > $T/exp.txt
        onlyf=$(awk '{v=$3; sub(/.*=/,"",v); if (v != "PRUNE" && $4 ~ /F/) n++} END {print n+0}' $T/st.txt)
        check "(1) ($1,$2) T = $t: --struct-root PRUNEs = triple PRUNEs + root F ($onlyf only F)" "same yes" \
            "$(cmp -s $T/exp.txt $T/sr.txt && echo same || echo differ) $([ $onlyf -ge 1 ] && echo yes || echo no)"
    done
done
# (2)
python3 -I pool_filter_witness_splits.py $DATA/ge6_5_6/ge6_5_6_n19.g6 > $T/sp.txt
: > $T/w13.txt
for w in $(awk '$1 >= 13 {print $1":"$2":"$3}' $T/sp.txt | sort -u); do
    awk -v w=$w '$1":"$2":"$3==w {print $4}' $T/sp.txt > $T/b.g6
    $T/gm --omega 5 --alpha 6 --list-rows $T/b.g6 > $T/b.rows 2>/dev/null
    $TO $T/pf --windows $w --omega 5 --alpha 6 --node-limit 5000000 --mu-window --demand-bounds --triple-prop --struct-root \
        < $T/b.rows 2>/dev/null | v >> $T/w13.txt || true
done
check "(2) all $(wc -l < $T/w13.txt) witness splits with T >= 13 PASS with --struct-root" "297 0" \
    "$(wc -l < $T/w13.txt) $(grep -vc ' PASS$' $T/w13.txt || true)"
# generator
python3 -I vertex_deletions.py < data/struct_root/planG31_q1_case18_order12_10.g6 | $N/labelg -q | sort -u > $T/seeds.g6
E="--omega 6 --alpha 5 --to 12 --save-from 12 --skip-base-check --prune-depth0 --kappa-min-at 11:16,12:16 --kappa-prune-from 11 --kappa-colour-clique --kappa-cap 20 --no-masks"
W1="--window-prune 18 --window-order 31 --window-prune-from 12 --window-node-limit 300"
W2="--window-prune 18,17 --window-order 31 --window-prune-from 12 --window-node-limit 300"
OMP_NUM_THREADS=4 $TO $T/erk 6 $T/seeds.g6 $T/tri $E $W1 --window-triple > /dev/null 2>&1
OMP_NUM_THREADS=4 $TO $T/erk 6 $T/seeds.g6 $T/sr $E $W1 --window-struct-root > /dev/null 2>&1
OMP_NUM_THREADS=4 $TO $T/erk 6 $T/seeds.g6 $T/tri2 $E $W2 --window-triple > /dev/null 2>&1
OMP_NUM_THREADS=4 $TO $T/erk 6 $T/seeds.g6 $T/sr2 $E $W2 --window-struct-root --window-log $T/sr2.log > $T/sr2.err 2>&1
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/sr2t $E $W2 --window-struct-root > /dev/null 2>&1
g() { grep "^12 " $T/$1.g6 | cut -d' ' -f2 | sort; }
g tri > $T/k.g6; $T/gm --omega 6 --alpha 6 --list-rows $T/k.g6 > $T/k.rows 2>/dev/null
$T/pf --windows 18:11:19 --omega 6 --alpha 6 --node-limit 1 --mu-window --demand-bounds --triple-prop --struct-root-stats \
    < $T/k.rows 2>/dev/null | awk '$(NF-1) !~ /F/ {print $1}' | sort > $T/notF.g6
check "(3) case 18: triple keeps $(g tri | wc -l) graphs; --window-struct-root keeps exactly those not marked F ($(wc -l < $T/notF.g6))" \
    "yes same" "$([ $(g tri | wc -l) -ge 10 ] && echo yes || echo no) $(cmp -s $T/notF.g6 <(g sr) && echo same || echo differ)"
psub=$([ -z "$(comm -23 <(g sr2) <(g tri2))" ] && [ $(g sr2 | wc -l) -gt 0 ] && [ $(g sr2 | wc -l) -lt $(g tri2 | wc -l) ] && echo yes || echo no)
check "(4) cases 18, 17: struct-root keeps $(g sr2 | wc -l) of triple's $(g tri2 | wc -l) (a non-empty proper subset); 2 threads = 4" \
    "yes same" "$psub $(cmp -s <(g sr2) <(g sr2t) && echo same || echo differ)"
o1=$($TO bash ../scripts/verify_window_log.sh $T/sr2.log --order 31 --cases 18,17 --node-limit 10000000 --struct-root 2>&1 | tail -1)
o2=$($TO bash ../scripts/verify_window_log.sh $T/sr2.log --order 31 --cases 18,17 --node-limit 1000 --triple 2>&1 | tail -1)
d1=$(echo "$o1" | sed -n 's/.* \([0-9]*\) disagreements.*/\1/p'); d2=$(echo "$o2" | sed -n 's/.* \([0-9]*\) disagreements.*/\1/p')
check "(5) the log verified with --struct-root: 0 disagreements; without it: some ($d2); stderr names the option" "0 yes yes" \
    "$d1 $([ "${d2:-0}" -gt 0 ] && echo yes || echo no) $(grep -q 'with the root structure check' $T/sr2.err && echo yes || echo no)"
echo "extend window struct root: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
