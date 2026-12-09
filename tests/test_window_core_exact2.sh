#!/bin/bash
# Exact speed-ups of 2026-10-27 (second set): kappa_core.h's pair table picks each entry's candidate rows by column
# bitsets (KC_ROWSCAN = the old scan of every row); window_core.h: the fast root check's B-only order-6 rule as one
# bitset per chosen row (SF_CHECK builds compare it with the old per-candidate test), tri_fill_q's pattern test by
# bitmasks and the allowed degrees per candidate set (TS_DOK), the row list and vector arrays in one pass, search2's
# per-node arrays from one buffer. Checks:
# (1) --check-compat (every pair against compat_slow) on the fixtures: 0 mismatches;
# (2) the window verdicts with and without -DKC_ROWSCAN are identical;
# (3) an -DSF_CHECK build runs the fast root check (case 18, the relaxed pass) on the fixtures without a mismatch;
# (4) case 18 with --struct-root-fast: the expected verdicts of tests/data/struct_root_fast/case18_expected.txt.
# WC= / KC= other copies. About 3 minutes.
set -e
cd "$(dirname "$0")"
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/exact2_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/pool_filter.c ../src/rows_core.h $T/; cp "${WC:-../src/window_core.h}" $T/window_core.h; cp "${KC:-../src/kappa_core.h}" $T/kappa_core.h
gcc -O3 -march=x86-64-v2 -I$T -o $T/pf $T/pool_filter.c -lm
gcc -O3 -march=x86-64-v2 -DKC_ROWSCAN -I$T -o $T/pf_rowscan $T/pool_filter.c -lm
gcc -O3 -march=x86-64-v2 -DSF_CHECK -I$T -o $T/pf_sfchk $T/pool_filter.c -lm
B=data/window_bigrows; S=data/struct_root_fast
O66="--omega 6 --alpha 6 --mu-window --demand-bounds --triple-prop --node-limit 200000"
set +e; $T/pf --windows 18:11:19 $O66 --check-compat < $S/case18.rows > /dev/null 2> $T/cc.err; rc=$?; set -e
check "--check-compat on case18.rows: rc 0, no mismatch" "0 0" "$rc $(grep -c mismatch $T/cc.err)"
run() { $1 --windows 18:11:19 $O66 --struct-root < $S/case18.rows; $1 --windows 17:11:19,16:9:19 $O66 < $S/case1617.rows
        $1 --windows 8:0:8 --omega 6 --alpha 6 --node-limit 200000 < $S/case1617.rows; }
run $T/pf 2>/dev/null | cut -d' ' -f1-4 | sed 's/ t=.*//' > $T/a; run $T/pf_rowscan 2>/dev/null | cut -d' ' -f1-4 | sed 's/ t=.*//' > $T/b
check "verdicts: column-bitset pair table = row scan ($(wc -l < $T/a) lines)" "same" "$(cmp -s $T/a $T/b && [ -s $T/a ] && echo same || echo differ)"
set +e; $T/pf_sfchk --windows 18:11:19 $O66 --struct-root-fast < $S/case18.rows > $T/sf.out 2> $T/sf.err; rc=$?; set -e
check "SF_CHECK build, --struct-root-fast on case18.rows: no mismatch" "0 0" "$rc $(grep -c SF_CHECK $T/sf.err)"
exp=$(cut -d' ' -f2 $S/case18_expected.txt | tr '\n' ' ')
got=$($T/pf --windows 18:11:19 --omega 6 --alpha 6 --struct-root-stats --struct-root-fast --mu-window --demand-bounds --triple-prop --node-limit 1 < $S/case18.rows 2>/dev/null | grep -o 'sroot=.' | cut -c7 | tr '\n' ' ')
check "--struct-root-fast case-18 verdicts = case18_expected.txt" "$exp" "$got"
echo "passed $PASS, failed $FAIL"; [ "$FAIL" -eq 0 ]
