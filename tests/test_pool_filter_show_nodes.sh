#!/bin/bash
# Test for pool_filter --show-nodes (2026-10-30): with --windows, " nodes=n1,n2" (one count per window) before " t=";
# verdicts identical to a run without the flag; a window is UNKNOWN exactly when its count exceeds --node-limit; rerun
# with --node-limit = the largest count of a decided window, every decided window keeps its verdict; no nodes= without
# the flag. Sample: the 10 complemented order-12 A of tests/data/window_glue/a12c_10.g6 at (6,5), windows 5:5:15, 5:5:14.
set -u
cd "$(dirname "$0")"
T=$(mktemp -d "${TMPDIR:-/tmp}/pfsn_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
gcc -O3 -march=x86-64-v2 -I../src -o $T/gm ../src/glue_mac.c 2>/dev/null && gcc -O3 -march=x86-64-v2 -I../src -o $T/pf ../src/pool_filter.c 2>/dev/null || { echo "FAIL: build"; exit 1; }
$T/gm --omega 6 --alpha 5 --list-rows data/window_glue/a12c_10.g6 > $T/rows.m
L=3000; BASE="--windows 5:5:15,5:5:14 --omega 6 --alpha 5 --mu-window --demand-bounds --triple-prop --quad-window"
$T/pf $BASE --node-limit $L < $T/rows.m > $T/plain.out 2>/dev/null
$T/pf $BASE --node-limit $L --show-nodes < $T/rows.m > $T/sn.out 2>/dev/null
strip() { sed -E 's/ nodes=[0-9,]+//; s/ t=[0-9.]+$//' "$1"; }
check "10 lines" "10" "$(grep -c . $T/sn.out)"
check "verdicts identical with and without --show-nodes" "same" "$(cmp -s <(strip $T/plain.out) <(strip $T/sn.out) && echo same)"
check "no nodes= without the flag" "0" "$(grep -c 'nodes=' $T/plain.out)"
check "one count per window, before t=" "10" "$(grep -cE ' nodes=[0-9]+,[0-9]+ t=[0-9.]+$' $T/sn.out)"
# per (graph, window): verdict and count
awk '{n = split($0, f, " "); split("", v); k = 0; for (i = 1; i <= n; i++) { if (f[i] ~ /^w[0-9]+:/) { sub(/.*=/, "", f[i]); v[++k] = f[i] } if (f[i] ~ /^nodes=/) { sub(/nodes=/, "", f[i]); split(f[i], c, ",") } }
      for (j = 1; j <= k; j++) print v[j], c[j] }' $T/sn.out > $T/vc.txt
check "UNKNOWN exactly when the count exceeds the limit" "0" "$(awk -v L=$L '($1 == "UNKNOWN") != ($2 > L)' $T/vc.txt | grep -c .)"
check "the sample has UNKNOWN and decided windows" "1 1" "$(grep -q '^UNKNOWN' $T/vc.txt && echo 1) $(grep -qE '^(PASS|PRUNE)' $T/vc.txt && echo 1)"
M=$(awk '$1 != "UNKNOWN" && $2 > m {m = $2} END {print m + 0}' $T/vc.txt)
$T/pf $BASE --node-limit $M --show-nodes < $T/rows.m > $T/m.out 2>/dev/null
awk '{n = split($0, f, " "); for (i = 1; i <= n; i++) if (f[i] ~ /^w[0-9]+:/) { sub(/.*=/, "", f[i]); print f[i] } }' $T/m.out > $T/mv.txt
check "at --node-limit = the largest decided count ($M), decided windows keep their verdicts" "0" "$(paste -d' ' $T/vc.txt $T/mv.txt | awk '$1 != "UNKNOWN" && $1 != $3' | grep -c .)"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
