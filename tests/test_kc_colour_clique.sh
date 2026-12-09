#!/bin/bash
# kappa_core.h KC_COLCLIQUE (2026-10-15): kappa's clique by the colouring branch and bound (pool_filter --colour-clique,
# extend_range_k_i --kappa-colour-clique) against the old index-order search. pool_filter --kappa on (6,6) rows of stored
# sample graphs (orders 12 and 13, tests/data/ge6_5_6_samples/): kappa equal wherever neither search hit the node
# limit, no new limit hits, far fewer nodes. extend_range_k_i on the pruned (6,6) complement run: the same graphs and the
# same kappa / self_compatible / maxmu, except capped values ("K+", both >= the cap). SRCDIR=<dir with kappa_core.h,
# pool_filter.c, extend_range_k_i.c> tests another copy (mutants; the reference always builds ../src). About 1 minute.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
SRCDIR=${SRCDIR:-../src}; D=data/ge6_5_6_samples; N=$HOME/nauty2_9_3
T=$(mktemp -d "${TMPDIR:-/tmp}/kc_cc_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -march=x86-64-v2 -I$SRCDIR -o $T/pf $SRCDIR/pool_filter.c
gcc -O3 -march=x86-64-v2 -I../src -o $T/pf_ref ../src/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
gcc -O3 -mpopcnt -I$SRCDIR -I../src -I$N -o $T/rk $SRCDIR/extend_range_k_i.c $N/nauty.a -lm
TO="timeout ${TEST_TIMEOUT:-600}"
kap() { grep -o 'kappa=[0-9+]*' $1 | cut -d= -f2; }
for n in 12 13; do
    cnt=$([ $n = 12 ] && echo 120 || echo 400)
    cut -d' ' -f1 $D/ge6_5_6_n${n}_kappa66_sample1000_20261015.txt | head -$cnt > $T/a.g6
    $N/complg -q < $T/a.g6 > $T/ac.g6; $T/gm --omega 6 --alpha 6 --list-rows $T/ac.g6 > $T/rows$n.txt 2>/dev/null
    $TO $T/pf_ref --kappa --omega 6 --alpha 6 --node-limit 3000000 < $T/rows$n.txt > $T/old$n.txt 2>/dev/null
    rc=0; $TO $T/pf --kappa --omega 6 --alpha 6 --node-limit 3000000 --colour-clique < $T/rows$n.txt > $T/new$n.txt 2>/dev/null || rc=$?
    check "[order $n, $cnt graphs] pool_filter --colour-clique exits 0" 0 $rc
    res=$(paste -d' ' <(kap $T/old$n.txt) <(kap $T/new$n.txt) | awk '{if ($1 !~ /\+/ && $2 !~ /\+/) { n++; if ($1 != $2) d++ } else if ($2 ~ /\+/ && $1 !~ /\+/) w++} END {print n + 0, d + 0, w + 0}')
    set -- $res
    check "[order $n] kappa equal on every graph neither search limited (not vacuous: > 100), no new limit hits" "yes 0 0" \
        "$([ $1 -gt 100 ] && echo yes) $2 $3"
    on=$(grep -o 'nodes=[0-9]*' $T/old$n.txt | cut -d= -f2 | awk '{s += $1} END {print s}')
    nn=$(grep -o 'nodes=[0-9]*' $T/new$n.txt | cut -d= -f2 | awk '{s += $1} END {print s}')
    check "[order $n] fewer nodes in all ($nn vs $on)" yes "$([ $nn -lt $on ] && echo yes)"
done
# extend_range_k_i: four sample-tree roots (complemented), kappa >= 6 at 13, 14, cap 11
sed -n '100p;200p;250p;400p' $D/ge6_5_6_n11_sampletree_roots_20261015.g6 > $T/s.g6; $N/complg -q < $T/s.g6 > $T/seeds.g6
O="--omega 6 --alpha 5 --to 14 --save-from 13 --skip-base-check --prune-depth0 --kappa-min-at 13:6,14:6 --kappa-prune-from 13 --kappa-cap 11 --no-masks"
$TO $T/rk 6 $T/seeds.g6 $T/e_old $O > /dev/null 2>&1
rc=0; $TO $T/rk 6 $T/seeds.g6 $T/e_new $O --kappa-colour-clique --kappa-incremental-from 12 > /dev/null 2>&1 || rc=$?
fields() { grep -E '^[0-9]+ ' $T/$1.g6 | awk '{print $1, $2, $3, $4, $5}' | sort; }
check "extend_range_k_i --kappa-colour-clique exits 0; same graphs (not vacuous: > 100)" "0 yes yes" \
    "$rc $(cmp -s <(fields e_old | cut -d' ' -f1,2) <(fields e_new | cut -d' ' -f1,2) && echo yes) $([ $(fields e_old | wc -l) -gt 100 ] && echo yes)"
check "extend_range_k_i: kappa/self_compatible/maxmu equal except capped values (both >= 11)" 0 \
    "$(join <(fields e_old | awk '{print $1"_"$2, $3, $4, $5}') <(fields e_new | awk '{print $1"_"$2, $3, $4, $5}') | awk '{ if ($2 != $5) { a = $2; b = $5; if (a ~ /\+/ && b ~ /\+/) { gsub(/kappa=|\+/, "", a); gsub(/kappa=|\+/, "", b); if (a < 11 || b < 11) bad++ } else bad++ } if ($3 != $6 || $4 != $7) bad++ } END {print bad + 0}')"
echo "kc_colour_clique: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
