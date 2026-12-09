#!/bin/bash
# Regression tests for gluing/scripts/window_rows_step.sh (worker step: glue_mac --list-rows + pool_filter windows).
# Reference: glue --depth0-list then pool_filter for each window, joined by hand.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/window_rows_step_test_XXXXXX"); trap 'rm -rf $T' EXIT
TO="timeout ${TEST_TIMEOUT:-600}"
mkdir -p $T/bin
cp "${SRC:-../scripts/window_rows_step.sh}" $T/bin/window_rows_step.sh; chmod +x $T/bin/window_rows_step.sh
gcc -O3 -march=x86-64-v2 -o $T/bin/glue_mac ../src/glue_mac.c -I../src
gcc -O3 -march=x86-64-v2 -o $T/bin/pool_filter ../src/pool_filter.c -I../src
gcc -O3 -mpopcnt -I../src -I$HOME/builds_nauty2_9_3/avx2 -o $T/glue ../src/glue.c $HOME/builds_nauty2_9_3/avx2/nauty.a -lm
P="--b-only-pruning --case2-pruning --precompute-masks"
awk '{print $1, "kappa=7"}' data/catalogue_samples/ge6_5_5_n11_first300k_every1000.g6 > $T/batch.g6   # 300 spread graphs, trailing field

# reference
cut -d' ' -f1 $T/batch.g6 > $T/b.g6
$T/glue 6 --omega 5 --alpha 6 ../data/K1/K1.g6 $T/b.g6 $T/l.txt $P --depth0-list > /dev/null 2>&1; grep -vE '^(COUNT|DONE)' $T/l.txt > $T/l.m
awk '{print $1, "rows=" NF-1}' $T/l.m > $T/ref.txt
for w in 8:8:10 7:6:10; do IFS=: read -r t lo hi <<< "$w"
    $T/bin/pool_filter --t $t --lo $lo --hi $hi --omega 5 --alpha 6 --node-limit 5000000 < $T/l.m | sed -E 's/.*result=([A-Z]+).*/\1/' > $T/r.txt
    paste -d' ' $T/ref.txt <(sed "s/^/w$w=/" $T/r.txt) > $T/ref2.txt; mv $T/ref2.txt $T/ref.txt
done
awk '$3 !~ /=PRUNE$/ || $4 !~ /=PRUNE$/' $T/ref.txt > $T/expect.txt

# the step, as worker.py calls it
$TO $T/bin/window_rows_step.sh 6 $T/batch.g6 $T/out --omega 5 --alpha 6 --node-limit 5000000 --window 8:8:10 --window 7:6:10
check "kept lines equal the glue + pool_filter reference ($(wc -l < $T/expect.txt) of 300)" same "$(cmp -s $T/expect.txt <(grep -v '^DONE' $T/out.g6) && echo same)"
check "DONE counts every batch graph" "DONE 300" "$(tail -1 $T/out.g6)"
check "the reference keeps some and prunes some" yes "$([ $(wc -l < $T/expect.txt) -gt 0 ] && [ $(wc -l < $T/expect.txt) -lt 300 ] && echo yes)"
check "temp files cleaned up" 0 "$(ls -d $T/window_rows_step.* 2>/dev/null | wc -l)"

# pool_filter window options pass through (2026-10-26): with --mu-window --demand-bounds --triple-prop the kept lines equal
# pool_filter run by hand with the same options on the reference rows
F="--mu-window --demand-bounds --triple-prop"
cp $T/ref.txt $T/reff.txt; awk '{print $1, $2}' $T/ref.txt > $T/reff.txt
for w in 8:8:10 7:6:10; do
    $T/bin/pool_filter --windows $w --omega 5 --alpha 6 --node-limit 5000000 $F < $T/l.m | sed -E 's/.*=([A-Z]+) t=.*/\1/' > $T/rf.txt
    paste -d' ' $T/reff.txt <(sed "s/^/w$w=/" $T/rf.txt) > $T/reff2.txt; mv $T/reff2.txt $T/reff.txt
done
awk '$3 !~ /=PRUNE$/ || $4 !~ /=PRUNE$/' $T/reff.txt > $T/expectf.txt
$TO $T/bin/window_rows_step.sh 6 $T/batch.g6 $T/outf --omega 5 --alpha 6 --node-limit 5000000 $F --window 8:8:10 --window 7:6:10
check "with $F: kept lines equal pool_filter by hand ($(wc -l < $T/expectf.txt) kept, $(wc -l < $T/expect.txt) without)" \
    "same yes" "$(cmp -s $T/expectf.txt <(grep -v '^DONE' $T/outf.g6) && echo same) $([ $(wc -l < $T/expectf.txt) -le $(wc -l < $T/expect.txt) ] && echo yes)"
