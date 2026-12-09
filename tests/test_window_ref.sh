#!/bin/bash
# Brute-force differential tests of the window test and the twin limits (2026-10-17; requested by the certificate audit,
# chatgpt_ideas30 (b)4):
# (1) kappa_core.h mu_of (pool_filter --print-mu) = tests/mu_ref.py (every graph on t twins tried) on every row of every
#     graph of orders 3-5 with B + u clean, targets (3,4), (3,5), (4,4), (4,5), cap 4;
# (2) pool_filter --windows T:LO:HI = tests/window_ref.py (every multiset of T rows, column bounds deg_B + c in [LO, HI], the
#     size total, pair compatibility; with twin limits; with triples) on graphs of orders 4-6 with B + u clean, targets (3,5),
#     (4,5), (4,4), four windows, three modes: plain; --mu-window --mu-window-cap 4 --demand-bounds; and --triple-prop added.
#     Not vacuous: PASS and PRUNE both occur, and some plain PASS become PRUNE with the twin limits / triples.
# (3) --a-degrees = window_ref.py --adeg on the same kind of instances (five windows).
# (4) degree sets --windows T:D1/D2/... (2026-11-12) = window_ref.py --set, three modes (plain; twin limits + triples;
#     --a-degrees), five sets with gaps; some interval PASS must become PRUNE with the gaps.
# SRC=<other pool_filter.c> or WC=<other window_core.h> tests another copy (mutants). About 5 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}
T=$(mktemp -d "${TMPDIR:-/tmp}/wref_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/kappa_core.h ../src/rows_core.h $T/; cp "${WC:-../src/window_core.h}" $T/window_core.h; cp "${SRC:-../src/pool_filter.c}" $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -I$T -o $T/pf $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
TO="timeout ${TEST_TIMEOUT:-1200}"
inst() { local om=$1 al=$2 o1=$3 o2=$4 maxf=$5
    for n in $(seq $o1 $o2); do $N/geng -q $n; done > $T/all.g6
    $T/gm --omega $om --alpha $al --list-rows $T/all.g6 2>/dev/null | awk -v m=$maxf 'NF > 1 && NF <= m' > $T/ra.txt
    python3 -I window_triple_ref.py $om $al 6 3 --bu-clean < $T/ra.txt; }
# (1) twin limits
okm=0; totm=0; rowsm=0
for tgt in "3 4" "3 5" "4 4" "4 5"; do set -- $tgt; totm=$((totm+1))
    inst $1 $2 3 5 999 > $T/m.txt
    $TO python3 -I mu_ref.py $1 $2 6 4 < $T/m.txt > $T/mref.txt
    $T/pf --print-mu --omega $1 --alpha $2 --mu-cap 4 < $T/m.txt 2>/dev/null | sed 's/ cap=.*//' > $T/mc.txt
    [ -s $T/mref.txt ] && cmp -s $T/mref.txt $T/mc.txt && okm=$((okm+1))
    rowsm=$((rowsm + $(awk '{n+=gsub(/,/,",")+1} END{print n+0}' $T/mref.txt)))
done
check "mu_of = brute force over all twin graphs ($totm targets, $rowsm rows, cap 4)" "$totm/$totm yes" "$okm/$totm $([ $rowsm -gt 1000 ] && echo yes)"
# (2) window test
ok=0; tot=0; bite=0; npass=0; nprune=0
for spec in "3 5 4 6 33" "4 5 4 5 33" "4 4 4 5 33"; do set -- $spec; om=$1 al=$2
    inst $om $al $3 $4 $5 > $T/r.txt
    for win in 3:2:4 4:2:5 4:3:5 3:3:6; do IFS=: read t lo hi <<< "$win"
        for mode in plain mu tri; do tot=$((tot+1))
            case $mode in plain) ra=""; pa="";; mu) ra="--mu 4"; pa="--mu-window --mu-window-cap 4 --demand-bounds";;
                         tri) ra="--mu 4 --triple"; pa="--mu-window --mu-window-cap 4 --demand-bounds --triple-prop";; esac
            $TO python3 -I window_ref.py $om $al 6 $t $lo $hi $ra < $T/r.txt > $T/ref.txt
            $T/pf --windows $win --omega $om --alpha $al --node-limit 50000000 $pa < $T/r.txt 2>/dev/null | awk '{print $1, $3}' | sed "s/w$t:$lo:$hi=//" > $T/c.txt
            [ -s $T/ref.txt ] && cmp -s $T/ref.txt $T/c.txt && ok=$((ok+1))
            npass=$((npass + $(grep -c PASS $T/ref.txt || true))); nprune=$((nprune + $(grep -c PRUNE $T/ref.txt || true)))
            [ $mode = plain ] && cp $T/c.txt $T/plain.txt
            [ $mode != plain ] && bite=$((bite + $(paste $T/plain.txt $T/c.txt | awk '$2=="PASS" && $4=="PRUNE"' | wc -l)))
        done; done; done
