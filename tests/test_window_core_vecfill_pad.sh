#!/bin/bash
# The vectorised triple fill (window_core.h tri_fill, 9f2b7d8) reads each row's degree array TS_DR 64 bytes per list word;
# the array was TS_N + 16 bytes, so when TS_N % 64 was 1..47 the last block read past its end (2026-10-28: plan B stage 2,
# B = JzY[CL_CcO?, segfaulted on every fleet host). An AddressSanitizer build of pool_filter runs that B (rows by
# glue_mac --omega 6 --alpha 6 --list-rows; fixture tests/data/vecfill_pad/planB_s2_JzY.rows) with the stage-2 options:
# no ASan report, exit 0, and the same verdict as the scalar path (-DTS_VEC_MAX=0). WC=<other window_core.h> tests
# another copy (9de066e's fails). About 10 seconds.
set -e
cd "$(dirname "$0")"
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
F=data/vecfill_pad/planB_s2_JzY.rows; [ -s $F ] || { echo "FAIL: missing $F"; exit 1; }
T=$(mktemp -d "${TMPDIR:-/tmp}/vecfill_pad_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/pool_filter.c ../src/kappa_core.h ../src/rows_core.h $T/; cp "${WC:-../src/window_core.h}" $T/window_core.h
gcc -O1 -g -fsanitize=address -fno-omit-frame-pointer -march=x86-64-v2 -I$T -o $T/pf_asan $T/pool_filter.c -lm
gcc -O3 -march=x86-64-v2 -DTS_VEC_MAX=0 -I$T -o $T/pf_scalar $T/pool_filter.c -lm
O="--windows 8:0:8 --omega 6 --alpha 6 --mu-window --demand-bounds --triple-prop --node-limit 100000"
set +e; (ulimit -Sv unlimited; ASAN_OPTIONS=detect_leaks=0 exec $T/pf_asan $O < $F > $T/a.out 2> $T/a.err); rc=$?; set -e   # lift a soft ulimit -v: ASan reserves ~15 TB (2026-11-12)
check "ASan build on the plan B stage-2 B: exit 0, no ASan report" "0 0" "$rc $(grep -c 'AddressSanitizer' $T/a.err)"
check "verdict = scalar path" "$($T/pf_scalar $O < $F 2>/dev/null | cut -d' ' -f3)" "$(cut -d' ' -f3 < $T/a.out)"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
