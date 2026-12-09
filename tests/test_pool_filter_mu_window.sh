#!/bin/bash
# pool_filter --mu-window / --clique-bound / --demand-bounds (2026-10-16; window tests only, opt-in). --demand-bounds adds
# the minimum-coverage and incidence-total bounds (chatgpt_ideas27 (7)-(10)). --mu-window caps each row's uses at its
# twin limit mu (computed up to --mu-window-cap, default 8; at the cap = no limit); --clique-bound prunes a search node
# when a weighted greedy colouring of the allowed rows (and of the rows covering each column short of its lower bound)
# cannot supply the picks still needed. Both may only remove multisets that cannot occur in a real graph, so:
# (1) soundness on real graphs: every vertex split of the 324 known order-19 ge6_5_6 witnesses (B = non-neighbourhood,
#     T = degree, window = the witness's degree range, target (5,6)) must stay PASS -- here every 8th split of each
#     window group (the full 6,156 were checked 2026-10-16, all PASS);
# (2) the options never turn a PRUNE into a PASS (fixtures ge6_4_6_n9_a_window_hard.m and a (6,6) sample);
# (3) not vacuous: on 200 complemented ge6_5_6_n10 at (6,6), window 9:9:10, node limit 1e5, they decide more graphs;
# (4) the repeated-row case (B of order 3, 15 picks, 8 rows with large mu) finishes in seconds.
# SRC=<other pool_filter.c> tests another copy (mutants). About 5 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
SRC=${SRC:-../src/pool_filter.c}; N=${NAUTY_DIR:-$HOME/nauty2_9_3}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/pf_mu_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -march=x86-64-v2 -I../src -o $T/pf "$SRC"
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
TO="timeout ${TEST_TIMEOUT:-600}"; OPT="--mu-window --demand-bounds"   # --demand-bounds implies --clique-bound
verd() { grep -oE 'w[0-9:]+=[A-Z]+|result=[A-Z]+' $1 | sed 's/.*=//'; }
# (1) real splits
python3 -I pool_filter_witness_splits.py $DATA/ge6_5_6/ge6_5_6_n19.g6 > $T/sp.txt
awk '{k=$1":"$2":"$3; c[k]++; if (c[k] % 8 == 1) print}' $T/sp.txt > $T/sp8.txt
tot=0; prune=0
for w in $(awk '{print $1":"$2":"$3}' $T/sp8.txt | sort -u); do
    awk -v w=$w '$1":"$2":"$3==w {print $4}' $T/sp8.txt > $T/b.g6
    $T/gm --omega 5 --alpha 6 --list-rows $T/b.g6 > $T/b.rows 2>/dev/null
    $TO $T/pf --windows $w --omega 5 --alpha 6 --node-limit 5000000 $OPT < $T/b.rows > $T/b.win 2>/dev/null || true
    tot=$((tot + $(wc -l < $T/b.g6))); prune=$((prune + $(verd $T/b.win | grep -vc PASS || true)))
done
check "every 8th vertex split of the 324 order-19 witnesses stays PASS with $OPT ($tot splits)" "0 yes" "$prune $([ $tot -gt 700 ] && echo yes)"
# (2) PRUNE never becomes PASS
F=data/pool_filter/ge6_4_6_n9_a_window_hard.m
$TO $T/pf --t 10 --lo 9 --hi 10 --omega 6 --alpha 5 --node-limit 50000000 < $F > $T/h0.txt 2>/dev/null
$TO $T/pf --t 10 --lo 9 --hi 10 --omega 6 --alpha 5 --node-limit 50000000 $OPT < $F > $T/h1.txt 2>/dev/null
# (N = 20 has no witness, so any of these B may be pruned; the mu cap refutes one more of the old PASS cases)
check "window-hard fixtures: no PRUNE -> PASS/UNKNOWN; the 7 PRUNEs stay PRUNE (more allowed)" "0 yes" \
    "$(paste <(verd $T/h0.txt) <(verd $T/h1.txt) | awk '$1=="PRUNE" && $2!="PRUNE"' | wc -l) $([ $(verd $T/h1.txt | grep -c PRUNE) -ge 7 ] && echo yes)"
