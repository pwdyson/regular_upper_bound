#!/bin/bash
# Test for pool_filter --kappa-min K (2026-10-30; N = 18 maximum degree 13: the kappa' >= 4 filter before the window
# test). Data: tests/data/kappa_min/rows13c.m, 50 complemented order-13 ge6_4_6 row lists (glue_mac --list-rows,
# --omega 6 --alpha 5) from runs/n18_dmax13_kappa_speed_20261030_220645: 30 with kappa' <= 3, 10 with kappa' >= 4 that
# the window 4:4:15 (V2) prunes, 10 it keeps. Checks: the same verdicts with and without --kappa-min 4 (single window,
# several windows, V2); the graphs it prunes are exactly the kappa' < 4 ones (by --kappa on the same file), decided at
# nodes=0; its stderr count; the refusals (K above a window's T, --mu-cap below K, with --kappa, K < 0; K = 0 is off).
set -u
cd "$(dirname "$0")"
T=$(mktemp -d "${TMPDIR:-/tmp}/kmin_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
D=data/kappa_min/rows13c.m
${CC:-cc} -O3 -mpopcnt -I../src -o $T/pf ../src/pool_filter.c -lm 2> $T/build.err || { echo "FAIL: build"; cat $T/build.err; exit 1; }
C="--omega 6 --alpha 5 --node-limit 1000000 --show-nodes"
V2="--mu-window --demand-bounds --struct-root"
check "input: 50 row lists" "50" "$(grep -c . $D)"
$T/pf --kappa --mu-cap 14 --omega 6 --alpha 5 --node-limit 50000000 < $D | awk '{k = $3; sub(/kappa=/, "", k); if (k + 0 < 4) print $1}' | sort > $T/lt4.txt
check "30 with kappa' < 4" "30" "$(grep -c . $T/lt4.txt)"
v() { awk '{print $1, $2, $3}' "$1"; }   # g6, masks=, verdict (no nodes / t)
$T/pf --windows 4:4:15 $C $V2 < $D > $T/a.out 2> $T/a.err
$T/pf --windows 4:4:15 $C $V2 --mu-cap 14 --kappa-min 4 < $D > $T/b.out 2> $T/b.err; rc=$?
check "V2, one window: rc 0, same verdicts with --kappa-min 4" "0 same" "$rc $(cmp -s <(v $T/a.out) <(v $T/b.out) && echo same)"
check "10 kept either way" "10 10" "$(grep -vc '=PRUNE' $T/a.out) $(grep -vc '=PRUNE' $T/b.out)"
pre=$(grep -o 'pre-filter decided [0-9]*' $T/b.err | awk '{print $3}'); pre=${pre:-0}
check "stderr: pruned + pre-filtered = the 30 kappa' < 4" "30" "$(( $(grep -o 'kappa-min 4 pruned [0-9]*' $T/b.err | awk '{print $4}') + pre ))"
check "every kappa' < 4 graph decided at nodes=0" "0" "$(awk '$4 == "nodes=0" {print $1}' $T/b.out | sort | comm -23 $T/lt4.txt - | grep -c .)"
check "no kappa' >= 4 graph pruned by it (its nodes=0 set minus the pre-filter's is within kappa' < 4)" "0" "$(awk '$4 == "nodes=0" {print $1}' $T/b.out | sort | comm -13 $T/lt4.txt - | while read -r g; do grep -F -- "$g " $T/a.out | awk '$4 != "nodes=0"'; done | grep -c .)"
# several windows (T 4 and 5), plain search
$T/pf --windows 4:4:15,5:3:15 $C < $D > $T/c.out 2>/dev/null
$T/pf --windows 4:4:15,5:3:15 $C --mu-cap 14 --kappa-min 4 < $D > $T/d.out 2> $T/d.err; rc=$?
check "two windows, plain: rc 0, same verdicts" "0 same" "$rc $(cmp -s <(awk '{print $1, $3, $4}' $T/c.out) <(awk '{print $1, $3, $4}' $T/d.out) && echo same)"
# refusals
for bad in "--windows 4:4:15 --mu-cap 14 --kappa-min 5|exceeds a window" "--windows 5:3:15,4:4:15 --mu-cap 14 --kappa-min 5|exceeds a window" \
           "--windows 4:4:15 --mu-cap 3 --kappa-min 4|needs --mu-cap" "--kappa --mu-cap 14 --kappa-min 4|window tests only" "--windows 4:4:15 --kappa-min -1|window tests only"; do
    a=${bad%|*} msg=${bad#*|}
    err=$($T/pf $a --omega 6 --alpha 5 < $D 2>&1 >/dev/null); rc=$?
    check "refused: $a" "1 1" "$rc $(echo "$err" | grep -c -- "$msg")"
done
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
