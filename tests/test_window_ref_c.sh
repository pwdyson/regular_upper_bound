#!/bin/bash
# test_window_ref_c.sh (2026-11-30, T3-RF1) -- src/window_ref.c (the C window reference, no repo header) = tests/window_ref.py
# on the instances of test_window_ref.sh (every graph of orders 4-6 with B + u clean, its depth-0 rows from glue_mac
# --list-rows; targets (3,5), (4,5), (4,4)): windows 3:2:4 4:2:5 4:3:5 3:3:6 4:4:5 in five modes -- plain; --mu 4;
# --mu 4 --triple; --mu 4 --adeg; eq-style MINREG 5 --maxreg 5 --mu 4 --triple (regular sizes 5..5 only); degree sets 4:2/5 4:2/4/5 3:2/3/6 (plain, --mu 4 --triple, --mu 4 --adeg).
# Not vacuous: PASS and PRUNE both occur, and some plain PASS become PRUNE under --mu / --triple / --adeg / a set.
# Also: --node-limit 1 gives UNKNOWN on a PASS line; a bad option exits 2; > 1024 rows (known witness sides PASS), > 32768 exits 1.
# SRC=<other window_ref.c> tests another copy (mutants). About 5 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}
T=$(mktemp -d "${TMPDIR:-/tmp}/wrefc_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -march=x86-64-v2 -Wall -o $T/wr "${SRC:-../src/window_ref.c}"
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
TO="timeout ${TEST_TIMEOUT:-1200}"
inst() { local om=$1 al=$2 o1=$3 o2=$4
    for n in $(seq $o1 $o2); do $N/geng -q $n; done > $T/all.g6
    $T/gm --omega $om --alpha $al --list-rows $T/all.g6 2>/dev/null | awk 'NF > 1 && NF <= 33' > $T/ra.txt
    python3 -I window_triple_ref.py $om $al 6 3 --bu-clean < $T/ra.txt; }
ok=0; tot=0; np=0; nr=0; bite=0; lines=0
for spec in "3 5 4 6" "4 5 4 5" "4 4 4 5"; do set -- $spec; om=$1 al=$2
    inst $om $al $3 $4 > $T/r.txt; lines=$((lines + $(grep -c . $T/r.txt)))
    for win in 3:2:4 4:2:5 4:3:5 3:3:6 4:4:5 S4:2/5 S4:2/4/5 S3:2/3/6; do
        case $win in S*) w=${win#S}; t=${w%%:*}; ds=${w#*:}; lo=${ds%%/*}; hi=${ds##*/}; sa="--set $ds"; modes="plain tri adeg" ;;
                     *) IFS=: read t lo hi <<< "$win"; sa=""; modes="plain mu tri trih adeg eq" ;; esac
        for mode in $modes; do tot=$((tot+1)); mr=6
            case $mode in plain) ra="" ;; mu) ra="--mu 4" ;; tri) ra="--mu 4 --triple" ;; adeg) ra="--mu 4 --adeg" ;;
                          trih) ra="--mu 4 --triple" ;;   # the C side adds --hash-memo below (the hashed triple memo, used above 160 rows)
                          eq) mr=5; ra="--maxreg 5 --mu 4 --triple" ;; esac   # eq-style: regular sizes 5..5 only (differs from 5+ at (3,5))
            $TO python3 -I window_ref.py $om $al $mr $t $lo $hi $ra $sa < $T/r.txt > $T/ref.txt
            hm=; [ $mode = trih ] && hm=--hash-memo
            $T/wr $om $al $mr $t $lo $hi $ra $hm $sa < $T/r.txt | awk '{print $1, $2}' > $T/c.txt
            [ -s $T/ref.txt ] && cmp -s $T/ref.txt $T/c.txt && ok=$((ok+1))
            np=$((np + $(grep -c PASS $T/ref.txt || true))); nr=$((nr + $(grep -c PRUNE $T/ref.txt || true)))
            if [ $mode = plain ] && [ -z "$sa" ]; then cp $T/c.txt $T/plain_$t$lo$hi.txt; fi
            [ -f $T/plain_$t$lo$hi.txt ] && [ "$mode$sa" != plain ] && bite=$((bite + $(paste -d' ' $T/plain_$t$lo$hi.txt $T/c.txt | awk '$2 == "PASS" && $4 == "PRUNE"' | wc -l)))
        done; done; done
check "window_ref.c = window_ref.py ($tot target/window/mode cases, $lines instance lines)" "$tot/$tot" "$ok/$tot"
check "not vacuous: PASS and PRUNE occur; PASS -> PRUNE under --mu / --triple / --adeg / sets occurs" "yes yes yes" \
    "$([ $np -gt 50 ] && echo yes) $([ $nr -gt 50 ] && echo yes) $([ $bite -gt 0 ] && echo yes)"
l=$(grep -m1 ' PASS' $T/c.txt | awk '{print $1}')
u=$(awk -v g="$l" '$1 == g' $T/r.txt | head -1 | $T/wr 4 4 6 3 3 6 --node-limit 1 | awk '{print $2}')
check "--node-limit 1: UNKNOWN" "UNKNOWN" "$u"
set +e; $T/wr 4 4 6 3 3 6 --bogus < /dev/null 2> /dev/null; rc=$?; set -e
check "bad option: exit 2" "2" "$rc"
# (2026-12-04) more than 1024 rows: the old fixed arrays exited 1 at the first such line, silently dropping the rest of a
# T3-RF1 key. Known positives: the two order-26 eq6_5_6 witness sides (1,616 and 1,318 rows) must PASS; a small line
# after them is still read; a line over MAX_ROWS (32768) fails loudly with rc 1.
BR=data/window_bigrows
{ cat $BR/eq26_witness1_deg12.rows $BR/eq26_witness2_deg12.rows; head -1 $T/r.txt; } > $T/big.rows
set +e; $T/wr 5 6 6 12 0 25 --maxreg 6 --mu 14 --triple --node-limit 100000000 < $T/big.rows > $T/big.out 2> $T/big.err; rc=$?; set -e
check "> 1024 rows: rc 0, 3 verdict lines, witness sides PASS with rows=1616 / 1318" "0 3 PASS rows=1616 PASS rows=1318" \
    "$rc $(grep -c . $T/big.out) $(head -2 $T/big.out | awk '{printf "%s%s %s", (NR > 1 ? " " : ""), $2, $4}')"
awk 'BEGIN {printf "C~"; for (i = 0; i < 32769; i++) printf " 1"; print ""}' > $T/huge.rows
set +e; $T/wr 5 6 6 3 0 5 < $T/huge.rows > /dev/null 2> $T/huge.err; rc=$?; set -e
check "> 32768 rows: exit 1 with a message" "1 1" "$rc $(grep -c 'rows' $T/huge.err)"
echo "window_ref.c: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
