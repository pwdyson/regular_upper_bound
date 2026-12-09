#!/bin/bash
# test_pool_filter_relabel_dge.sh (2026-11-19) -- pool_filter --relabel-asc (Fable prune review B2) and --a-degrees-future
# (Gemini improvements1 #2) on the 4 order-12 graphs of tests/data/t29_ladder/open.txt (q01 open case-16 end checks, rows by
# glue_mac --omega 6 --alpha 6), window 16:11:17 at 1e7 with the T29 ladder options:
#  (1) --relabel-asc: the same verdict per graph and the same printed keys (the input g6) as without it;
#  (2) --relabel-asc with a column-set window (@c=) refused;
#  (3) --a-degrees-future: the same verdict per graph as --a-degrees (step b of the ladder: K?E@I`GEXNtv PRUNE, KR?G?KIAwN`| PASS,
#      the two step-a PRUNEs PRUNE), and its stderr counter line;
#  (4) --a-degrees-future without the triple tables (no --triple-prop) runs (the refinement is skipped) with the same verdicts.
# The old build has neither option (rc 1). About 2 CPU min.
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d "${TMPDIR:-/tmp}/pf_relabel_XXXXXX"); trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
gcc -O3 -march=x86-64-v2 -Isrc -o $T/pf src/pool_filter.c 2> $T/b.err && gcc -O3 -march=x86-64-v2 -o $T/gm src/glue_mac.c 2>> $T/b.err \
    || { echo "FAIL: build"; cat $T/b.err; exit 1; }
ulimit -v 4000000
awk '{print $1}' tests/data/t29_ladder/open.txt > $T/in.g6
$T/gm --omega 6 --alpha 6 --list-rows $T/in.g6 > $T/in.rows 2> /dev/null
B="--windows 16:11:17 --omega 6 --alpha 6 --mu-window --demand-bounds --triple-prop --struct-root-fast --node-limit 10000000"
v() { awk '{print $1, $3}' "$1" | sort | paste -sd' '; }
$T/pf $B < $T/in.rows > $T/p.out 2> /dev/null
$T/pf $B --relabel-asc < $T/in.rows > $T/r.out 2> /dev/null; rc=$?
check "(1) --relabel-asc: rc 0, same verdicts and keys" "0 $(v $T/p.out)" "$rc $(v $T/r.out)"
check "(1) the plain run's verdicts (as the live ladder's step a)" "K?CXI_bO{Rpv w16:11:17=PRUNE K?E@I\`GEXNtv w16:11:17=PASS K?PcXUAKGjiN w16:11:17=PRUNE KR?G?KIAwN\`| w16:11:17=PASS" "$(v $T/p.out)"
$T/pf --windows '16:11/17@0=15/16' --omega 6 --alpha 6 --relabel-asc --node-limit 1000 < $T/in.rows > /dev/null 2> $T/c.err
check "(2) --relabel-asc with a column-set window refused" "1 1" "$? $(grep -c 'not for column-set windows' $T/c.err)"
$T/pf $B --a-degrees < $T/in.rows > $T/d0.out 2> /dev/null
$T/pf $B --a-degrees-future < $T/in.rows > $T/d1.out 2> $T/d1.err; rc=$?
check "(3) --a-degrees-future: rc 0, same verdicts as --a-degrees, counter line" "0 $(v $T/d0.out) 1" "$rc $(v $T/d1.out) $(grep -c 'a-degrees-future rejected [0-9]* picks' $T/d1.err)"
check "(3) --a-degrees verdicts (the ladder's step b)" "K?CXI_bO{Rpv w16:11:17=PRUNE K?E@I\`GEXNtv w16:11:17=PRUNE K?PcXUAKGjiN w16:11:17=PRUNE KR?G?KIAwN\`| w16:11:17=PASS" "$(v $T/d0.out)"
NB="--windows 16:11:17 --omega 6 --alpha 6 --mu-window --demand-bounds --node-limit 10000000"
$T/pf $NB --a-degrees < $T/in.rows > $T/n0.out 2> /dev/null; $T/pf $NB --a-degrees-future < $T/in.rows > $T/n1.out 2> /dev/null; rc=$?
check "(4) without the triple tables: rc 0, same verdicts" "0 $(v $T/n0.out)" "$rc $(v $T/n1.out)"
echo "pool_filter_relabel_dge: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
