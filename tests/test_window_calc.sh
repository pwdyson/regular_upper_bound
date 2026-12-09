#!/bin/bash
# Test for scripts/window_calc.py (2026-10-29): it must reproduce the windows of past runs, direct and mirrored, and
# refuse impossible splits. Each case: the run it comes from, the calculator's arguments, the expected PF_ARGS.
set -u
cd "$(dirname "$0")"
W="python3 -I ../scripts/window_calc.py"
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
pf() { $W "$@" 2>&1 | sed -n 's/^PF_ARGS: //p'; }
EQ="--omega 5 --alpha 6 --maxreg 6"
# eq N = 26 order-26 screens (runs/eq_n26_*): A side complemented eq6_4_6, B side eq6_5_5
check "eq26 degree 9, [9,15] (eq_n26_d9_s1)"          "--omega 6 --alpha 5 --maxreg 6 --windows 16:10:16" "$(pf $EQ --N 26 --degree 9 --lo 9 --hi 15 --side A)"
check "eq26 degree 15, [12,15] (eq_n26_d15)"          "--omega 5 --alpha 6 --maxreg 6 --windows 15:12:15" "$(pf $EQ --N 26 --degree 15 --lo 12 --hi 15 --side B)"
check "eq26 degree 11, [10,16] (d11 step 3)"          "--omega 6 --alpha 5 --maxreg 6 --windows 14:9:15"  "$(pf $EQ --N 26 --degree 11 --lo 10 --hi 16 --side A)"
check "eq26 degree 11, case order [11,15]"             "--omega 6 --alpha 5 --maxreg 6 --windows 14:10:14" "$(pf $EQ --N 26 --degree 11 --lo 11 --hi 15 --side A)"
check "eq26 degree 10, [10,16] (d10 step 3)"          "--omega 6 --alpha 5 --maxreg 6 --windows 15:9:15"  "$(pf $EQ --N 26 --degree 10 --lo 10 --hi 16 --side A)"
check "eq26 degree 10, case order [10,15]"             "--omega 6 --alpha 5 --maxreg 6 --windows 15:10:15" "$(pf $EQ --N 26 --degree 10 --lo 10 --hi 15 --side A)"
check "eq26 degree 16, [9,16] (smallfleet d16)"        "--omega 6 --alpha 5 --maxreg 6 --windows 9:9:16"   "$(pf $EQ --N 26 --degree 16 --lo 9 --hi 16 --side A)"
check "eq27 degree 16, [8,17] (smallfleet d16)"        "--omega 6 --alpha 5 --maxreg 6 --windows 10:9:18"  "$(pf $EQ --N 27 --degree 16 --lo 8 --hi 17 --side A)"
check "eq26 witness 1 degree 12, [0,12] (fixture)"     "--omega 5 --alpha 6 --maxreg 6 --windows 12:0:12"  "$(pf $EQ --N 26 --degree 12 --lo 0 --hi 12 --side B)"
check "eq26 witness 2 degree 12, [2,13] (fixture)"     "--omega 5 --alpha 6 --maxreg 6 --windows 12:2:13"  "$(pf $EQ --N 26 --degree 12 --lo 2 --hi 13 --side B)"
# ge (6,6) N = 20 plan B: B side, maximum degree 8
check "ge66 N20 degree 8, [0,8] (plan B)"              "--omega 6 --alpha 6 --windows 8:0:8"               "$(pf --omega 6 --alpha 6 --N 20 --degree 8 --lo 0 --hi 8 --side B)"
# ge (5,6) N = 18 plan D cases (n18_resample cases.txt)
GE="--omega 5 --alpha 6 --N 18"
check "ge56 N18 p5: delta 5, [5,12]"                  "--omega 5 --alpha 6 --windows 5:5:12"              "$(pf $GE --degree 5 --lo 5 --hi 12 --side B)"
check "ge56 N18 d7: delta 7, [7,10]"                  "--omega 5 --alpha 6 --windows 7:7:10"              "$(pf $GE --degree 7 --lo 7 --hi 10 --side B)"
check "ge56 N18 D12: Delta 12, delta >= 6 (mirrored)" "--omega 6 --alpha 5 --windows 5:5:11"              "$(pf $GE --degree 12 --lo 6 --hi 12 --side A)"
check "ge56 N18 D11: Delta 11, delta >= 7 (mirrored)" "--omega 6 --alpha 5 --windows 6:6:10"              "$(pf $GE --degree 11 --lo 7 --hi 11 --side A)"
check "ge56 N18 X10: Delta 10, delta >= 6 (mirrored)" "--omega 6 --alpha 5 --windows 7:7:11"              "$(pf $GE --degree 10 --lo 6 --hi 10 --side A)"
# refusals
$W $EQ --N 26 --degree 9 --lo 10 --hi 15 --side A > /dev/null 2> /tmp/wc_err_$$; rc=$?
check "degree outside the range refused" "1 1" "$rc $(grep -c 'not in the range' /tmp/wc_err_$$)"
$W $EQ --N 26 --degree 9 --lo 9 --hi 26 --side A > /dev/null 2> /tmp/wc_err_$$; rc=$?
check "range beyond N - 1 refused" "1 1" "$rc $(grep -c 'not inside' /tmp/wc_err_$$)"
rm -f /tmp/wc_err_$$
check "INPUT line names the complemented A side" "1" "$($W $EQ --N 26 --degree 9 --lo 9 --hi 15 --side A | grep -c '^INPUT: complements of the order-9 A graphs')"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
