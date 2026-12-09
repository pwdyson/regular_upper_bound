#!/bin/bash
# Regression tests for gluing/scripts/deletion_screen.py and src/deletion_screen.c (screen an order-n pool by its
# one-vertex deletions) and scripts/deletion_screen_parallel.sh.
# Independent reference: nauty's delptg -l (canonical one-vertex deletions). Needs NAUTY_DIR (default ~/nauty2_9_3).
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
NAUTY=${NAUTY_DIR:-$HOME/nauty2_9_3}
DS="python3 ${SRC:-../scripts/deletion_screen.py} --labelg $NAUTY/labelg"
T=$(mktemp -d "${TMPDIR:-/tmp}/deletion_screen_test_XXXXXX"); trap 'rm -rf $T' EXIT
TO="timeout ${TEST_TIMEOUT:-300}"
P7=../data/ge6_5_5/ge6_5_5_n7.g6; P6=../data/ge6_5_5/ge6_5_5_n6.g6

# 1. heredity: every deletion of a ge6_5_5 graph is ge6_5_5, so the full order-6 set keeps all 858 order-7 graphs
check "full pass set keeps the whole pool (858 order-7 ge6_5_5)" 858 "$($TO $DS $P7 $P6 2>/dev/null | wc -l)"

# 2. remove one graph X from the pass set: kept = pool graphs with no deletion isomorphic to X (reference: delptg -l)
$NAUTY/labelg -q < $P6 > $T/p6.can 2>/dev/null; X=$(sed -n 5p $T/p6.can); grep -vxF "$X" $T/p6.can > $T/p6x.can
$NAUTY/delptg -lq $P7 $T/d7.can 2>/dev/null
check "delptg gives 7 deletions per order-7 graph" 6006 "$(wc -l < $T/d7.can)"
awk -v X="$X" '{g=int((NR-1)/7); if ($1==X) bad[g]=1} END{for (g=0; g<858; g++) if (!bad[g]) print g}' $T/d7.can > $T/expect.idx
$TO $DS --pass-canonical $P7 $T/p6x.can 2>/dev/null > $T/got.g6
awk 'NR==FNR{l[FNR-1]=$1; next} {print l[$1]}' $P7 $T/expect.idx > $T/expect.g6
check "one pass graph removed: kept set equals the delptg reference ($(wc -l < $T/expect.g6) graphs)" same "$(cmp -s $T/expect.g6 $T/got.g6 && echo same)"
check "the reference removes something" yes "$([ $(wc -l < $T/expect.g6) -lt 858 ] && echo yes)"

# 2b. remove every third pass graph (many pool graphs affected): kept set equals the delptg reference again
awk 'NR % 3 != 0' $T/p6.can > $T/p6t.can
awk 'NR==FNR{ok[$1]=1; next} {g=int((FNR-1)/7); if (!($1 in ok)) bad[g]=1} END{for (g=0; g<858; g++) if (!bad[g]) print g}' $T/p6t.can $T/d7.can > $T/expect3.idx
awk 'NR==FNR{l[FNR-1]=$1; next} {print l[$1]}' $P7 $T/expect3.idx > $T/expect3.g6
$TO $DS --pass-canonical $P7 $T/p6t.can 2>/dev/null > $T/got3.g6
check "a third of the pass set removed: kept set equals the delptg reference ($(wc -l < $T/expect3.g6) graphs)" same "$(cmp -s $T/expect3.g6 $T/got3.g6 && echo same)"

# 3. chunk size does not matter; pool_filter .win input (PRUNE lines skipped) works like a plain pass list
$TO $DS --pass-canonical --chunk 5 $P7 $T/p6x.can 2>/dev/null > $T/got5.g6
check "chunk size 5 gives the same output" same "$(cmp -s $T/got.g6 $T/got5.g6 && echo same)"
awk -v X="$X" '{print $1, ($1==X ? "masks=1 result=PRUNE" : "masks=1 result=PASS")}' $T/p6.can > $T/p6.win
$TO $DS $P7 $T/p6.win 2>/dev/null > $T/gotw.g6
check "a pool_filter .win file as the pass set (PRUNE lines skipped)" same "$(cmp -s $T/got.g6 $T/gotw.g6 && echo same)"

