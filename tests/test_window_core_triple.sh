#!/bin/bash
# window_core.h triple-level window check (pool_filter --triple-window / --triple-prop, 2026-10-17).
# (1) Against an independent brute force (tests/window_triple_ref.py: every multiset of T rows, every pair / triple of
#     adjacency choices, the whole graph B + u + the A vertices checked subset by subset) on all graphs of orders 4-6
#     with B + u clean, targets (3,4) and (3,5), T = 3-5, window T:0:99: identical verdicts for --triple-window and
#     --triple-prop; not vacuous: graphs that the pairwise test PASSes and the triple check PRUNEs occur.
# (2) Soundness on real graphs: every 8th vertex split of the 324 known order-19 ge6_5_6 witnesses stays PASS with
#     --mu-window --demand-bounds --triple-prop (all 6,156 were checked 2026-10-17).
# (3) On a (6,6) sample (complemented ge6_5_6_n10, window 9:9:10): the triple options never turn a PRUNE of the pairwise
#     test into PASS/UNKNOWN, and --triple-prop agrees with --triple-window on every graph both decide.
# WC=<other window_core.h> or SRC=<other pool_filter.c> tests another copy (mutants). About 5 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/wc_tri_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/kappa_core.h ../src/rows_core.h $T/; cp "${WC:-../src/window_core.h}" $T/window_core.h; cp "${SRC:-../src/pool_filter.c}" $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -I$T -o $T/pf $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
TO="timeout ${TEST_TIMEOUT:-600}"
verd() { grep -oE 'w[0-9:]+=[A-Z]+' $1 | sed 's/.*=//'; }
# (1) brute-force reference
ok=0; tot=0; okp=0; bite=0
for spec in "3 4 4 5" "3 5 5 6"; do set -- $spec; om=$1 al=$2 o1=$3 o2=$4
    for n in $(seq $o1 $o2); do $N/geng -q $n; done > $T/all.g6
    $T/gm --omega $om --alpha $al --list-rows $T/all.g6 2>/dev/null | awk 'NF > 1 && NF <= 41' > $T/ra.txt
    python3 -I window_triple_ref.py $om $al 6 3 --bu-clean < $T/ra.txt > $T/r.txt
    for t in 3 4 $([ $om$al = 34 ] && echo 5); do tot=$((tot+1))
        $TO python3 -I window_triple_ref.py $om $al 6 $t < $T/r.txt > $T/ref.txt
        $T/pf --windows $t:0:99 --omega $om --alpha $al --node-limit 10000000 --triple-window < $T/r.txt 2>/dev/null | awk '{print $1, $3}' | sed "s/w$t:0:99=//" > $T/ct.txt
        $T/pf --windows $t:0:99 --omega $om --alpha $al --node-limit 10000000 --triple-prop < $T/r.txt 2>/dev/null | awk '{print $1, $3}' | sed "s/w$t:0:99=//" > $T/cq.txt
        $T/pf --windows $t:0:99 --omega $om --alpha $al --node-limit 10000000 < $T/r.txt 2>/dev/null | awk '{print $1, $3}' | sed "s/w$t:0:99=//" > $T/cp.txt
        [ -s $T/ref.txt ] && cmp -s $T/ref.txt $T/ct.txt && ok=$((ok+1))
        [ -s $T/ref.txt ] && cmp -s $T/ref.txt $T/cq.txt && okp=$((okp+1))
        bite=$((bite + $(paste $T/cp.txt $T/ct.txt | awk '$2=="PASS" && $4=="PRUNE"' | wc -l)))
    done
done
check "--triple-window = brute-force reference ($tot target/T cases, orders 4-6)" "$tot/$tot" "$ok/$tot"
check "--triple-prop = brute-force reference" "$tot/$tot" "$okp/$tot"
check "not vacuous: pairwise PASS -> triple PRUNE occurs (>= 5 graph/T cases)" yes "$([ $bite -ge 5 ] && echo yes)"
# (2) real splits
python3 -I pool_filter_witness_splits.py $DATA/ge6_5_6/ge6_5_6_n19.g6 > $T/sp.txt
awk '{k=$1":"$2":"$3; c[k]++; if (c[k] % 8 == 1) print}' $T/sp.txt > $T/sp8.txt
tot=0; bad=0
for w in $(awk '{print $1":"$2":"$3}' $T/sp8.txt | sort -u); do
    awk -v w=$w '$1":"$2":"$3==w {print $4}' $T/sp8.txt > $T/b.g6
    $T/gm --omega 5 --alpha 6 --list-rows $T/b.g6 > $T/b.rows 2>/dev/null
    $TO $T/pf --windows $w --omega 5 --alpha 6 --node-limit 5000000 --mu-window --demand-bounds --triple-prop < $T/b.rows > $T/b.win 2>/dev/null || true
    tot=$((tot + $(wc -l < $T/b.g6))); bad=$((bad + $(verd $T/b.win | grep -vc PASS || true)))
done
check "every 8th vertex split of the 324 order-19 witnesses stays PASS with --triple-prop ($tot splits)" "0 yes" "$bad $([ $tot -gt 700 ] && echo yes)"
# (3) (6,6) sample
awk 'NR % 20000 == 7' $DATA/ge6_5_6/ge6_5_6_n10.g6 | cut -d' ' -f1 | head -150 | $N/complg -q > $T/c10.g6
$T/gm --omega 6 --alpha 6 --list-rows $T/c10.g6 > $T/c10.rows 2>/dev/null
B="--windows 9:9:10 --omega 6 --alpha 6 --node-limit 100000 --mu-window --demand-bounds"
$TO $T/pf $B < $T/c10.rows > $T/p0.txt 2>/dev/null; $TO $T/pf $B --triple-window < $T/c10.rows > $T/p1.txt 2>/dev/null
$TO $T/pf $B --triple-prop < $T/c10.rows > $T/p2.txt 2>/dev/null
check "(6,6) sample: no pairwise PRUNE -> PASS/UNKNOWN with --triple-window or --triple-prop" "0 0" \
    "$(paste <(verd $T/p0.txt) <(verd $T/p1.txt) | awk '$1=="PRUNE" && $2!="PRUNE"' | wc -l) $(paste <(verd $T/p0.txt) <(verd $T/p2.txt) | awk '$1=="PRUNE" && $2!="PRUNE"' | wc -l)"
check "(6,6) sample: --triple-prop and --triple-window agree wherever both decide" 0 \
    "$(paste <(verd $T/p1.txt) <(verd $T/p2.txt) | awk '$1!="UNKNOWN" && $2!="UNKNOWN" && $1!=$2' | wc -l)"
echo "window_core triple: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