# 2026-11-19: --relabel-asc and --a-degrees-future pass through (they may only turn UNKNOWN into PRUNE): DONE 300, kept lines a
# subset of the run without them
$TO $T/bin/window_rows_step.sh 6 $T/batch.g6 $T/outr --omega 5 --alpha 6 --node-limit 5000000 $F --relabel-asc --a-degrees-future --window 8:8:10 --window 7:6:10; rc=$?
check "--relabel-asc --a-degrees-future pass through: rc 0, DONE 300, kept a subset" "0 DONE 300 0" \
    "$rc $(tail -1 $T/outr.g6) $(comm -13 <(grep -v '^DONE' $T/outf.g6 | awk '{print $1}' | sort) <(grep -v '^DONE' $T/outr.g6 | awk '{print $1}' | sort) | wc -l)"
rc=0; $T/bin/window_rows_step.sh 6 $T/batch.g6 $T/outx --omega 5 --alpha 6 --bogus-flag --window 8:8:10 > /dev/null 2>&1 || rc=$?
check "an unknown option is still refused" 2 "$rc"

# failures: no DONE line, non-zero exit
rm -f $T/out2.g6; rc=0; $T/bin/window_rows_step.sh 6 $T/batch.g6 $T/out2 --omega 5 --alpha 6 > /dev/null 2>&1 || rc=$?
check "no --window: refused, no output" "2 no" "$rc $([ -e $T/out2.g6 ] && echo yes || echo no)"
mv $T/bin/pool_filter $T/bin/pf_away; rm -f $T/out3.g6; rc=0
$T/bin/window_rows_step.sh 6 $T/batch.g6 $T/out3 --omega 5 --alpha 6 --window 8:8:10 > /dev/null 2>&1 || rc=$?
check "pool_filter missing: non-zero exit, no DONE line" "yes no" "$([ $rc -ne 0 ] && echo yes) $(grep -q '^DONE' $T/out3.g6 2>/dev/null && echo yes || echo no)"

# output base = the input name (2026-10-29)
cp $T/batch.g6 $T/same.g6; h=$(cksum < $T/same.g6)
rc=0; $T/bin/window_rows_step.sh 6 $T/same.g6 $T/same --omega 5 --alpha 6 --window 8:8:10 2> $T/same.err > /dev/null || rc=$?
check "output = input refused, input unchanged" "2 1 $h" "$rc $(grep -c 'is the input file' $T/same.err) $(cksum < $T/same.g6)"

