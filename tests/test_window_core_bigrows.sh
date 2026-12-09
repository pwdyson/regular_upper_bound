#!/bin/bash
# Colouring / demand bounds on B with more than 1,024 rows, and --triple-memo-bits (2026-10-27).
# window_core.h's colour classes used to hold at most 1,024 rows (CW <= 17), so above that --clique-bound and
# --demand-bounds silently did nothing -- on exactly the hardest end checks. Fixtures (tests/data/window_bigrows/):
#   case18_1115rows.rows   one of quarter 3's 58 hardest T <= 31 case-18 end checks (1,115 rows; window 18:11:19 at
#                          (6,6)): UNKNOWN at 1e7 before the fix, closed only at 1e8 in the post-pass
#   eq26_witness{1,2}_deg12.rows  the order-13 non-neighbourhoods of a degree-12 vertex of the two known order-26
#                          eq6_5_6 witnesses (1,616 and 1,318 rows): real completions exist, so every window containing
#                          the witness's degrees must PASS (positive controls)
# (1) the hard graph is PRUNE at 2e6 nodes (fails on the old window_core.h: UNKNOWN);
# (2) both witnesses PASS (tight window and [0, 25]);
# (3) --triple-memo-bits 21 gives the same verdict as the default, with no evictions; bad values are rejected.
# WC=<other window_core.h> PFC=<other pool_filter.c> test other copies (the pair from before the fix fails check 1:
# UNKNOWN). About 1 minute.
set -e
cd "$(dirname "$0")"
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
D=data/window_bigrows
T=$(mktemp -d "${TMPDIR:-/tmp}/bigrows_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/kappa_core.h ../src/rows_core.h $T/; cp "${PFC:-../src/pool_filter.c}" $T/pool_filter.c; cp "${WC:-../src/window_core.h}" $T/window_core.h
gcc -O3 -march=x86-64-v2 -I$T -o $T/pf $T/pool_filter.c -lm
for f in case18_1115rows eq26_witness1_deg12 eq26_witness2_deg12; do [ -s $D/$f.rows ] || { echo "FAIL: missing $D/$f.rows"; exit 1; }; done
verd() { cut -d' ' -f3- | sed 's/ t=.*//'; }
O66="--windows 18:11:19 --omega 6 --alpha 6 --mu-window --demand-bounds --triple-prop --struct-root --node-limit 2000000"
check "case 18, 1,115 rows: PRUNE at 2e6 with the bounds active" "w18:11:19=PRUNE" "$($T/pf $O66 < $D/case18_1115rows.rows 2>/dev/null | verd)"
O56="--omega 5 --alpha 6 --maxreg 6 --mu-window --demand-bounds --triple-prop --node-limit 2000000"
check "eq witness 1 (1,616 rows): PASS" "w12:0:12=PASS w12:0:25=PASS" "$($T/pf --windows 12:0:12,12:0:25 $O56 < $D/eq26_witness1_deg12.rows 2>/dev/null | verd)"
check "eq witness 2 (1,318 rows): PASS" "w12:2:13=PASS w12:0:25=PASS" "$($T/pf --windows 12:2:13,12:0:25 $O56 < $D/eq26_witness2_deg12.rows 2>/dev/null | verd)"
if grep -q 'triple-memo-bits' $T/pool_filter.c && grep -q TRI_BITS $T/window_core.h; then
    $T/pf $O66 --triple-memo-bits 21 < $D/case18_1115rows.rows > $T/m21.out 2> $T/m21.err
    check "--triple-memo-bits 21: same verdict" "w18:11:19=PRUNE" "$(verd < $T/m21.out)"
    check "--triple-memo-bits 21: no evictions" "0" "$(grep -o '[0-9]* evictions' $T/m21.err | cut -d' ' -f1)"
    check "--triple-memo-bits 5 rejected" "1" "$($T/pf $O66 --triple-memo-bits 5 < /dev/null > /dev/null 2>&1; echo $?)"
fi
echo "passed $PASS, failed $FAIL"; [ "$FAIL" -eq 0 ]
