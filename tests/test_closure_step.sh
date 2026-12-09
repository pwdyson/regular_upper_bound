#!/bin/bash
# test_closure_step.sh (2026-12-07) -- scripts/closure_step.sh, run as a fleet host runs it (step, rangeki_avx2 / _sse42,
# labelg, g6_deletions.py side by side), on tests/data/closure/ge6_3_6_n12.g6 (the complete order-12 Rge6(n;3,6) list, 327
# graphs, labelg form, sorted; from data/ge6_3_6, count = ge6_3_6_counts.txt):
#  (1) the whole list as one batch: closed (missing 0, notregen 0), children = 327, DONE 327;
#  (2) three contiguous batches: each closed, graphs sum to 327;
#  (3) mutants: the list without graph X (X = lines 1, 100, 200, 327), batch = that list: X is reported MISSING, and only X;
#  (4) a batch line in a non-canonical labelling is reported NOTREGEN (the self-check works);
#  (5) rangeki_sse42 forced: byte-identical output to the avx2 run;
#  (6) refusals (rc 1, no DONE): no list; mixed orders; an unsorted list; (7) an empty batch: DONE 0.
cd "$(dirname "$0")/.." || exit 1
G=$PWD; F=$G/tests/data/closure; LGB=${LABELG:-${NAUTY:-$HOME/nauty2_9_3}/labelg}  # as the release Makefile's NAUTY
for f in $G/bin/rangeki_avx2 $G/bin/rangeki_sse42 $LGB; do [ -x "$f" ] || { echo "SKIP: $f missing"; exit 0; }; done
T=$(mktemp -d "${TMPDIR:-/tmp}/closure_test_XXXXXX"); trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
H=$T/host; mkdir $H; cp scripts/closure_step.sh scripts/g6_deletions.py bin/rangeki_avx2 bin/rangeki_sse42 $LGB $H/
cp $F/ge6_3_6_n12.g6 $H/list.g6
O="--omega 3 --alpha 6 --list list.g6"
run() { (cd $H && bash closure_step.sh 6 "$1" "$2" $3 > "$2.err" 2>&1); }
sumf() { grep '^CLOSUM' "$1" | sed 's/.*graphs=\([0-9]*\).*children=\([0-9]*\) missing=\([0-9]*\) notregen=\([0-9]*\)/\1 \2 \3 \4/'; }
ulimit -v 2000000 2> /dev/null
# (1)
cp $F/ge6_3_6_n12.g6 $H/b1.g6; run b1.g6 o1 "$O"; rc=$?
check "(1) whole list: rc 0; graphs children missing notregen; DONE" "0 327 327 0 0 DONE 327" "$rc $(sumf $H/o1.g6) $(tail -1 $H/o1.g6)"
# (2)
split -l 110 -d $F/ge6_3_6_n12.g6 $H/s_; tot=0; bad=0
for b in $H/s_0*; do run $(basename $b) $(basename $b).o "$O" || bad=$((bad+1)); set -- $(sumf $b.o.g6); tot=$((tot + $1)); [ "$3$4" = 00 ] || bad=$((bad+1)); done
check "(2) three batches: all closed, graphs sum 327" "0 327" "$bad $tot"
# (3)
for i in 1 100 200 327; do X=$(sed -n ${i}p $F/ge6_3_6_n12.g6); grep -vxF -- "$X" $F/ge6_3_6_n12.g6 > $H/l3.g6; cp $H/l3.g6 $H/b3.g6
  run b3.g6 o3 "--omega 3 --alpha 6 --list l3.g6"
  check "(3) list without line $i: exactly that graph MISSING" "1 1 0" "$(grep -c '^MISSING' $H/o3.g6) $(grep -cxF -- "MISSING $X" $H/o3.g6) $(grep -c '^NOTREGEN' $H/o3.g6)"
done
# (4)
cat $F/noncanon_n12.g6 > $H/b4.g6; run b4.g6 o4 "$O"
check "(4) non-canonical batch line: NOTREGEN, the line itself" "1 NOTREGEN $(cat $F/noncanon_n12.g6)" "$(grep -c '^NOTREGEN' $H/o4.g6) $(grep '^NOTREGEN' $H/o4.g6)"
# (5)
run b1.g6 o5 "$O --ext-bin rangeki_sse42"
check "(5) rangeki_sse42 output = avx2 output" "same" "$(cmp -s $H/o1.g6 $H/o5.g6 && echo same)"
# (6)
run b1.g6 o6 "--omega 3 --alpha 6 --list nolist.g6"; rc=$?
check "(6) no list: rc 1, no output" "1 0" "$rc $([ -e $H/o6.g6 ] && echo 1 || echo 0)"
{ head -3 $F/ge6_3_6_n12.g6; cat $F/one_n11.g6; } > $H/b6.g6; run b6.g6 o6b "$O"; rc=$?
check "(6) mixed orders: rc 1, no output" "1 0" "$rc $([ -e $H/o6b.g6 ] && echo 1 || echo 0)"
sort -r $F/ge6_3_6_n12.g6 > $H/rev.g6; run b1.g6 o6c "--omega 3 --alpha 6 --list rev.g6"; rc=$?
check "(6) unsorted list: rc 1, no output" "1 0" "$rc $([ -e $H/o6c.g6 ] && echo 1 || echo 0)"
# (7)
: > $H/b7.g6; run b7.g6 o7 "$O"; rc=$?
check "(7) empty batch: rc 0, DONE 0" "0 DONE 0" "$rc $(tail -1 $H/o7.g6)"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
