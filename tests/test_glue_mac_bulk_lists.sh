#!/bin/bash
# glue_mac bulk triples with per-row S sub-lists and the mask test (2026-10-16) against the old full-list per-vertex loop
# (--bulk-loop): byte-identical stdout and identical per-B statistics (masks, nodes, parents, triple lookups/tests) on
# real samples of the N = 19 pools -- d7 (B11 at (5,6), 620 A7, parent cover), D12 (mirrored (6,5), 138 A), d5 (B13, 29 A,
# with --no-forward-check as run) -- and --check-bulk (every bulk fill against the per-row search) on the d7 and D12
# samples. tests/test_glue_mac.sh covers witness splits with completions. SRC=<other glue_mac.c> tests another copy.
# About 3 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
SRC=${SRC:-../src/glue_mac.c}; DATA=../data; P=../runs/n19_glue_inputs
T=$(mktemp -d "${TMPDIR:-/tmp}/gm_bulk_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -march=x86-64-v2 -I../src -o $T/gm "$SRC"
TO="timeout ${TEST_TIMEOUT:-900}"
[ -s $P/d7_cover.txt ] || { echo "SKIP: N = 19 pools not present"; exit 0; }
st() { grep '^B ' $1 | sed -E 's/ (compat|search)_s=[0-9.]+//g'; }
same() { local tag=$1; shift
    $TO $T/gm "$@" > $T/$tag.new 2> $T/$tag.new.err; $TO $T/gm --bulk-loop "$@" > $T/$tag.old 2> $T/$tag.old.err
    echo "$(cmp -s $T/$tag.new $T/$tag.old && echo same) $(cmp -s <(st $T/$tag.new.err) <(st $T/$tag.old.err) && echo same) $(grep -c '^B ' $T/$tag.new.err)"; }
sed -n '1500001,1500025p' $P/d7_B11_pool.g6 > $T/d7.g6
sed -n '4000001,4000025p' $P/D12_A12c_pool.g6 > $T/D12.g6
sed -n '9000001,9000060p' $P/d5_B13_pool.g6 > $T/d5.g6
check "d7 (25 B x 620 A7, cover): stdout, per-B stats equal --bulk-loop" "same same 25" \
    "$(same d7 --omega 5 --alpha 6 --lo 7 --hi 10 --compute-rows --parents $P/d7_cover.txt $DATA/ge6_4_6/ge6_4_6_n7.g6 $T/d7.g6)"
check "D12 (25 B x 138 A, mirrored): stdout, per-B stats equal --bulk-loop" "same same 25" \
    "$(same D12 --omega 6 --alpha 5 --lo 6 --hi 12 --compute-rows $P/D12_B6_complements.g6 $T/D12.g6)"
check "d5 (60 B x 29 A, --no-forward-check): stdout, per-B stats equal --bulk-loop" "same same 60" \
    "$(same d5 --omega 5 --alpha 6 --lo 5 --hi 12 --compute-rows --no-forward-check $DATA/ge6_4_6/ge6_4_6_n5.g6 $T/d5.g6)"
check "not vacuous: triple lookups occur (d7 sample)" yes "$([ $(grep -oE 'triple_tests=[0-9]+' $T/d7.new.err | cut -d= -f2 | paste -sd+ | bc) -gt 1000 ] && echo yes)"
rc1=0; $TO $T/gm --check-bulk --omega 5 --alpha 6 --lo 7 --hi 10 --compute-rows --parents $P/d7_cover.txt $DATA/ge6_4_6/ge6_4_6_n7.g6 $T/d7.g6 > $T/c1.out 2>/dev/null || rc1=$?
rc2=0; $TO $T/gm --check-bulk --omega 6 --alpha 5 --lo 6 --hi 12 --compute-rows $P/D12_B6_complements.g6 $T/D12.g6 > $T/c2.out 2>/dev/null || rc2=$?
check "--check-bulk passes on the d7 and D12 samples (every fill equals the per-row search)" "0 0" "$rc1 $rc2"
echo "glue_mac bulk lists: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
