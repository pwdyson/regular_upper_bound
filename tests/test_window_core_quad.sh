#!/bin/bash
# window_core.h --quad-window and --struct-test (2026-10-22).
# (1) Against an independent brute force (tests/window_quad_ref.py) on all graphs of orders 3-5 with B + u clean and at
#     most 12 rows, targets
#     (3,4), (4,5), (6,4), window T:0:99, T = 3-5: --quad-window = the reference's "quad" verdicts, --struct-test = its
#     "struct" verdicts; soundness (T <= 4): neither ever PRUNEs where the exact reference (some graph on A) says PASS; not vacuous:
#     each prunes some graph the triple check alone passes.
# (2) Soundness on real graphs: no vertex split (every 8th) of the 324 order-19 ge6_5_6 witnesses is PRUNEd with
#     --mu-window --demand-bounds --triple-prop --quad-window --struct-test (UNKNOWN at the node limit is allowed: 2 of the 866 are).
# (3) Per 4-set, on more graphs: pool_filter --quad-dump (quad_ok for every 4-multiset of rows passing the pair and
#     triple checks) = the reference's realisability, targets (4,4), (4,5), (3,5), orders up to 6, up to 25 rows.
# (4) The I5 path at (3,7) / (3,6) against the reference, and --struct-root-stats: root F only where the search PRUNEs.
# (5) Every split of the 324 with T >= 13 (297): root check never F, --struct-test PASS.
# WC=<other window_core.h> or SRC=<other pool_filter.c> tests another copy (mutants); PART1_ONLY=1 skips (2) and (5). About 70 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/wc_quad_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/kappa_core.h ../src/rows_core.h $T/; cp "${WC:-../src/window_core.h}" $T/window_core.h; cp "${SRC:-../src/pool_filter.c}" $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -I$T -o $T/pf $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
TO="timeout ${TEST_TIMEOUT:-1200}"
verd() { awk '{print $1, $3}' | sed 's/w[0-9:]*=//'; }
tot=0; okq=0; oks=0; unsound=0; biteq=0; bites=0
for spec in "3 4 3 5" "4 5 3 5" "6 4 3 5"; do set -- $spec; om=$1 al=$2 o1=$3 o2=$4
    for n in $(seq $o1 $o2); do $N/geng -q $n; done > $T/all.g6
    $T/gm --omega $om --alpha $al --list-rows $T/all.g6 2>/dev/null | awk 'NF > 1 && NF <= 13' > $T/ra.txt
    python3 -I window_triple_ref.py $om $al 6 3 --bu-clean < $T/ra.txt > $T/r.txt
    for t in 3 4 5; do tot=$((tot+1))
        $TO python3 -I window_quad_ref.py $om $al 6 $t quad < $T/r.txt > $T/rq.txt
        $TO python3 -I window_quad_ref.py $om $al 6 $t struct < $T/r.txt > $T/rs.txt
        if [ $t -le 4 ]; then $TO python3 -I window_quad_ref.py $om $al 6 $t exact < $T/r.txt > $T/rx.txt; else awk '{print $1, "PRUNE"}' $T/r.txt > $T/rx.txt; fi
        W="--windows $t:0:99 --omega $om --alpha $al --node-limit 100000000"
        $T/pf $W --triple-window < $T/r.txt 2>/dev/null | verd > $T/c3.txt
        $T/pf $W --triple-window --quad-window < $T/r.txt 2>/dev/null | verd > $T/cq.txt
        $T/pf $W --triple-window --struct-test < $T/r.txt 2>/dev/null | verd > $T/cs.txt
        [ -s $T/rq.txt ] && cmp -s $T/rq.txt $T/cq.txt && okq=$((okq+1))
        [ -s $T/rs.txt ] && cmp -s $T/rs.txt $T/cs.txt && oks=$((oks+1))
        unsound=$((unsound + $(paste $T/rx.txt $T/cq.txt $T/cs.txt | awk '$2=="PASS" && ($4=="PRUNE" || $6=="PRUNE")' | wc -l)))
        biteq=$((biteq + $(paste $T/c3.txt $T/cq.txt | awk '$2=="PASS" && $4=="PRUNE"' | wc -l)))
        bites=$((bites + $(paste $T/c3.txt $T/cs.txt | awk '$2=="PASS" && $4=="PRUNE"' | wc -l)))
    done
done
check "(1) --quad-window = brute-force reference ($tot target/T cases, orders 3-5)" "$tot/$tot" "$okq/$tot"
check "(1) --struct-test = brute-force reference" "$tot/$tot" "$oks/$tot"
check "(1) sound: no PRUNE where some graph on A exists" "0" "$unsound"
check "(1) not vacuous: quad prunes a triple PASS, struct prunes a triple PASS" "yes yes" \
    "$([ $biteq -ge 1 ] && echo yes || echo no) $([ $bites -ge 1 ] && echo yes || echo no)"