awk 'NR % 20000 == 7' $DATA/ge6_5_6/ge6_5_6_n10.g6 | cut -d' ' -f1 | head -200 | $N/complg -q > $T/c10.g6
$T/gm --omega 6 --alpha 6 --list-rows $T/c10.g6 > $T/c10.rows 2>/dev/null
$TO $T/pf --windows 9:9:10 --omega 6 --alpha 6 --node-limit 100000 < $T/c10.rows > $T/c0.txt 2>/dev/null
$TO $T/pf --windows 9:9:10 --omega 6 --alpha 6 --node-limit 100000 $OPT < $T/c10.rows > $T/c1.txt 2>/dev/null
check "(6,6) sample, 9:9:10: no PRUNE -> PASS/UNKNOWN" 0 "$(paste <(verd $T/c0.txt) <(verd $T/c1.txt) | awk '$1=="PRUNE" && $2!="PRUNE"' | wc -l)"
# (3) not vacuous
u0=$(verd $T/c0.txt | grep -c UNKNOWN || true); u1=$(verd $T/c1.txt | grep -c UNKNOWN || true)
check "not vacuous: fewer UNKNOWN with the options on that sample ($u0 -> $u1)" yes "$([ $u0 -gt 0 ] && [ $u1 -lt $u0 ] && echo yes)"
# (5) kappa cross-check: kappa (largest pairwise-compatible multiset, repeats up to mu) is exact on the eq fixture, so a
#     window asking for exactly kappa rows with no column constraint must PASS (a twin limit set too low fails this) and
#     one asking for kappa + 1 must not PASS
F=data/pool_filter/eq6_5_5_n20_b.m; E=data/pool_filter/eq6_5_5_n20_b.expected; okk=0; bad1=0; tk=0
for k in 1 2 3 4; do paste -d' ' <(cut -d' ' -f1 $E) $F | awk -v k=$k '$1==k' | cut -d' ' -f2- > $T/kk.m; [ -s $T/kk.m ] || continue
    n=$(wc -l < $T/kk.m); tk=$((tk + n))
    okk=$((okk + $($TO $T/pf --windows $k:0:99 --omega 5 --alpha 6 --maxreg 6 --mu-cap 20 --node-limit 5000000 $OPT < $T/kk.m 2>/dev/null | grep -c '=PASS' || true)))
    bad1=$((bad1 + $($TO $T/pf --windows $((k+1)):0:99 --omega 5 --alpha 6 --maxreg 6 --mu-cap 20 --node-limit 5000000 $OPT < $T/kk.m 2>/dev/null | grep -c '=PASS' || true)))
done
check "kappa cross-check (eq fixture, $tk lines, 5 need a repeated row): T = kappa PASSes, T = kappa + 1 never PASSes" "$tk 0" "$okk $bad1"
# (4) repeated rows
awk '$1==15 && $2==4 && $3==15 {print $4}' $T/sp.txt | head -3 > $T/t.g6
$T/gm --omega 5 --alpha 6 --list-rows $T/t.g6 > $T/t.rows 2>/dev/null
rc=0; timeout 30 $T/pf --windows 15:4:15 --omega 5 --alpha 6 --node-limit 5000000 $OPT < $T/t.rows > $T/t.win 2>/dev/null || rc=$?
check "order-3 B, 15 picks: finishes within 30 s and PASSes (real splits)" "0 PASS PASS PASS" "$rc $(verd $T/t.win | tr '\n' ' ' | sed 's/ $//')"
# (6) tight exact instance: B = K1 (vertex b), rows {} and {b}; T = 2 (3) picks with b needing 2 (3) hits forces row {b}
#     twice (three times) -- B + u + the picks has <= 5 vertices, so it is a genuine PASS; every bound is tight here
printf '@\n' > $T/k1.g6; $T/gm --omega 5 --alpha 6 --list-rows $T/k1.g6 > $T/k1.rows 2>/dev/null
check "tight K1 instance (2 and 3 picks all on row {b}): PASS with the options" "PASS PASS" \
    "$($T/pf --windows 2:2:99,3:3:99 --omega 5 --alpha 6 $OPT < $T/k1.rows 2>/dev/null | grep -oE 'w[0-9:]+=[A-Z]+' | sed 's/.*=//' | tr '\n' ' ' | sed 's/ $//')"
echo "pool_filter mu-window: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
