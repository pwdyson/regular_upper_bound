#!/bin/bash
# test_window_set_options.sh (2026-11-20, plans/ge66_degrees.md t28 step T0) -- degree-set windows T:D1/D2/... with the
# ladder's options. tests/test_window_ref.sh (4) checks sets only with plain / twin limits + triples / --a-degrees; the
# ladder also uses --struct-root-fast (step a), --quad-window --struct-test (step c). window_core.h says those tests use no
# degrees (struct / quad / triple: cleanliness of B + u + A only; struct thresholds from T alone), so they stay sound for
# any set. Checked here against the EXACT answer (tests/window_quad_ref.py exact --set: some multiset of T rows and some
# graph on A with B + u + A clean and every degree of B + A in the set):
# (1) sound: in each mode (a: base + --struct-root-fast; b: + --a-degrees; c: + --quad-window --struct-test; and the
#     plain set window), pool_filter never PRUNEs where the exact answer is PASS;
# (2) not vacuous: exact PASS and PRUNE both occur; some interval-window PASS is a set-window PRUNE (the gaps act);
#     mode c PRUNEs where the plain set window does not (the options act on set windows);
# (3) mutant: a window_core.h whose column sets are shifted by one (cmask from DSET >> (d + 1)) is caught by (1).
# (4) gap-dropping mutant (pool_filter.c fills the parsed set to [min, max]): 0 gap bites, verdicts = the interval window's,
#     so (2) catches it;
# (5) real size: every 16th vertex split of the 324 order-19 ge6_5_6 witnesses under T:<G's own degree set> PASSes in modes
#     a and c (PART1_ONLY=1 skips it).
# Targets (3,4), (3,5), (4,4) on all graphs of orders 3-6 (B + u clean, at most 16 rows), T = 3, 4, three sets each.
# WC= / SRC= other copies. (1)-(4) about 1 minute, (5) about 7 more (2026-11-20: 18 cases, 234 instances; exact 61 PASS /
# 173 PRUNE; gaps 26, options 101 (mode c against the plain set window: twin limits / triples / demand bounds included),
# mutant 26 caught; gap mutant 0 / 0; witness splits 385 (every 16th line of the 6,156), 334 with a gapped set, 0 PRUNE,
# 0 UNKNOWN; every 4th per T:set group, 1,991 splits / 33 min, also passed).
set -u
cd "$(dirname "$0")" || exit 1
export LC_ALL=C
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}
T=$(mktemp -d "${TMPDIR:-/tmp}/wset_opt_test_XXXXXX"); [ -n "${KEEP:-}" ] && echo "keeping $T" || trap 'rm -rf "$T"' EXIT
build() {   # DIR WC [PF.c]: pool_filter from that window_core.h (and pool_filter.c)
    mkdir -p "$1"; cp ../src/kappa_core.h ../src/rows_core.h "$1"/; cp "$2" "$1"/window_core.h; cp "${3:-${SRC:-../src/pool_filter.c}}" "$1"/pool_filter.c
    gcc -O3 -march=x86-64-v2 -I"$1" -o "$1"/pf "$1"/pool_filter.c || { echo "FAIL: build $2"; exit 1; }; }