check "window test = brute force ($tot target/window/mode cases, orders 4-6)" "$tot/$tot" "$ok/$tot"
check "not vacuous: PASS and PRUNE occur; plain PASS -> PRUNE with twin limits / triples occurs" "yes yes yes" \
    "$([ $npass -gt 50 ] && echo yes) $([ $nprune -gt 50 ] && echo yes) $([ $bite -gt 0 ] && echo yes)"
# (3) --a-degrees (A-vertex degree intervals against forced / possible edges, and the degree sum) = brute force --adeg
oka=0; tota=0
for spec in "3 5 4 5 33" "4 5 4 5 33" "4 4 4 5 33"; do set -- $spec; om=$1 al=$2
    inst $om $al $3 $4 $5 > $T/r.txt
    for win in 3:2:4 4:2:5 4:3:5 3:3:6 4:4:5; do IFS=: read t lo hi <<< "$win"; tota=$((tota+1))
        $TO python3 -I window_ref.py $om $al 6 $t $lo $hi --mu 4 --adeg < $T/r.txt > $T/ref.txt
        $T/pf --windows $win --omega $om --alpha $al --node-limit 50000000 --mu-window --mu-window-cap 4 --demand-bounds --a-degrees < $T/r.txt 2>/dev/null | awk '{print $1, $3}' | sed "s/w$t:$lo:$hi=//" > $T/c.txt
        [ -s $T/ref.txt ] && cmp -s $T/ref.txt $T/c.txt && oka=$((oka+1))
    done; done
check "--a-degrees = brute force ($tota target/window cases)" "$tota/$tota" "$oka/$tota"
# (4) degree sets (2026-11-12): --windows T:D1/D2/... = window_ref.py --set, plain / twin limits + triples / --a-degrees;
#     not vacuous: some PASS of the interval [min, max] is PRUNE with the gaps
oks=0; tots=0; sbite=0; spass=0; sprune=0
for spec in "3 5 4 5 33" "4 5 4 5 33" "4 4 4 5 33"; do set -- $spec; om=$1 al=$2
    inst $om $al $3 $4 $5 > $T/r.txt
    for win in 3:2/4 4:2/5 4:3/5 4:2/4/5 3:2/3/6; do t=${win%%:*}; ds=${win#*:}; lo=${ds%%/*}; hi=${ds##*/}
        $T/pf --windows $t:$lo:$hi --omega $om --alpha $al --node-limit 50000000 < $T/r.txt 2>/dev/null | awk '{print $1, $3}' | sed "s/w$t:$lo:$hi=//" > $T/iv.txt
        for mode in plain tri adeg; do tots=$((tots+1))
            case $mode in plain) ra=""; pa="";; tri) ra="--mu 4 --triple"; pa="--mu-window --mu-window-cap 4 --demand-bounds --triple-prop";;
                         adeg) ra="--mu 4 --adeg"; pa="--mu-window --mu-window-cap 4 --demand-bounds --a-degrees";; esac
            $TO python3 -I window_ref.py $om $al 6 $t $lo $hi $ra --set $ds < $T/r.txt > $T/ref.txt
            $T/pf --windows $win --omega $om --alpha $al --node-limit 50000000 $pa < $T/r.txt 2>/dev/null | awk '{print $1, $3}' | sed "s#w$win=##" > $T/c.txt
            [ -s $T/ref.txt ] && cmp -s $T/ref.txt $T/c.txt && oks=$((oks+1))
            spass=$((spass + $(grep -c PASS $T/ref.txt || true))); sprune=$((sprune + $(grep -c PRUNE $T/ref.txt || true)))
            [ $mode = plain ] && sbite=$((sbite + $(paste $T/iv.txt $T/c.txt | awk '$2=="PASS" && $4=="PRUNE"' | wc -l)))
        done; done; done
check "degree sets T:D1/D2/... = brute force ($tots target/set/mode cases)" "$tots/$tots" "$oks/$tots"
check "degree sets not vacuous: PASS and PRUNE occur; interval PASS -> set PRUNE occurs" "yes yes yes" \
    "$([ $spass -gt 20 ] && echo yes) $([ $sprune -gt 20 ] && echo yes) $([ $sbite -gt 0 ] && echo yes)"
echo "window reference: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
