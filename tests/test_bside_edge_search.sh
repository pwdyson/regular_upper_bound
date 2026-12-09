#!/bin/bash
# Test for the B-edge layer (src/prototypes/bside_pilot_20261029/edge_search.h, --edge-search), 2026-10-29.
# Positive controls: the degree-12 splits of the two known order-26 eq6_5_6 witnesses (tests/data/window_bigrows/,
# windows 12:0:12 and 12:2:13 at (5,6) --maxreg 6): the search must report WITNESS, every completion must be clean
# (check_clean --k 6 --max-k 6 --omega 5 --alpha 6) and its labelg form must be exactly that witness (one class, in
# data/eq6_5_6/eq6_5_6_n26_witness_only.g6), the two controls giving the two different witnesses. Negative: the
# degree-11 graph Jk~vnv{K??_ (PRUNE at 14:10:14) has no complete multiset: REFUTED, 0 completions. Option checks.
set -u
cd "$(dirname "$0")"
T=$(mktemp -d "${TMPDIR:-/tmp}/bse_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
P=../src/prototypes/bside_pilot_20261029; N=${NAUTY_DIR:-$HOME/nauty2_9_3}
gcc -O3 -march=x86-64-v2 -I$P -o $T/pf $P/pool_filter.c 2>/dev/null || { echo "FAIL: prototype build"; exit 1; }
gcc -O3 -march=x86-64-v2 -I../src -o $T/cc ../src/check_clean.c -I$N $N/nauty.a 2>/dev/null || CC=../bin/check_clean
CC=${CC:-$T/cc}; [ -x "$CC" ] || CC=../bin/check_clean
$N/labelg -q < ../data/eq6_5_6/eq6_5_6_n26_witness_only.g6 | LC_ALL=C sort > $T/known.can
O="--omega 5 --alpha 6 --maxreg 6 --mu-window --demand-bounds --triple-prop --quad-window --a-degrees --struct-root --struct-test --node-limit 1000000000"
for w in "1 12:0:12" "2 12:2:13"; do set -- $w
    $T/pf --windows $2 $O --edge-search < data/window_bigrows/eq26_witness$1_deg12.rows > $T/w$1.out 2>/dev/null
    check "witness $1 control: result WITNESS" "1" "$(grep -c 'result=WITNESS' $T/w$1.out)"
    awk '/^WITNESS/ {print $2}' $T/w$1.out > $T/w$1.g6
    check "witness $1 control: every completion clean" "$(grep -c . $T/w$1.g6) 0" "$($CC $T/w$1.g6 --k 6 --max-k 6 --omega 5 --alpha 6 2>/dev/null | grep -c .) $($CC $T/w$1.g6 --k 6 --max-k 6 --omega 5 --alpha 6 2>&1 >/dev/null | grep -o 'dirty=[0-9]*' | tr -dc 0-9)"
    $N/labelg -q < $T/w$1.g6 | LC_ALL=C sort -u > $T/w$1.can
    check "witness $1 control: completions = one known witness" "1 1" "$(grep -c . $T/w$1.can) $(LC_ALL=C comm -12 $T/w$1.can $T/known.can | grep -c .)"
done
check "the two controls give the two different known witnesses" "2" "$(cat $T/w1.can $T/w2.can | sort -u | grep -c .)"
grep 'Jk~vnv{K??_' data/bside_pilot/d11_case_rows5.txt > $T/prune.rows
OM="--omega 6 --alpha 5 --maxreg 6 --mu-window --demand-bounds --triple-prop --quad-window --a-degrees --struct-root --struct-test --node-limit 1000000000"
out=$($T/pf --windows 14:10:14 $OM --edge-search < $T/prune.rows 2>/dev/null)
check "PRUNE graph: no complete multiset, REFUTED" "1 0" "$(echo "$out" | grep -c 'complete=0 .*completions=0 result=REFUTED') $(echo "$out" | grep -c '^WITNESS')"
err=$($T/pf --windows 14:10:14 --omega 6 --alpha 5 --maxreg 6 --edge-search < $T/prune.rows 2>&1 >/dev/null); rc=$?
check "--edge-search without a triple option refused" "1 1" "$rc $(echo "$err" | grep -c 'needs a triple option')"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
