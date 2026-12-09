#!/bin/bash
# scripts/retest_open.sh (2026-11-08) on 3 of degree 12's 15 open A (tests/data/retest_open/d12_open3.txt, eq N = 27 / 28
# windows 14:11:16, 15:11:16), small limits (50,000 then 200,000) so it runs in seconds: stage 1's verdicts equal a
# direct glue_mac | pool_filter run with the same options; stage 2 gets exactly the graphs some window left open; the
# final open list per window = graphs never PRUNEd for that window at any stage they were tested (computed here
# independently); the same with --jobs 2; bad arguments refused; cert / summary / command logs timestamped.
set -u
cd "$(dirname "$0")"; S=$(cd ../scripts && pwd)/retest_open.sh; B=$(cd ../bin && pwd); F=$PWD/data/retest_open/d12_open3.txt
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS + 1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL + 1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/retest_open_XXXXXX"); trap 'rm -rf "$T"' EXIT; export LC_ALL=C
BASE="--omega 6 --alpha 5 --maxreg 6 --mu-window --demand-bounds --triple-prop"; W=14:11:16,15:11:16
EXTRA="--quad-window --a-degrees --struct-root --struct-test"
bash $S --open $F --out $T/o1 --windows $W --base "$BASE" --limits 50000,200000 > $T/o1.out 2>&1
check "run: exit 0" 0 $?
check "input: 3 distinct graphs" 3 "$(awk 'END { print NR }' $T/o1/in.g6)"
# stage 1 = a direct run
"$B/glue_mac" --omega 6 --alpha 5 --maxreg 6 --list-rows $T/o1/in.g6 2> /dev/null | "$B/pool_filter" $BASE $EXTRA --windows $W --node-limit 50000 --show-nodes 2> /dev/null > $T/direct.win
strip() { sed -E 's/ t=[0-9.]+//' "$1" | sort; }   # times differ between runs
check "stage 1 verdicts = a direct glue_mac | pool_filter run (times stripped)" "" "$(diff <(strip $T/direct.win) <(strip $T/o1/stage_50000.win))"
# stage 2's input = graphs some window left open at stage 1
awk '{ o = 0; for (i = 2; i <= NF; i++) if ($i ~ /^w[0-9:]+=/ && $i !~ /=PRUNE$/) o = 1; if (o) print $1 }' $T/o1/stage_50000.win | sort -u > $T/exp_open1.g6
check "open after stage 1 = graphs with a non-PRUNE window verdict" "" "$(diff $T/exp_open1.g6 $T/o1/open_after_50000.g6)"
check "stage 2 ran on exactly those graphs" "$(awk 'END { print NR }' $T/exp_open1.g6)" "$(cat $T/o1/stage_200000/c_???  2> /dev/null | awk 'END { print NR }')"
# final per window: never PRUNEd for it at any stage
for w in 14:11:16 15:11:16; do
    cat $T/o1/stage_*.win | awk -v w="w$w" '{ for (i = 2; i <= NF; i++) if ($i == w "=PRUNE") p[$1] = 1; g[$1] = 1 } END { for (x in g) if (!(x in p)) print x }' | sort > $T/exp_$w.g6
    check "final open for $w = never PRUNEd for it" "" "$(diff $T/exp_$w.g6 <(sort $T/o1/open_$w.g6))"
done
check "summary, cert, command log: lines timestamped" "0 0 0" "$(for f in $T/o1/summary_*.log $T/o1/cert_*.txt $T/o1/command_*.log; do grep -vcE '^\[20[0-9-]+ [0-9:]+\] ' $f; done | tr '\n' ' ' | sed 's/ $//')"
check "cert records both binaries' md5 and each stage's command" "1 2" "$(grep -c 'binaries: glue_mac [0-9a-f]\{32\}, pool_filter [0-9a-f]\{32\}' $T/o1/cert_*.txt) $(grep -c 'cmd: bin/glue_mac' $T/o1/cert_*.txt)"
check "binaries copied into the out dir" "yes" "$(cmp -s $B/pool_filter $T/o1/bin/pool_filter && cmp -s $B/glue_mac $T/o1/bin/glue_mac && echo yes || echo no)"
# --jobs 2: same verdicts
bash $S --open $F --out $T/o2 --windows $W --base "$BASE" --limits 50000,200000 --jobs 2 > /dev/null 2>&1
check "--jobs 2: same final open lists" "" "$(for w in 14:11:16 15:11:16; do diff <(sort $T/o1/open_$w.g6) <(sort $T/o2/open_$w.g6); done)"
# refusals
check "existing out dir refused" 2 "$(bash $S --open $F --out $T/o1 --windows $W --base "$BASE" > /dev/null 2>&1; echo $?)"
check "--base with --node-limit refused" 2 "$(bash $S --open $F --out $T/o3 --windows $W --base "$BASE --node-limit 5" > /dev/null 2>&1; echo $?)"
check "missing --windows refused" 2 "$(bash $S --open $F --out $T/o4 --base "$BASE" > /dev/null 2>&1; echo $?)"
check "bad --jobs refused" 2 "$(bash $S --open $F --out $T/o5 --windows $W --base "$BASE" --jobs 0 > /dev/null 2>&1; echo $?)"
echo; echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