# 2026-11-07: --merged (pool_filter --compute-rows), --complement, --require-sorted, --pf-bin
cp ../scripts/check_sorted.sh $T/bin/; [ -f $T/bin/pool_filter ] || mv $T/bin/pf_away $T/bin/pool_filter   # (moved away above)
W="--omega 5 --alpha 6 --node-limit 5000000 --window 8:8:10 --window 7:6:10"
$T/bin/window_rows_step.sh 6 $T/batch.g6 $T/d1 $W 2> /dev/null; $T/bin/window_rows_step.sh 6 $T/batch.g6 $T/m1 $W --merged 2> /dev/null
check "--merged = default (300 order-11 ge6_5_5, two windows; $(grep -vc DONE $T/d1.g6) kept)" "same" "$(cmp -s $T/d1.g6 $T/m1.g6 && echo same)"
head -200 data/seeds/eq6_4_6_n13_head400.g6 | cut -d' ' -f1 | sort > $T/eqa.g6   # fixture = head of the unsorted eq6_4_6_n13 (2026-11-07)
${NAUTY_COMPLG:-nauty-complg} -q < $T/eqa.g6 > $T/eqac.g6
WE="--omega 6 --alpha 5 --maxreg 6 --node-limit 100000 --window 12:11:16 --window 13:11:16 --window 13:2:20"   # (13:2:20 without the strong options: loose, so PASS / UNKNOWN lines are kept; with them all 200 PRUNE)
$T/bin/window_rows_step.sh 6 $T/eqac.g6 $T/d2 $WE 2> /dev/null
NAUTY_COMPLG=/nonexistent/complg $T/bin/window_rows_step.sh 6 $T/eqa.g6 $T/m2 $WE --merged --complement --require-sorted 2> /dev/null; rc=$?
check "--complement --merged --require-sorted on stored eq A = default on the complements (no complg: pool_filter --complement-graph)" "0 same" "$rc $(cmp -s $T/d2.g6 $T/m2.g6 && echo same)"
check "  ... not vacuous (some kept, DONE 200)" "yes DONE 200" "$([ $(grep -vc DONE $T/d2.g6) -gt 0 ] && echo yes) $(tail -1 $T/m2.g6)"
shuf --random-source=<(yes) $T/eqa.g6 > $T/eqs.g6
rc=0; $T/bin/window_rows_step.sh 6 $T/eqs.g6 $T/m3 $WE --merged --require-sorted 2> $T/m3.err || rc=$?
check "--require-sorted: unsorted batch refused (exit 1, no DONE)" "1 no" "$rc $(grep -q '^DONE' $T/m3.g6 2>/dev/null && echo yes || echo no)"
rc=0; $T/bin/window_rows_step.sh 6 $T/batch.g6 $T/m4 $W --merged --pf-bin pool_filter_nosuch 2> /dev/null || rc=$?
check "--pf-bin missing binary: non-zero exit, no DONE" "yes no" "$([ $rc -ne 0 ] && echo yes) $(grep -q '^DONE' $T/m4.g6 2>/dev/null && echo yes || echo no)"
# --pf-bin auto: marker wrappers show which build ran (this host has AVX2 -> pool_filter_avx2; without it -> _sse42)
for v in avx2 sse42; do printf '#!/bin/bash\necho %s >> "%s"\nexec "%s" "$@"\n' $v $T/which.log $T/bin/pool_filter > $T/bin/pool_filter_$v; chmod +x $T/bin/pool_filter_$v; done
: > $T/which.log; $T/bin/window_rows_step.sh 6 $T/batch.g6 $T/m5 $W --merged --pf-bin auto 2> /dev/null; rc=$?
exp=sse42; grep -qw avx2 /proc/cpuinfo && exp=avx2
check "--pf-bin auto: picks pool_filter_$exp here, same output as --merged" "0 $exp same" "$rc $(cat $T/which.log) $(cmp -s $T/m1.g6 $T/m5.g6 && echo same)"
rm $T/bin/pool_filter_avx2; : > $T/which.log; $T/bin/window_rows_step.sh 6 $T/batch.g6 $T/m6 $W --merged --pf-bin auto 2> /dev/null
check "--pf-bin auto without pool_filter_avx2: pool_filter_sse42" "sse42" "$(cat $T/which.log)"
# 2026-11-13 (review F4b): --tally -- "ROWSTALLY <graphs> <no rows> <pruned with rows> <kept>" just before DONE, nothing else changed
$T/bin/window_rows_step.sh 6 $T/batch.g6 $T/t1 $W --tally 2> /dev/null
nk=$(grep -vc DONE $T/d1.g6); nr=$(grep -c . $T/l.m)
check "--tally (default path): output = without --tally plus one ROWSTALLY line before DONE" "same ROWSTALLY" \
  "$(cmp -s $T/d1.g6 <(grep -v '^ROWSTALLY ' $T/t1.g6) && echo same) $(tail -2 $T/t1.g6 | head -1 | cut -d' ' -f1)"
check "--tally fields: 300 graphs, no rows = 300 - glue's row lists ($nr), pruned with rows = $nr - $nk, kept = $nk" \
  "ROWSTALLY 300 $((300 - nr)) $((nr - nk)) $nk" "$(grep '^ROWSTALLY ' $T/t1.g6)"
$T/bin/window_rows_step.sh 6 $T/batch.g6 $T/t2 $W --merged --tally 2> /dev/null
check "--tally --merged: same ROWSTALLY line" "$(grep '^ROWSTALLY ' $T/t1.g6)" "$(grep '^ROWSTALLY ' $T/t2.g6)"
NAUTY_COMPLG=/nonexistent/complg $T/bin/window_rows_step.sh 6 $T/eqa.g6 $T/t3 $WE --merged --complement --require-sorted --tally 2> /dev/null
$T/bin/window_rows_step.sh 6 $T/eqa.g6 $T/t4 $WE --merged --require-sorted --tally 2> /dev/null
t3=$(grep '^ROWSTALLY ' $T/t3.g6); t4=$(grep '^ROWSTALLY ' $T/t4.g6)
check "--tally on the eq A (--complement): output = m2 plus the line; kept field = kept lines" "same yes" \
  "$(cmp -s $T/m2.g6 <(grep -v '^ROWSTALLY ' $T/t3.g6) && echo same) $([ "$(echo $t3 | cut -d' ' -f5)" = "$(grep -vc '^DONE\|^ROWSTALLY' $T/t3.g6)" ] && echo yes)"
check "mutant (no --complement, the wrong frame): the tally differs ($t3 vs $t4)" "yes" "$([ -n "$t3" ] && [ "$t3" != "$t4" ] && echo yes)"
echo "window_rows_step: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
