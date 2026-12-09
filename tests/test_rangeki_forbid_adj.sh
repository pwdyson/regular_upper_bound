#!/bin/bash
# Test for src/rangeki_hybrid.c (2026-11-02; until 2026-12-07 the prototype
# src/prototypes/rangeki_forbid_20261102/extend_range_k_i_forbid.c, moved unchanged): --forbid-adj V
# (V never adjacent to a new vertex). On the 31 order-18 graphs H with order-20 (6,6) completions (H + u, u = vertex 0
# joined to all of H): with --forbid-adj 0 the order-20 output is, up to isomorphism, exactly the plain run's output
# with u's degree 18 (no vertex of degree 19), i.e. the glue route's 31; without the option the build equals extend_range_k_i;
# --prefix-reuse and the hybrid (--direct-below, --direct-ratio) give identical output.
set -u
cd "$(dirname "$0")"
T=$(mktemp -d "${TMPDIR:-/tmp}/forbid_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
NA=${NAUTY_AVX2:-$HOME/builds_nauty2_9_3/avx2}; L=/usr/bin/nauty-labelg   # NAUTY_AVX2: a nauty 2.9 build with -mavx2
[ -f $NA/nauty.a ] || { echo "SKIP: no $NA/nauty.a"; exit 0; }
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -I../src -I$NA -o $T/rf ../src/rangeki_hybrid.c $NA/nauty.a -lm 2> $T/b.err || { echo "FAIL: build"; cat $T/b.err; exit 1; }
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -I../src -I$NA -o $T/rk ../src/extend_range_k_i.c $NA/nauty.a -lm 2> $T/b2.err || { echo "FAIL: build extend_range_k_i"; exit 1; }
D=data/forbid_adj   # (2026-12-07) fixtures from runs/n18_rows_profile_20261102_020306 (consec_ufirst: its first 3,000 lines)
[ -s $D/g0r_ufirst.g6 ] && [ -s $D/glue20.can ] || { echo "FAIL: fixtures missing"; exit 1; }
A="--to 21 --save-from 20 --omega 6 --alpha 6 --skip-base-check --skip-canonical-parent --threads 1"
$T/rf 6 $D/g0r_ufirst.g6 $T/f $A --forbid-adj 0 > /dev/null 2>&1; $T/rf 6 $D/g0r_ufirst.g6 $T/p $A > /dev/null 2>&1
$T/rk 6 $D/g0r_ufirst.g6 $T/k $A > /dev/null 2>&1
check "no --forbid-adj: same output as extend_range_k_i" "same" "$(cmp -s $T/p.g6 $T/k.g6 && echo same)"
awk '$1 == 20 { print $2 }' $T/f.g6 | $L -q 2> /dev/null | LC_ALL=C sort -u > $T/f20
awk '$1 == 20 { print $2 }' $T/p.g6 | /usr/bin/nauty-pickg -q -D18 2> /dev/null | $L -q 2> /dev/null | LC_ALL=C sort -u > $T/p20
check "--forbid-adj 0: = the plain output with maximum degree 18 (u not joined to the new vertex)" "same 31" "$(cmp -s $T/f20 $T/p20 && echo same) $(grep -c . $T/f20)"
check "--forbid-adj 0: = the glue route's 31" "same" "$(cmp -s $T/f20 $D/glue20.can && echo same)"
check "--forbid-adj 0: no order-20 output with a degree-19 vertex" "0" "$(awk '$1 == 20 { print $2 }' $T/f.g6 | /usr/bin/nauty-pickg -q -D19 2> /dev/null | grep -c .)"
# --prefix-reuse (2026-11-02): identical output on 3,000 consecutive sorted inputs (u first) and on the 31
if [ -s $D/consec_ufirst_head3000.g6 ]; then head -3000 $D/consec_ufirst_head3000.g6 > $T/c.g6
  $T/rf 6 $T/c.g6 $T/c0 $A --forbid-adj 0 > /dev/null 2>&1; $T/rf 6 $T/c.g6 $T/c1 $A --forbid-adj 0 --prefix-reuse > /dev/null 2> $T/c1.err
  check "--prefix-reuse: identical output on 3,000 consecutive sorted inputs, levels reused" "same 1" "$(cmp -s $T/c0.g6 $T/c1.g6 && echo same) $(awk '/prefix-reuse:/ { print ($4 * 2 > $6) ? 1 : 0 }' $T/c1.err)"
fi
$T/rf 6 $D/g0r_ufirst.g6 $T/q $A --forbid-adj 0 --prefix-reuse > /dev/null 2>&1
check "--prefix-reuse + --forbid-adj 0: the glue route's 31" "same" "$(awk '$1 == 20 { print $2 }' $T/q.g6 | $L -q 2> /dev/null | LC_ALL=C sort -u | cmp -s - $D/glue20.can && echo same)"
# --direct-below / --direct-ratio (2026-11-02, the hybrid): identical output with every root level direct, with the
# tuned ratio, with a fixed threshold, with and without --prefix-reuse; the 31
if [ -s $T/c.g6 ]; then
  for o in "--direct-below 100000" "--direct-ratio 128" "--direct-below 64" "--direct-ratio 128 --prefix-reuse"; do
    $T/rf 6 $T/c.g6 $T/h $A --forbid-adj 0 $o > /dev/null 2> $T/h.err
    check "hybrid $o: identical output on 3,000 consecutive, direct tests used" "same 1" "$(cmp -s $T/c0.g6 $T/h.g6 && echo same) $(awk '/^direct/ { print ($NF + 0 > 0 || $(NF-2) + 0 > 0) ? 1 : 0 }' $T/h.err)"
  done
fi
$T/rf 6 $D/g0r_ufirst.g6 $T/q2 $A --forbid-adj 0 --direct-below 100000 > /dev/null 2>&1
check "hybrid, every level direct: the glue route's 31" "same" "$(awk '$1 == 20 { print $2 }' $T/q2.g6 | $L -q 2> /dev/null | LC_ALL=C sort -u | cmp -s - $D/glue20.can && echo same)"
err=$($T/rf 6 $D/g0r_ufirst.g6 $T/x $A --forbid-adj 40 2>&1 > /dev/null); rc=$?
check "--forbid-adj 40 refused" "1 1" "$rc $(echo "$err" | grep -c 'forbid-adj: 0..31')"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
