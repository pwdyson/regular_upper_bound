#!/bin/bash
# tests for scripts/n18_delta01_build.py (2026-12-08): the (5,6)-graphs of R_ge6 with minimum degree <= 1 by
# construction. Independent reference: the complete order-10 catalogue ge6_5_6_n10.g6 filtered by nauty's pickg -d.
# d0 from ge6_5_5_n9, d1 from the depth-0 rows (glue_mac --list-rows) of ge6_5_5_n8; both canonicalised with labelg.
# If the original run's build.py and its order-16 input are present, the released copy must give the same lines.
set -u
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
NAUTY=${NAUTY_DIR:-$HOME/nauty2_9_3}
B=${BUILD_PY:-../scripts/n18_delta01_build.py}
GM=${GLUE_MAC:-../bin/glue_mac}
[ -x "$GM" ] || { echo "FAIL: no $GM (make bin/glue_mac)"; exit 1; }
T=$(mktemp -d "${TMPDIR:-/tmp}/n18_delta01_test_XXXXXX"); [ -n "${KEEP:-}" ] || trap 'rm -rf "$T"' EXIT
D=../data

# reference: order-10 (5,6) witnesses with minimum degree 0, 1
cut -d' ' -f1 $D/ge6_5_6/ge6_5_6_n10.g6 | $NAUTY/pickg -q -d0 | $NAUTY/labelg -q | sort -u > $T/ref0.can
cut -d' ' -f1 $D/ge6_5_6/ge6_5_6_n10.g6 | $NAUTY/pickg -q -d1 | $NAUTY/labelg -q | sort -u > $T/ref1.can
n0=$(wc -l < $T/ref0.can); n1=$(wc -l < $T/ref1.can)
echo "    reference: $n0 with minimum degree 0, $n1 with minimum degree 1"
check "not vacuous: the reference has graphs of both minimum degrees" "yes yes" "$([ $n0 -gt 0 ] && echo yes) $([ $n1 -gt 0 ] && echo yes)"

python3 -I $B d0 $D/ge6_5_5/ge6_5_5_n9.g6 9 > $T/d0.g6
check "d0: one graph per order-9 (5,5)-graph" "$(wc -l < $D/ge6_5_5/ge6_5_5_n9.g6)" "$(wc -l < $T/d0.g6)"
check "d0 = the order-10 witnesses with minimum degree 0" "$(md5sum < $T/ref0.can)" "$($NAUTY/labelg -q < $T/d0.g6 | sort -u | md5sum)"

$GM --omega 5 --alpha 6 --list-rows $D/ge6_5_5/ge6_5_5_n8.g6 > $T/rows8.txt 2> /dev/null
python3 -I $B d1 $T/rows8.txt 8 > $T/d1.g6
check "d1: one graph per (B, row) pair" "$(awk '{s += NF - 1} END {print s + 0}' $T/rows8.txt)" "$(wc -l < $T/d1.g6)"
# d1 graphs can have minimum degree 0 too (B with an isolated vertex outside the row), so: d1 contains every minimum
# degree 1 witness, and d0 + d1 together are exactly the minimum degree <= 1 witnesses (as the order-18 run used them)
$NAUTY/labelg -q < $T/d1.g6 | sort -u > $T/d1.can
check "d1 contains every order-10 witness with minimum degree 1" 0 "$(comm -23 $T/ref1.can $T/d1.can | wc -l)"
check "d0 + d1 = the order-10 witnesses with minimum degree <= 1" "$(sort -u $T/ref0.can $T/ref1.can | md5sum)" \
    "$({ $NAUTY/labelg -q < $T/d0.g6; cat $T/d1.can; } | sort -u | md5sum)"

# mutant: the row bits read in reverse order (vertex n-1-i) must not give the reference
awk '{printf "%s", $1; for (i = 2; i <= NF; i++) {r = $i; m = 0; for (b = 0; b < 8; b++) if (int(r / 2^b) % 2) m += 2^(7-b); printf " %d", m} print ""}' \
    $T/rows8.txt > $T/rows8_rev.txt
python3 -I $B d1 $T/rows8_rev.txt 8 > $T/d1_rev.g6
check "mutant (row bits reversed) misses minimum degree 1 witnesses" yes \
    "$([ "$($NAUTY/labelg -q < $T/d1_rev.g6 | sort -u | comm -23 $T/ref1.can - | wc -l)" -gt 0 ] && echo yes)"

# order guard
python3 -I $B d0 $D/ge6_5_5/ge6_5_5_n9.g6 10 > /dev/null 2>&1; rc=$?
check "an input of the wrong order is refused (exit 1)" 1 "$rc"

# the original run's script (provenance; skipped where the run directory is not present)
OLD=../runs/n18_delta01_20261029_153344/build.py; D1=$D/ge6_5_5/preprocess/ge6_5_6/ge6_5_5_n16_b_depth0_masks.txt
if [ -s $OLD ] && [ -s $D1 ] && [ -s $D/ge6_5_5/ge6_5_5_n17.g6 ]; then
    head -n 2000 $D1 > $T/d1_16.txt; head -n 2000 $D/ge6_5_5/ge6_5_5_n17.g6 > $T/d0_17.g6
    check "order 18: the released copy = the run's build.py (2,000 order-17 and 2,000 order-16 lines)" "same same" \
        "$(cmp -s <(python3 -I $OLD d0 $T/d0_17.g6) <(python3 -I $B d0 $T/d0_17.g6 17) && echo same) $(cmp -s <(python3 -I $OLD d1 $T/d1_16.txt) <(python3 -I $B d1 $T/d1_16.txt 16) && echo same)"
else
    echo "    (the original run's build.py or its inputs not present: comparison skipped)"
fi
echo "n18_delta01_build: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