# 4. trailing fields are kept; mixed orders are refused
sed 's/$/ kappa=9/' $P7 > $T/p7k.g6
check "trailing fields kept" 858 "$($TO $DS $T/p7k.g6 $P6 2>/dev/null | grep -c ' kappa=9$')"
cat $P7 $P6 > $T/mixed.g6
check "mixed orders refused" 1 "$($TO $DS $T/mixed.g6 $P6 > /dev/null 2>&1; echo $?)"

# 5. --hashed (64-bit hashes of the canonical strings): same output as the exact set on both reference cases
$TO $DS --hashed --pass-canonical $P7 $T/p6x.can 2>/dev/null > $T/goth1.g6
$TO $DS --hashed --pass-canonical $P7 $T/p6t.can 2>/dev/null > $T/goth3.g6
check "--hashed equals the delptg reference (one pass graph removed; a third removed)" "same same" "$(cmp -s $T/expect.g6 $T/goth1.g6 && echo same) $(cmp -s $T/expect3.g6 $T/goth3.g6 && echo same)"
# 7. the C tool (src/deletion_screen.c, 2026-10-11; built here from the source): the same references
CSRC=${CSRC:-../src/deletion_screen.c}   # CSRC=<other copy> points these checks at a modified source
NA=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/avx2}
gcc -O3 -mpopcnt -Wall -I$NA -o $T/dsc "$CSRC" $NA/nauty.a -lm
check "C: full pass set keeps the whole pool" 858 "$($TO $T/dsc --pass $P6 $P7 2>/dev/null | wc -l)"
check "C: one pass graph removed = the delptg reference" same "$($TO $T/dsc --pass $T/p6x.can $P7 2>/dev/null | cmp -s $T/expect.g6 - && echo same)"
check "C: a third removed = the delptg reference" same "$($TO $T/dsc --pass $T/p6t.can $P7 2>/dev/null | cmp -s $T/expect3.g6 - && echo same)"
python3 -c "
import random, sys
sys.path.insert(0, '../scripts')
from deletion_screen import g6_decode, g6_encode
random.seed(7)
for l in open(sys.argv[1]):
    n, a = g6_decode(l.split()[0]); p = list(range(n)); random.shuffle(p)
    print(g6_encode(n, [[a[p[x]][p[y]] for y in range(n)] for x in range(n)]))" $T/p6t.can > $T/p6t_relab.g6
check "C: pass set randomly relabelled = the reference ($(cmp -s $T/p6t.can $T/p6t_relab.g6 || echo relabelled))" same \
    "$($TO $T/dsc --pass $T/p6t_relab.g6 $P7 2>/dev/null | cmp -s $T/expect3.g6 - && echo same)"
check "C: a .win pass file (PRUNE lines skipped)" same "$($TO $T/dsc --pass $T/p6.win $P7 2>/dev/null | cmp -s $T/got.g6 - && echo same)"
check "C: trailing fields kept" 858 "$($TO $T/dsc --pass $P6 $T/p7k.g6 2>/dev/null | grep -c ' kappa=9$')"
check "C: mixed orders refused (pool; pass set)" "2 2" "$($TO $T/dsc --pass $P6 $T/mixed.g6 > /dev/null 2>&1; echo -n "$? "; $TO $T/dsc --pass $T/mixed.g6 $P7 > /dev/null 2>&1; echo $?)"
check "C: empty pass set keeps nothing, says pool 858" "0 yes" "$(: > $T/empty; $TO $T/dsc --pass $T/empty $P7 2> $T/e.err | wc -l) $(grep -q 'pool 858 ' $T/e.err && echo yes)"
check "C: summary line as deletion_screen.py's" "deletion_screen: pass set $(sort -u $T/p6t.can | wc -l), pool 858 (order 7), kept $(wc -l < $T/expect3.g6)" \
    "$($TO $T/dsc --pass $T/p6t.can $P7 2>&1 > /dev/null)"
