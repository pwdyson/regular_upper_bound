#!/bin/bash
# pool_filter capacity pre-filter (2026-10-16, default for window tests; --no-prefilter turns it off). It may only turn
# UNKNOWN into PRUNE; every PASS (a multiset the search found) must stay PASS, and PRUNE must stay PRUNE. Checked on real
# samples with PASS cases: order-10 ge6_5_5 B at target (5,6), windows 8:8:10 and 9:9:10 together (the multi-window
# path); complemented ge6_5_6_n10 at (6,6), window 9:0:9 (the D = 9 one-sided window); complemented ge6_5_6_n11 at (6,6),
# 8:0:8 (D = 8); and the single-window form (--t/--lo/--hi). Not vacuous: the pre-filter decides some tests, and PASS
# cases occur. --kappa output is unchanged by it. SRC=<other pool_filter.c> (kappa_core.h from ../src) tests another
# copy (mutants). About 5 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
SRC=${SRC:-../src/pool_filter.c}; N=${NAUTY_DIR:-$HOME/nauty2_9_3}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/pf_pre_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -march=x86-64-v2 -I../src -o $T/pf "$SRC"
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
TO="timeout ${TEST_TIMEOUT:-900}"
# samples (rows by glue_mac --list-rows)
awk 'NR % 16000 == 7' $DATA/ge6_5_5/ge6_5_5_n10.g6 | cut -d' ' -f1 | head -200 > $T/b10.g6
$T/gm --omega 5 --alpha 6 --list-rows $T/b10.g6 > $T/b10.rows 2>/dev/null
awk 'NR % 40000 == 11' $DATA/ge6_5_6/ge6_5_6_n10.g6 | cut -d' ' -f1 | head -100 | $N/complg -q > $T/c10.g6
$T/gm --omega 6 --alpha 6 --list-rows $T/c10.g6 > $T/c10.rows 2>/dev/null
cat data/seeds/ge6_5_6_n11_nr400000_13.g6 | cut -d' ' -f1 | head -300 | $N/complg -q > $T/c11.g6   # fixture = awk 'NR % 400000 == 13' of the unsorted ge6_5_6_n11 (2026-11-07)
$T/gm --omega 6 --alpha 6 --list-rows $T/c11.g6 > $T/c11.rows 2>/dev/null
# verdicts per graph and window, with and without the pre-filter
vpairs() { paste -d' ' <(grep -oE 'w[0-9:]+=[A-Z]+|result=[A-Z]+' $1) <(grep -oE 'w[0-9:]+=[A-Z]+|result=[A-Z]+' $2) | sed -E 's/[^ ]*=//g'; }
bad() { vpairs $1 $2 | awk '$1 != $2 && !($1 == "UNKNOWN" && $2 == "PRUNE")' | wc -l; }
npass() { grep -oE '=PASS' $1 | wc -l; }
decided() { sed -n 's/.*decided \([0-9]*\) of.*/\1/p' $1; }
run() { local tag=$1 rows=$2; shift 2; $TO $T/pf "$@" < $T/$rows > $T/$tag.win 2> $T/$tag.err; $TO $T/pf --no-prefilter "$@" < $T/$rows > $T/${tag}_off.win 2> $T/${tag}_off.err; }
run b10 b10.rows --windows 8:8:10,9:9:10 --omega 5 --alpha 6 --node-limit 5000000
check "B10 (5,6) 8:8:10 + 9:9:10: no verdict changes except UNKNOWN -> PRUNE; PASS cases present (the pre-filter decides $(decided $T/b10.err) here)" \
    "0 yes" "$(bad $T/b10_off.win $T/b10.win) $([ $(npass $T/b10_off.win) -gt 10 ] && echo yes)"
check "B10: PASS count identical with and without" "$(npass $T/b10_off.win)" "$(npass $T/b10.win)"
run c10 c10.rows --windows 9:0:9 --omega 6 --alpha 6 --node-limit 5000000
check "complemented order 10 at (6,6), D = 9 window 9:0:9: no change except UNKNOWN -> PRUNE; PASS cases present" \
    "0 yes" "$(bad $T/c10_off.win $T/c10.win) $([ $(npass $T/c10_off.win) -gt 0 ] && echo yes)"
check "D = 9: PASS count identical" "$(npass $T/c10_off.win)" "$(npass $T/c10.win)"
run c11 c11.rows --windows 8:0:8 --omega 6 --alpha 6 --node-limit 5000000
check "complemented order 11 at (6,6), D = 8 window 8:0:8: identical verdicts; pre-filter decided some" \
    "0 yes" "$(bad $T/c11_off.win $T/c11.win) $([ "$(decided $T/c11.err)" -gt 0 ] && echo yes)"
run single b10.rows --t 8 --lo 8 --hi 10 --omega 5 --alpha 6 --node-limit 5000000
check "single-window form (--t 8 --lo 8 --hi 10): no change except UNKNOWN -> PRUNE; same PASS count; agrees with the multi-window run" \
    "0 $(npass $T/single_off.win) $(grep -oE 'w8:8:10=[A-Z]+' $T/b10.win | sed 's/.*=//' | tr '\n' ' ')" \
    "$(bad $T/single_off.win $T/single.win) $(npass $T/single.win) $(grep -oE 'result=[A-Z]+' $T/single.win | sed 's/.*=//' | tr '\n' ' ')"
# a generous window (3 picks, columns up to 12): the capacity bounds are far from binding, many PASS
run gen b10.rows --windows 3:0:12 --omega 5 --alpha 6 --node-limit 5000000
check "generous window 3:0:12 on the B10 sample: identical verdicts and PASS count (bounds far from binding)" \
    "0 $(npass $T/gen_off.win) yes" "$(bad $T/gen_off.win $T/gen.win) $(npass $T/gen.win) $([ $(npass $T/gen_off.win) -gt 100 ] && echo yes)"
check "--no-prefilter prints no pre-filter line" 0 "$(grep -c 'pre-filter decided' $T/b10_off.err || true)"
# --kappa is not affected
$TO $T/pf --kappa --omega 5 --alpha 6 --t 1 --lo 1 --hi 1 < $T/b10.rows | head -40 > $T/k1.txt
$TO $T/pf --kappa --omega 5 --alpha 6 --t 1 --lo 1 --hi 1 --no-prefilter < $T/b10.rows | head -40 > $T/k2.txt
check "--kappa output identical with and without --no-prefilter" "same" "$(cmp -s $T/k1.txt $T/k2.txt && echo same)"
echo "pool_filter prefilter: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