build $T/ok "${WC:-../src/window_core.h}"
sed 's/wc_DSET & wc_CSET : wc_DSET) >> d;/wc_DSET \& wc_CSET : wc_DSET) >> (d + 1);/' "${WC:-../src/window_core.h}" > $T/wc_mut.h
check "mutant differs from the source" "1" "$(cmp -s $T/wc_mut.h "${WC:-../src/window_core.h}" && echo 0 || echo 1)"
build $T/mut $T/wc_mut.h
# gap-dropping mutant: the parsed set is filled to [min, max] (the window becomes the interval window)
PFC=${SRC:-../src/pool_filter.c}
sed 's/WHI\[nwin\] = 63 - __builtin_clzll(WSET\[nwin\]);/&  WSET[nwin] = (2ULL << WHI[nwin]) - (1ULL << WLO[nwin]);/' "$PFC" > $T/pf_gap.c
check "gap mutant differs from the source" "1" "$(cmp -s $T/pf_gap.c "$PFC" && echo 0 || echo 1)"
build $T/gap "${WC:-../src/window_core.h}" $T/pf_gap.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
TO="timeout ${TEST_TIMEOUT:-1800}"
verd() { awk '{print $1, $3}' | sed 's#w[0-9:/]*=##'; }
BASE="--mu-window --demand-bounds --triple-prop"
MODES=("" "$BASE --struct-root-fast" "$BASE --struct-root-fast --a-degrees" "$BASE --struct-root-fast --a-degrees --quad-window --struct-test")
cases=0; unsound=(0 0 0 0); mut_unsound=0; xpass=0; xprune=0; gapbite=0; optbite=0; gap_gapbite=0; gap_ivdiff=0
for spec in "3 4" "3 5" "4 4"; do set -- $spec; om=$1 al=$2
    for n in 3 4 5 6; do $N/geng -q $n; done > $T/all.g6
    $T/gm --omega $om --alpha $al --list-rows $T/all.g6 2> /dev/null | awk 'NF > 1 && NF <= 17' > $T/ra.txt
    python3 -I window_triple_ref.py $om $al 6 3 --bu-clean < $T/ra.txt > $T/r.txt
    [ -s $T/r.txt ] || continue
    for win in 3:1/3 3:2/4 3:1/2/4 4:2/4 4:2/4/5 4:1/3/5; do t=${win%%:*}; ds=${win#*:}; lo=${ds%%/*}; hi=${ds##*/}
        cases=$((cases + 1))
        $TO python3 -I window_quad_ref.py $om $al 6 $t exact --set $ds < $T/r.txt > $T/x.txt
        [ "$(wc -l < $T/x.txt)" = "$(wc -l < $T/r.txt)" ] || { echo "FAIL: exact reference incomplete ($spec $win)"; FAIL=$((FAIL+1)); continue; }
        xpass=$((xpass + $(grep -c PASS $T/x.txt))); xprune=$((xprune + $(grep -c PRUNE $T/x.txt)))
        W="--omega $om --alpha $al --node-limit 100000000"
        $T/ok/pf --windows $t:$lo:$hi $W < $T/r.txt 2> /dev/null | verd > $T/iv.txt
        for m in 0 1 2 3; do
            $T/ok/pf --windows $win $W ${MODES[$m]} < $T/r.txt 2> /dev/null | verd > $T/c$m.txt
            unsound[$m]=$((unsound[$m] + $(paste $T/x.txt $T/c$m.txt | awk '$2 == "PASS" && $4 == "PRUNE"' | wc -l)))
        done
        $T/mut/pf --windows $win $W ${MODES[3]} < $T/r.txt 2> /dev/null | verd > $T/cm.txt
        mut_unsound=$((mut_unsound + $(paste $T/x.txt $T/cm.txt | awk '$2 == "PASS" && $4 == "PRUNE"' | wc -l)))
        gapbite=$((gapbite + $(paste $T/iv.txt $T/c0.txt | awk '$2 == "PASS" && $4 == "PRUNE"' | wc -l)))
        optbite=$((optbite + $(paste $T/c0.txt $T/c3.txt | awk '$2 != "PRUNE" && $4 == "PRUNE"' | wc -l)))
        $T/gap/pf --windows $win $W < $T/r.txt 2> /dev/null | verd > $T/g0.txt
        gap_gapbite=$((gap_gapbite + $(paste $T/iv.txt $T/g0.txt | awk '$2 == "PASS" && $4 == "PRUNE"' | wc -l)))
        gap_ivdiff=$((gap_ivdiff + $(paste $T/iv.txt $T/g0.txt | awk '$2 != $4' | wc -l)))
    done
done
echo "cases $cases; exact PASS $xpass, PRUNE $xprune; gap bites $gapbite; option bites $optbite; mutant unsound $mut_unsound"
echo "gap mutant: gap bites $gap_gapbite, verdicts differing from the interval window $gap_ivdiff"
check "(1) sound, plain set window: no PRUNE where the exact answer is PASS" "0" "${unsound[0]}"
check "(1) sound, a: + --struct-root-fast" "0" "${unsound[1]}"
check "(1) sound, b: + --a-degrees" "0" "${unsound[2]}"
check "(1) sound, c: + --quad-window --struct-test" "0" "${unsound[3]}"
check "(2) not vacuous: exact PASS and PRUNE occur; gaps act; options act on set windows" "yes yes yes yes" \
    "$([ $xpass -gt 20 ] && echo yes || echo no) $([ $xprune -gt 20 ] && echo yes || echo no) $([ $gapbite -gt 0 ] && echo yes || echo no) $([ $optbite -gt 0 ] && echo yes || echo no)"
check "(3) mutant (column sets shifted by one) caught: some PRUNE where the exact answer is PASS" "yes" "$([ $mut_unsound -gt 0 ] && echo yes || echo no)"
check "(4) gap-dropping mutant caught by (2): 0 gap bites, verdicts = the interval window's" "0 0" "$gap_gapbite $gap_ivdiff"
# (5) real size: every 16th vertex split of the 324 order-19 ge6_5_6 witnesses, window T:<G's own degree set> (every vertex
#     of B + A has its degree in it, so the answer is PASS): never PRUNEd in mode a or c
if [ -z "${PART1_ONLY:-}" ]; then
python3 -I pool_filter_witness_splits.py ../data/ge6_5_6/ge6_5_6_n19.g6 --set > $T/sp.txt
awk 'NR % 16 == 1 {print $1":"$5, $4}' $T/sp.txt > $T/sp16.txt
tot=0; bad=(0 0); unk=0; gapped=0
for w in $(awk '{print $1}' $T/sp16.txt | sort -u); do
    awk -v w="$w" '$1 == w {print $2}' $T/sp16.txt > $T/b.g6
    ds=${w#*:}; lo=${ds%%/*}; hi=${ds##*/}; [ $(echo "$ds" | tr / '\n' | wc -l) -lt $((hi - lo + 1)) ] && gapped=$((gapped + $(wc -l < $T/b.g6)))
    $T/gm --omega 5 --alpha 6 --list-rows $T/b.g6 > $T/b.rows 2>/dev/null
    tot=$((tot + $(wc -l < $T/b.g6)))
    for k in 0 1; do m=$((1 + 2 * k))
        $TO $T/ok/pf --windows $w --omega 5 --alpha 6 --node-limit 5000000 ${MODES[$m]} < $T/b.rows 2> /dev/null | verd > $T/b.v
        bad[$k]=$((bad[$k] + $(grep -c PRUNE $T/b.v))); [ $k = 1 ] && unk=$((unk + $(grep -c UNKNOWN $T/b.v)))
    done
done
echo "    witness splits: $tot ($gapped with a gap in the set), $unk UNKNOWN at the node limit in mode c"
check "(5) no witness split (every 16th, $tot) PRUNEd under its own degree set: modes a, c; some sets have gaps" "0 0 yes yes" \
    "${bad[0]} ${bad[1]} $([ $tot -gt 300 ] && echo yes || echo no) $([ $gapped -gt 0 ] && echo yes || echo no)"
fi
echo "window set options: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
