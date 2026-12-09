#!/bin/bash
# window_core.h triple memo (2026-10-22): a full probe window evicts a slot instead of skipping the triple check, so the
# window test's verdict does not depend on the memo size or the vertex labelling. Fixtures: three relabellings of the
# order-10 graph I@O|n^^~w (the T <= 33 table sample's case-17 line logged P, pool_filter PRUNE; 621 rows) and the six
# table-sample graphs of 2026-10-19, window 17:8:19 (case 17 at order 10), --mu-window --demand-bounds --triple-prop.
# (1) default memo: all three relabellings PRUNE (the old skip-on-full code PASSes the first two);
# (2) a tiny memo (TRI_HB 12, heavy eviction) and a large one (TRI_HB 23, no overflow) give identical verdicts on all nine,
#     and no PASS (each of the nine PRUNEs under some labelling with a large memo).
# (3) the grouped layout (-DTRI_GROUP) gives the same output lines as the flat one.
# WC=<other window_core.h> tests another copy (e.g. the old one: `git show <rev>:src/window_core.h`). About 3 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/wc_memo_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/kappa_core.h ../src/pool_filter.c ../src/rows_core.h $T/; cp "${WC:-../src/window_core.h}" $T/window_core.h
gcc -O3 -march=x86-64-v2 -I$T -o $T/pf $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -I$T -DTRI_HB=12 -o $T/pf12 $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -I$T -DTRI_HB=23 -o $T/pf23 $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
printf '%s\n' 'I{|n|EQnw' 'I~|~V`kmO' 'I_l~][\~w' > $T/relab.g6
printf '%s\n' 'I@O|n^^~w' 'IPTXbCNRw' 'I_Gg{xrvg' 'IBEKRLf~g' 'I@JA[|~~w' 'I?GUX~~~o' > $T/six.g6
cat $T/relab.g6 $T/six.g6 > $T/all.g6
$T/gm --omega 6 --alpha 6 --list-rows $T/all.g6 > $T/rows 2>/dev/null
check "rows for all nine graphs" "9" "$(wc -l < $T/rows)"
W="--windows 17:8:19 --omega 6 --alpha 6 --node-limit 1000000 --mu-window --demand-bounds --triple-prop"
verd() { grep -oE 'w[0-9:]+=[A-Z]+' | sed 's/.*=//' | tr '\n' ' ' | sed 's/ $//'; }
ulimit -v 4000000
r=$(head -3 $T/rows | $T/pf $W 2>/dev/null | verd)
check "(1) default memo: the three relabellings all PRUNE" "PRUNE PRUNE PRUNE" "$r"
r12=$($T/pf12 $W < $T/rows 2>/dev/null | verd); r23=$($T/pf23 $W < $T/rows 2>/dev/null | verd)
check "(2) tiny memo (TRI_HB 12) = large memo (TRI_HB 23) on all nine" "$r23" "$r12"
check "(2) no PASS on the nine (all are refutable; some stay UNKNOWN at 1e6 nodes)" "0" "$(tr ' ' '\n' <<< "$r23" | grep -c PASS || true)"
# (3) (2026-11-20) the grouped layout (-DTRI_GROUP, rangekid10) at TRI_HB 12 (heavy eviction, 512 slots per lane): the
#     same output lines (verdicts and node counts, times dropped) as the flat layout at TRI_HB 12 and 23
gcc -O3 -march=x86-64-v2 -I$T -DTRI_HB=12 -DTRI_GROUP -o $T/pf12g $T/pool_filter.c
full() { $1 $W < $T/rows 2>/dev/null | sed 's/ t=[^ ]*//g'; }
f12=$(full $T/pf12); f23=$(full $T/pf23); f12g=$(full $T/pf12g)
check "(3) grouped memo, TRI_HB 12 = flat 12 = flat 23 (full lines, $(wc -l <<< "$f12g") graphs)" "same same" \
  "$([ "$f12g" = "$f12" ] && echo same || echo differ) $([ "$f12g" = "$f23" ] && echo same || echo differ)"
echo "window core memo: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
