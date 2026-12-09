#!/bin/bash
# Test for glue_mac --prefix-reuse (prototype 2026-11-02 src/prototypes/rows_prefix_20261102/, in src/glue_mac.c since
# 2026-11-07; SRC=<other glue_mac.c> tests another copy): it reuses rows_incremental's levels across consecutive B lines
# that share their first vertices. The output must equal glue_mac's (src/glue_mac.c) without the option: --list-rows on 400 consecutive sorted order-11 ge6_5_5 (rows
# non-empty, much sharing), the same lines shuffled, a mix of orders 10 and 11 interleaved (the order change must reset),
# each line twice in a row (full reuse); the glue (--compute-rows) of 200 of them x 20 order-6 ge6_4_6 at [6, 10];
# the 31 order-18 graphs with order-20 completions (complemented) x K1 at (6,6) [1, 19]. Plus the reuse count on stderr.
set -u
cd "$(dirname "$0")"
T=$(mktemp -d "${TMPDIR:-/tmp}/prefix_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
${CC:-cc} -O3 -mpopcnt -I../src -o $T/gm ../src/glue_mac.c -lm 2> $T/b1.err || { echo "FAIL: build glue_mac"; exit 1; }
${CC:-cc} -O3 -mpopcnt -I../src -o $T/gp ${SRC:-../src/glue_mac.c} -lm 2> $T/b2.err || { echo "FAIL: build glue_mac (prefix copy)"; cat $T/b2.err; exit 1; }
# (2026-12-07) fixture = LC_ALL=C sort of the first 40,000 order-11 ge6_5_5 graphs, first 400 (the catalogue is 78M lines)
cp data/catalogue_samples/ge6_5_5_n11_head40000_sorted400.g6 $T/s11.g6
same() {   # same NAME ARGS... : plain vs --prefix-reuse, byte-identical stdout
    local name=$1; shift
    $T/gm "$@" > $T/a.out 2> /dev/null; $T/gp --prefix-reuse "$@" > $T/b.out 2> $T/b.err
    check "$name: identical output ($(grep -c . $T/a.out) lines)" "same" "$(cmp -s $T/a.out $T/b.out && echo same)"; }
same "sorted order-11, --list-rows" --omega 5 --alpha 6 --list-rows $T/s11.g6
check "sorted order-11: levels reused (> half)" "1" "$(awk '/prefix-reuse:/ { print ($4 * 2 > $6) ? 1 : 0 }' $T/b.err)"
check "sorted order-11: rows non-empty (the test is not vacuous)" "1" "$([ "$(grep -c . $T/a.out)" -gt 100 ] && echo 1)"
shuf --random-source=<(yes) $T/s11.g6 > $T/sh.g6; same "shuffled, --list-rows" --omega 5 --alpha 6 --list-rows $T/sh.g6
head -200 ../data/ge6_5_5/ge6_5_5_n10.g6 | LC_ALL=C sort > $T/s10.g6; paste -d'\n' $T/s10.g6 <(head -200 $T/s11.g6) > $T/mix.g6
same "orders 10 and 11 interleaved, --list-rows" --omega 5 --alpha 6 --list-rows $T/mix.g6
awk '{ print; print }' $T/s11.g6 > $T/dup.g6; same "each line twice, --list-rows" --omega 5 --alpha 6 --list-rows $T/dup.g6
head -20 ../data/ge6_4_6/ge6_4_6_n6.g6 > $T/a6.g6; head -200 $T/s11.g6 > $T/s200.g6
same "glue --compute-rows x 20 order-6 A at [6, 10]" --omega 5 --alpha 6 --lo 6 --hi 10 --compute-rows $T/a6.g6 $T/s200.g6
# (2026-12-07) fixtures: rowsB.g6 + sc.g6 of runs/n18_rows_profile_20261102_020306 (first 331 lines), K1c.g6 of
# runs/n18_d12_to_66_n20_n21_20261101_141229
D=data/glue_mac_prefix; K=$D/K1c.g6
if [ -s $D/r18_331.g6 ] && [ -s $K ]; then
  cp $D/r18_331.g6 $T/r18.g6
  same "31 order-18 with completions + 300 without, x K1 at (6,6) [1, 19]" --omega 6 --alpha 6 --lo 1 --hi 19 --compute-rows $K $T/r18.g6
  check "  ... 31 completions" "31" "$(grep -cvE '^(COUNT|DONE)' $T/a.out)"
else echo "SKIP: order-18 case (run files not present)"; fi
# (2026-11-07) graphs whose rows die out part-way (many order-16 eq6_4_6 complements have none): a later graph sharing a
# longer prefix must not reuse levels the dead one never computed (the pf_valid guard)
cat data/catalogue_samples/eq6_4_6_n16_head3000.g6 | ${NAUTY_COMPLG:-nauty-complg} -q | LC_ALL=C sort | head -300 > $T/e16.g6
$T/gm --omega 6 --alpha 5 --maxreg 6 --list-rows $T/e16.g6 > $T/e16a 2>/dev/null; $T/gp --omega 6 --alpha 5 --maxreg 6 --list-rows --prefix-reuse $T/e16.g6 > $T/e16b 2>/dev/null
check "rows dying out part-way (300 sorted complemented order-16 eq A, some with rows, most without): same output" \
  "same yes" "$(cmp -s $T/e16a $T/e16b && echo same) $([ -s $T/e16a ] && [ $(grep -c . $T/e16a) -lt 300 ] && echo yes)"
# fixture data/glue_mac_prefix/guard_e16c.g6: 21 consecutive sorted complemented order-16 eq A (lines 117,922-117,942 of the
# first 200,000 of eq6_4_6_n16, sorted) where a graph's rows die out and a later line shares a longer prefix -- reusing
# the levels beyond the dead one's last computed level (no pf_valid guard) gives wrong rows here
$T/gm --omega 6 --alpha 5 --maxreg 6 --list-rows data/glue_mac_prefix/guard_e16c.g6 > $T/ga 2>/dev/null
$T/gp --omega 6 --alpha 5 --maxreg 6 --list-rows --prefix-reuse data/glue_mac_prefix/guard_e16c.g6 > $T/gb 2>/dev/null
check "guard fixture (rows dying out, then a longer shared prefix): same output" "same" "$(cmp -s $T/ga $T/gb && echo same)"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