# (3) per 4-set: pool_filter --quad-dump (quad_ok for every 4-multiset of rows passing the pair and triple checks) = the
#     reference's quaddump, on all clean B of orders 3-6 (target (4,4), at most 25 rows), 3-5 ((4,5), 20) and 3-6 ((3,5), 20)
for spec in "4 4 6 25" "4 5 5 20" "3 5 6 20"; do set -- $spec
    for n in $(seq 3 $3); do $N/geng -q $n; done > $T/all.g6
    $T/gm --omega $1 --alpha $2 --list-rows $T/all.g6 2>/dev/null | awk -v c=$4 'NF > 1 && NF <= c + 1' > $T/ra.txt
    python3 -I window_triple_ref.py $1 $2 6 3 --bu-clean < $T/ra.txt > $T/r.txt
    $TO python3 -I window_quad_ref.py $1 $2 6 4 quaddump < $T/r.txt > $T/qr.txt
    $T/pf --windows 4:0:99 --omega $1 --alpha $2 --quad-dump < $T/r.txt > $T/qc.txt 2>/dev/null
    n4=$(tr ' ' '\n' < $T/qr.txt | grep -c '=' || true); z4=$(tr ' ' '\n' < $T/qr.txt | grep -c '=0' || true)
    check "(3) ($1,$2) --quad-dump = reference on $(wc -l < $T/r.txt) graphs, $n4 4-sets ($z4 unrealisable)" "same yes" \
        "$(cmp -s $T/qr.txt $T/qc.txt && echo same || echo differ) $([ $z4 -ge 100 ] && echo yes || echo no)"
done
# (4) the I5 path and the root check (--struct-root-stats): targets (3,7) and (3,6), T = 5, 6 (A has no edge, so T >= 5
#     needs an I5): --struct-test = the reference; every window the root check marks F is PRUNEd by the search; F occurs
for spec in "3 7" "3 6"; do set -- $spec
    for n in 3 4 5; do $N/geng -q $n; done > $T/all.g6
    $T/gm --omega $1 --alpha $2 --list-rows $T/all.g6 2>/dev/null | awk 'NF > 1 && NF <= 13' > $T/ra.txt
    python3 -I window_triple_ref.py $1 $2 6 3 --bu-clean < $T/ra.txt > $T/r.txt
    for t in 5 6; do
        $TO python3 -I window_quad_ref.py $1 $2 6 $t struct < $T/r.txt > $T/rs.txt
        $T/pf --windows $t:0:99 --omega $1 --alpha $2 --node-limit 100000000 --triple-window --struct-test --struct-root-stats \
            < $T/r.txt 2>/dev/null > $T/c.txt
        awk '{print $1, $3}' $T/c.txt | sed 's/w[0-9:]*=//' > $T/cs.txt
        nf=$(grep -c 'sroot=F' $T/c.txt || true); bad=$(paste $T/c.txt $T/cs.txt | awk '$4 ~ /F/ && $NF != "PRUNE"' | wc -l)
        check "(4) ($1,$2) T = $t: --struct-test = reference; root F ($nf) only where the search PRUNEs" "same 0 yes" \
            "$(cmp -s $T/rs.txt $T/cs.txt && echo same || echo differ) $bad $([ $nf -ge 1 ] && echo yes || echo no)"
    done
done
# (2) real splits (PART1_ONLY=1 skips them)
if [ -z "$PART1_ONLY" ]; then
python3 -I pool_filter_witness_splits.py $DATA/ge6_5_6/ge6_5_6_n19.g6 > $T/sp.txt
awk '{k=$1":"$2":"$3; c[k]++; if (c[k] % 8 == 1) print}' $T/sp.txt > $T/sp8.txt
tot=0; bad=0; unk=0
for w in $(awk '{print $1":"$2":"$3}' $T/sp8.txt | sort -u); do
    awk -v w=$w '$1":"$2":"$3==w {print $4}' $T/sp8.txt > $T/b.g6
    $T/gm --omega 5 --alpha 6 --list-rows $T/b.g6 > $T/b.rows 2>/dev/null
    $TO $T/pf --windows $w --omega 5 --alpha 6 --node-limit 5000000 --mu-window --demand-bounds --triple-prop --quad-window \
        --struct-test < $T/b.rows > $T/b.win 2>/dev/null || true
    tot=$((tot + $(wc -l < $T/b.g6))); bad=$((bad + $(verd < $T/b.win | grep -c PRUNE || true)))
    unk=$((unk + $(verd < $T/b.win | grep -c UNKNOWN || true)))
done
echo "    ($unk of $tot splits UNKNOWN at the node limit; 2 expected)"
# (5) every split with T >= 13 (297: an I4 is required, from 14 a K3, at 16 an I5): the root check never marks F, and
#     --struct-test PASSes
: > $T/sr.txt
for w in $(awk '$1 >= 13 {print $1":"$2":"$3}' $T/sp.txt | sort -u); do
    awk -v w=$w '$1":"$2":"$3==w {print $4}' $T/sp.txt > $T/b.g6
    $T/gm --omega 5 --alpha 6 --list-rows $T/b.g6 > $T/b.rows 2>/dev/null
    $TO $T/pf --windows $w --omega 5 --alpha 6 --node-limit 5000000 --mu-window --demand-bounds --triple-prop --struct-test \
        --struct-root-stats < $T/b.rows 2>/dev/null | awk '{print $3, $(NF-1)}' >> $T/sr.txt || true
done
check "(5) all $(wc -l < $T/sr.txt) splits with T >= 13: root check never F, all PASS with --struct-test" "297 0 0" \
    "$(wc -l < $T/sr.txt) $(grep -vc 'sroot=\.$' $T/sr.txt || true) $(grep -vc '=PASS ' $T/sr.txt || true)"
check "(2) no vertex split of the 324 order-19 witnesses (every 8th, $tot) is PRUNEd" "0 yes" "$bad $([ $tot -gt 700 ] && echo yes)"
fi
echo "window_core quad: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
