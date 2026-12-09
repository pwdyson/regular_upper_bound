#!/bin/bash
# Exact speed-ups of 2026-10-27: (a) window_core.h's vectorised triple fill (per-row degree arrays TS_DR and list
# bitmasks TS_RLM, SSE2 compare) and (b) kappa_core.h mu_of's search over the twin count (3 twins first, then bisection).
# Both must give exactly the old results:
# (1) a -DTRI_CHECK build (every vector fill compared with the scalar one; exit 5 on a difference) runs the window test on
#     the fixtures without a mismatch;
# (2) the window verdicts equal those of the scalar path (-DTS_VEC_MAX=0) on the same fixtures;
# (3) every twin limit (--print-mu, caps 8 and 18) equals the old linear scan's (-DKC_LINEAR_MU).
# Fixtures: tests/data/window_bigrows/*.rows (3 B of 1,115-1,616 rows), tests/data/struct_root_fast/case18.rows (17
# case-18 end checks), case1617.rows (30 case-17 / case-16 windows). WC=<other window_core.h> KC=<other kappa_core.h>
# test other copies (a mutant vector fill must fail (1)). About 5 minutes.
# 2026-11-20: the fill's candidate test is branch-free (TS_X planes) and the degree check is in the vector compare
# (TS_DOKB); (1) also runs an AVX2 TRI_CHECK build when the CPU has AVX2.
set -e
cd "$(dirname "$0")"
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/vecfill_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/pool_filter.c ../src/rows_core.h $T/; cp "${WC:-../src/window_core.h}" $T/window_core.h; cp "${KC:-../src/kappa_core.h}" $T/kappa_core.h
gcc -O3 -march=x86-64-v2 -I$T -o $T/pf $T/pool_filter.c -lm
gcc -O3 -march=x86-64-v2 -DTRI_CHECK -I$T -o $T/pf_chk $T/pool_filter.c -lm
gcc -O3 -march=x86-64-v2 -DTS_VEC_MAX=0 -I$T -o $T/pf_scalar $T/pool_filter.c -lm
gcc -O3 -march=x86-64-v2 -DKC_LINEAR_MU -I$T -o $T/pf_linmu $T/pool_filter.c -lm
B=data/window_bigrows; S=data/struct_root_fast
for f in $B/case18_1115rows.rows $B/eq26_witness1_deg12.rows $S/case18.rows $S/case1617.rows; do [ -s $f ] || { echo "FAIL: missing $f"; exit 1; }; done
O66="--omega 6 --alpha 6 --mu-window --demand-bounds --triple-prop --node-limit 300000"
O56="--omega 5 --alpha 6 --maxreg 6 --mu-window --demand-bounds --triple-prop --node-limit 300000"
run() {   # binary -> all verdicts, one line per input line
    local b=$1
    $b --windows 18:11:19 $O66 --struct-root < $B/case18_1115rows.rows
    $b --windows 18:11:19 $O66 --struct-root < $S/case18.rows
    $b --windows 17:11:19,16:9:19 $O66 --struct-root < $S/case1617.rows
    $b --windows 12:0:12,12:0:25 $O56 < $B/eq26_witness1_deg12.rows
}
set +e; run $T/pf_chk > $T/chk.out 2> $T/chk.err; rc=$?; set -e
check "TRI_CHECK build: no vector/scalar fill mismatch" "0 0" "$rc $(grep -c 'TRI_CHECK' $T/chk.err)"
# (2026-11-20) the AVX2 compare (with the TS_DOKB degree check) is a separate code path: its own TRI_CHECK build
if grep -qw avx2 /proc/cpuinfo; then
    gcc -O3 -march=x86-64-v2 -mavx2 -DTRI_CHECK -I$T -o $T/pf_chk2 $T/pool_filter.c -lm
    set +e; run $T/pf_chk2 > $T/chk2.out 2> $T/chk2.err; rc=$?; set -e
    check "TRI_CHECK build, AVX2: no vector/scalar fill mismatch" "0 0" "$rc $(grep -c 'TRI_CHECK' $T/chk2.err)"
else echo "SKIP: no AVX2 on this CPU"; fi
run $T/pf 2>/dev/null | cut -d' ' -f1-4 | sed 's/ t=.*//' > $T/vec.out
run $T/pf_scalar 2>/dev/null | cut -d' ' -f1-4 | sed 's/ t=.*//' > $T/sca.out
check "verdicts: vector path = scalar path ($(wc -l < $T/vec.out) lines)" "same" "$(cmp -s $T/vec.out $T/sca.out && echo same || echo differ)"
check "verdict lines present" "49" "$(wc -l < $T/vec.out)"
for cap in 8 18; do
    for f in $B/case18_1115rows.rows $S/case18.rows; do $T/pf --t 1 --lo 0 --hi 30 --omega 6 --alpha 6 --print-mu --mu-cap $cap < $f; done > $T/mu_new 2>/dev/null
    for f in $B/case18_1115rows.rows $S/case18.rows; do $T/pf_linmu --t 1 --lo 0 --hi 30 --omega 6 --alpha 6 --print-mu --mu-cap $cap < $f; done > $T/mu_old 2>/dev/null
    $T/pf --t 1 --lo 0 --hi 30 --omega 5 --alpha 6 --maxreg 6 --print-mu --mu-cap $cap < $B/eq26_witness1_deg12.rows >> $T/mu_new 2>/dev/null
    $T/pf_linmu --t 1 --lo 0 --hi 30 --omega 5 --alpha 6 --maxreg 6 --print-mu --mu-cap $cap < $B/eq26_witness1_deg12.rows >> $T/mu_old 2>/dev/null
    check "twin limits, cap $cap: = linear scan ($(wc -l < $T/mu_new) graphs)" "same" "$(cmp -s $T/mu_new $T/mu_old && [ -s $T/mu_new ] && echo same || echo differ)"
done
echo "passed $PASS, failed $FAIL"; [ "$FAIL" -eq 0 ]
