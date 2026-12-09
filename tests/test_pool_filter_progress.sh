#!/bin/bash
# Test for pool_filter --progress (2026-11-21): with --windows, per window " prog=k0/n0:k1/n1" (where an UNKNOWN search
# stopped: branch k of n candidates at depths 0 and 1) and " est=E" (Knuth random-probe estimate of the full search's node
# count), "-" for decided windows, after nodes= and before t=. Checks: verdicts and node counts identical with and without
# --progress (the probes leave the search state alone); no prog= / est= without the flag; one entry per window; decided
# windows "-", UNKNOWN windows 1 <= k0 <= n0; every UNKNOWN window's est within a factor 2 of its true node count (the same
# window rerun at a high limit, where it is PRUNE: the full search tree); the same est on a rerun (fixed seed); --progress-probes
# 1 still gives a positive est; " pest=Q" after est= (2026-11-21): "-" for decided windows, nodes * n0 / k0 for UNKNOWN ones
# (so >= nodes). Sample: tests/data/window_glue/a12c_10.g6 at (6,5), windows 5:5:15, 5:5:14, limits 100 and 300.
set -u
cd "$(dirname "$0")"
T=$(mktemp -d "${TMPDIR:-/tmp}/pfpr_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
gcc -O3 -march=x86-64-v2 -I../src -o $T/gm ../src/glue_mac.c 2>/dev/null && gcc -O3 -march=x86-64-v2 -I../src -o $T/pf ../src/pool_filter.c 2>/dev/null || { echo "FAIL: build"; exit 1; }
$T/gm --omega 6 --alpha 5 --list-rows data/window_glue/a12c_10.g6 > $T/rows.m
BASE="--windows 5:5:15,5:5:14 --omega 6 --alpha 5 --mu-window --demand-bounds --triple-prop --quad-window"
$T/pf $BASE --node-limit 100000000 --show-nodes < $T/rows.m > $T/full.out 2>/dev/null
check "full run: every window PRUNE (the true node counts are full trees)" "20" "$(grep -o '=PRUNE' $T/full.out | grep -c .)"
for L in 100 300; do
  $T/pf $BASE --node-limit $L --show-nodes < $T/rows.m > $T/plain$L.out 2>/dev/null
  $T/pf $BASE --node-limit $L --show-nodes --progress < $T/rows.m > $T/pr$L.out 2>/dev/null
  strip() { sed -E 's/ prog=[^ ]+//; s/ est=[^ ]+//; s/ pest=[^ ]+//; s/ t=[0-9.]+$//' "$1"; }
  check "L=$L: 10 lines" "10" "$(grep -c . $T/pr$L.out)"
  check "L=$L: verdicts and nodes identical with and without --progress" "same" "$(cmp -s <(strip $T/plain$L.out) <(strip $T/pr$L.out) && echo same)"
  check "L=$L: no prog= / est= / pest= without the flag" "0" "$(grep -cE 'prog=|est=' $T/plain$L.out)"
  check "L=$L: prog=, est=, pest= with one entry per window, after nodes=, before t=" "10" \
    "$(grep -cE ' nodes=[0-9]+,[0-9]+ prog=[^ ,]+,[^ ,]+ est=[^ ,]+,[^ ,]+ pest=[^ ,]+,[^ ,]+ t=[0-9.]+$' $T/pr$L.out)"
  # pest per (graph, window): "-" when decided, else nodes * n0 / k0 (printed %.3g: compare within 0.5%)
  check "L=$L: pest = nodes * n0 / k0 for UNKNOWN windows, - for decided ones" "0" "$(awk '{ k = 0
      for (i = 1; i <= NF; i++) { f = $i
        if (f ~ /^w[0-9]+:/) { sub(/.*=/, "", f); v[++k] = f }
        else if (f ~ /^nodes=/) { sub(/nodes=/, "", f); split(f, nd, ",") }
        else if (f ~ /^prog=/) { sub(/prog=/, "", f); split(f, pg, ",") }
        else if (f ~ /^pest=/) { sub(/pest=/, "", f); split(f, pe, ",") } }
      for (j = 1; j <= k; j++) {
        if (v[j] != "UNKNOWN") { if (pe[j] != "-") print "decided", j; continue }
        split(pg[j], a, "[/:]"); want = nd[j] * a[2] / a[1]
        if (!(pe[j] + 0 >= want * 0.995 && pe[j] + 0 <= want * 1.005 && pe[j] + 0 >= nd[j])) print "bad", pe[j], want } }' $T/pr$L.out | grep -c .)"
  # per (graph, window): verdict, prog, est, true count
  awk 'FILENAME == ARGV[1] { for (i = 1; i <= NF; i++) if ($i ~ /^nodes=/) { sub(/nodes=/, "", $i); n = split($i, c, ","); for (j = 1; j <= n; j++) tr[FNR, j] = c[j] } next }
       { k = 0; for (i = 1; i <= NF; i++) { if ($i ~ /^w[0-9]+:/) { v = $i; sub(/.*=/, "", v); vv[++k] = v }
           if ($i ~ /^prog=/) { p = $i; sub(/prog=/, "", p); split(p, pp, ",") } if ($i ~ /^est=/) { e = $i; sub(/est=/, "", e); split(e, ee, ",") } }
         for (j = 1; j <= k; j++) print vv[j], pp[j], ee[j], tr[FNR, j] }' $T/full.out $T/pr$L.out > $T/v$L.txt
  check "L=$L: decided windows show - / -" "0" "$(awk '$1 != "UNKNOWN" && ($2 != "-" || $3 != "-")' $T/v$L.txt | grep -c .)"
  check "L=$L: UNKNOWN windows: 1 <= k0 <= n0" "0" "$(awk '$1 == "UNKNOWN" { split($2, a, "[/:]"); if (!(a[1] >= 1 && a[1] <= a[2])) print }' $T/v$L.txt | grep -c .)"
  check "L=$L: the sample has UNKNOWN windows" "1" "$(grep -q '^UNKNOWN' $T/v$L.txt && echo 1)"
  check "L=$L: every UNKNOWN est within a factor 2 of the true count" "0" "$(awk '$1 == "UNKNOWN" && !($3 + 0 >= $4 / 2 && $3 + 0 <= $4 * 2)' $T/v$L.txt | grep -c .)"
done
$T/pf $BASE --node-limit 300 --show-nodes --progress < $T/rows.m > $T/again.out 2>/dev/null
check "the same est on a rerun (fixed seed)" "same" "$(cmp -s <(grep -o 'est=[^ ]*' $T/pr300.out) <(grep -o 'est=[^ ]*' $T/again.out) && echo same)"
$T/pf $BASE --node-limit 300 --progress-probes 1 < $T/rows.m > $T/p1.out 2>/dev/null
check "--progress-probes 1: UNKNOWN windows still get a positive est" "0" \
  "$(grep -o 'est=[^ ]*' $T/p1.out | tr ',' '\n' | sed 's/est=//' | awk '$1 != "-" && !($1 + 0 > 0)' | grep -c .)"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
