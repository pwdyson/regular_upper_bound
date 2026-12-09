#!/bin/bash
# Test for g6_check (src/kappa_core.h) and its use in pool_filter / glue_mac (2026-10-29). On 2026-10-28 xargs stripped a '\' from
# g6 strings, and glue_mac / pool_filter tested the 10-character "order-11" strings as other graphs. Checks:
#  1. g6_check on nauty's own g6 (genrang) of every order 1-40: accepted with the right order; the same strings with the
#     last character removed, with a character outside 63-126, or with a padding bit set: rejected.
#  2. glue_mac --list-rows: the 4 real backslash graphs of the degree-11 run are accepted and echoed unchanged; their
#     stripped forms are rejected with the file and line number (old code: accepted, rc 0).
#  3. glue_mac rejects a bad line in the A pool; pool_filter rejects a bad g6 in a rows file, and an order above its limit.
#  4. glue_mac rejects a B above KC_MAXN (24); triple_kappa rejects a damaged g6 and an order above 24.
# Builds its own copies from src/ (bin/ may be in use). Usage: bash tests/test_g6_check.sh   (from gluing/ or tests/)
set -u
cd "$(dirname "$0")"
N=${NAUTY_DIR:-$HOME/nauty2_9_3}
T=$(mktemp -d "${TMPDIR:-/tmp}/g6_check_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
[ -x $N/genrang ] || { echo "FAIL: no $N/genrang"; exit 1; }
gcc -O3 -march=x86-64-v2 -Wall -I../src -o $T/gm ../src/glue_mac.c || { echo "FAIL: glue_mac build"; exit 1; }
gcc -O3 -march=x86-64-v2 -Wall -I../src -o $T/pf ../src/pool_filter.c || { echo "FAIL: pool_filter build"; exit 1; }
cat > $T/u.c <<'EOF'
#include <stdio.h>
#include "kappa_core.h"
int main(void) {   /* stdin: "<expected order or -1> <g6>" per line; prints the lines where g6_check disagrees */
    char s[512]; int e, bad = 0;
    while (scanf("%d %511s", &e, s) == 2) { const char *why = ""; int r = g6_check(s, 62, &why);
        if ((e < 0) != (r < 0) || (e >= 0 && r != e)) { printf("%d %s -> %d (%s)\n", e, s, r, why); bad++; } }
    printf("disagreements %d\n", bad); return 0; }
EOF
gcc -O2 -Wall -I../src -o $T/u $T/u.c || { echo "FAIL: unit build"; exit 1; }

# 1. every order 1-40, valid and damaged
for n in $(seq 1 40); do for s in 1 2 3; do
    g=$($N/genrang -q -g -S$s $n 1); echo "$n $g"
    [ ${#g} -gt 1 ] && echo "-1 ${g%?}"                                     # last character removed
    [ ${#g} -gt 2 ] && echo "-1 ${g:0:1}!${g:2}"                            # data character 33
    bits=$(( n * (n - 1) / 2 ))
    if [ $((bits % 6)) -ne 0 ]; then                                        # set the lowest padding bit of the last char
        last=$(printf '%d' "'${g: -1}"); p=$(( (last - 63) | 1 )); echo "-1 ${g%?}$(printf "\\$(printf '%03o' $((p + 63)))")"
    fi
done; done > $T/cases.txt
echo "-1 ~~" >> $T/cases.txt                                               # order >= 63 form
check "g6_check: nauty g6 of orders 1-40 accepted, damaged forms rejected" "disagreements 0" "$($T/u < $T/cases.txt | tail -1)"
check "g6_check: cases generated" "1" "$([ $(grep -c '^-1' $T/cases.txt) -gt 200 ] && [ $(grep -vc '^-1' $T/cases.txt) -eq 120 ] && echo 1)"

# 2. the degree-11 backslash graphs through glue_mac --list-rows
printf '%s\n' 'J~vd}\{???_' 'J~zb\JHC?__' 'J~\{CA@_kE?' 'J~\{CE@__@_' > $T/real.g6
$T/gm --omega 6 --alpha 5 --maxreg 6 --list-rows $T/real.g6 > $T/real.rows 2> $T/real.err; rc=$?
check "glue_mac: real backslash graphs accepted" "0" "$rc"
check "glue_mac: g6 echoed unchanged" "$(cat $T/real.g6)" "$(cut -d' ' -f1 $T/real.rows)"
sed 's/\\//' $T/real.g6 > $T/stripped.g6; { head -1 $T/real.g6; sed -n 2p $T/stripped.g6; } > $T/mixed.g6
$T/gm --omega 6 --alpha 5 --maxreg 6 --list-rows $T/mixed.g6 > /dev/null 2> $T/mixed.err; rc=$?
check "glue_mac: stripped g6 rejected (rc 1)" "1" "$rc"
check "glue_mac: message names the file and line 2" "1" "$(grep -c "mixed.g6 line 2: bad g6 'J~zbJHC?__': length does not match the order" $T/mixed.err)"

# 3. A pool and pool_filter
printf '%s\n' '@' > $T/b0.g6; printf '%s\n' 'A_' 'A' > $T/apool.g6
$T/gm --omega 6 --alpha 6 $T/apool.g6 $T/b0.g6 > /dev/null 2> $T/a.err; rc=$?
check "glue_mac: bad A pool line rejected" "1 1" "$rc $(grep -c 'apool.g6 line 2: bad g6' $T/a.err)"
head -1 $T/real.rows > $T/r1.rows; sed 's/\\//' $T/r1.rows > $T/r1bad.rows
$T/pf --windows 14:9:15 --omega 6 --alpha 5 --maxreg 6 --node-limit 1000 < $T/r1.rows > /dev/null 2>&1; rc=$?
check "pool_filter: valid rows line accepted" "0" "$rc"
$T/pf --windows 14:9:15 --omega 6 --alpha 5 --maxreg 6 --node-limit 1000 < $T/r1bad.rows > /dev/null 2> $T/p.err; rc=$?
check "pool_filter: stripped g6 rejected with line 1" "1 1" "$rc $(grep -c 'input line 1: bad g6' $T/p.err)"
echo "$($N/genrang -q -g 25 1) 1 2" > $T/big.rows
$T/pf --windows 3:0:3 --omega 6 --alpha 6 --node-limit 1000 < $T/big.rows > /dev/null 2> $T/b.err; rc=$?
check "pool_filter: order 25 (above its 24 limit) rejected" "1 1" "$rc $(grep -c "order above this program's limit" $T/b.err)"
# 4. B above KC_MAXN (24): glue_mac (B goes into Bg[KC_MAXN]) and triple_kappa reject it; triple_kappa also checks g6
gcc -O3 -march=x86-64-v2 -Wall -I../src -o $T/tk ../src/triple_kappa.c 2> /dev/null || { echo "FAIL: triple_kappa build"; exit 1; }
$N/genrang -q -g -S5 25 1 > $T/b25.g6
$T/gm --omega 6 --alpha 6 --list-rows $T/b25.g6 > /dev/null 2> $T/g25.err; rc=$?
check "glue_mac: order-25 B rejected" "1 1" "$rc $(grep -c 'b25.g6 line 1: bad g6 .*B order limit 24' $T/g25.err)"
$T/tk --omega 6 --alpha 5 --maxreg 6 < $T/r1.rows > /dev/null 2>&1; rc=$?
check "triple_kappa: valid rows line accepted" "0" "$rc"
$T/tk --omega 6 --alpha 5 --maxreg 6 < $T/r1bad.rows > /dev/null 2> $T/t.err; rc=$?
check "triple_kappa: stripped g6 rejected with line 1" "1 1" "$rc $(grep -c 'input line 1: bad g6' $T/t.err)"
$T/tk --omega 6 --alpha 6 < $T/big.rows > /dev/null 2> $T/t25.err; rc=$?
check "triple_kappa: order 25 rejected" "1 1" "$rc $(grep -c "order above this program's limit" $T/t25.err)"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