$TO $T/dsc --build $T/p6t.can $T/p6t.tbl 2>/dev/null
check "C: --build table file + screen = --pass" same "$($TO $T/dsc $P7 $T/p6t.tbl 2>/dev/null | cmp -s $T/expect3.g6 - && echo same)"
check "C: a truncated table file is refused" 2 "$(head -c 100 $T/p6t.tbl > $T/bad.tbl; $TO $T/dsc $P7 $T/bad.tbl > /dev/null 2>&1; echo $?)"
r=""
for P in 1 2 7 50 1000; do
    for k in $(seq 0 $((P - 1))); do $T/dsc --range $k/$P $P7 $T/p6t.tbl 2>/dev/null; done > $T/rng.g6
    r="$r $(cmp -s $T/expect3.g6 $T/rng.g6 && echo same || echo DIFFERENT)"
done
check "C: --range K/P parts concatenated = the reference (P = 1, 2, 7, 50, 1000)" " same same same same same" "$r"
$TO $T/dsc --build $P6 $T/p6.tbl 2>/dev/null; r=""
for P in 2 3 6 13 143 858 2000; do   # full pass set: every line is kept, so a line lost or doubled at a boundary shows
    for k in $(seq 0 $((P - 1))); do $T/dsc --range $k/$P $P7 $T/p6.tbl 2>/dev/null; done > $T/rng.g6
    r="$r $(cmp -s $P7 $T/rng.g6 && echo same || echo DIFFERENT)"
done
check "C: --range with every line kept: parts concatenated = the pool (P = 2 .. 2000)" " same same same same same same same" "$r"
check "C: stdin pool" same "$($TO $T/dsc --pass $T/p6t.can - < $P7 2>/dev/null | cmp -s $T/expect3.g6 - && echo same)"
# order 12 against the Python script (12 deletions per graph): 2,000 order-12 graphs of the N = 19 fleet run (with their
# kappa fields) against 6/7 of the first 3M ge6_5_5_n11 lines, if present
S12=../runs/b55_n19_fleet_20261006_093525/size_12.g6
if [ -s $S12 ] && [ -s ../data/ge6_5_5/ge6_5_5_n11.g6 ]; then
    head -n 200000 $S12 | awk 'NR % 100 == 1' > $T/p12.g6
    awk 'NR % 7 != 0' ../data/ge6_5_5/ge6_5_5_n11.g6 | head -n 3000000 > $T/p11.g6
    $TO $DS --hashed $T/p12.g6 $T/p11.g6 > $T/py12.g6 2>/dev/null
    check "C = deletion_screen.py on 2,000 order-12 graphs vs 2.6M order-11 ($(wc -l < $T/py12.g6) kept)" same \
        "$($TO $T/dsc --pass $T/p11.g6 $T/p12.g6 2>/dev/null | cmp -s $T/py12.g6 - && echo same)"
fi

# 6. deletion_screen_parallel.sh (C tool): 4 processes = the reference, in order; a missing binary fails cleanly
$TO env DELETION_SCREEN=$T/dsc bash ../scripts/deletion_screen_parallel.sh 4 $P7 $T/p6t.can $T/par.g6 2>/dev/null
check "deletion_screen_parallel.sh (4 processes) equals the reference, in order" same "$(cmp -s $T/expect3.g6 $T/par.g6 && echo same)"
check "deletion_screen_parallel.sh: missing binary -> exit 1, no output file" "1 no" \
    "$(env DELETION_SCREEN=$T/nonexistent bash ../scripts/deletion_screen_parallel.sh 2 $P7 $T/p6t.can $T/par2.g6 2>/dev/null; echo -n "$? "; [ -e $T/par2.g6 ] && echo yes || echo no)"

echo "deletion_screen: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
