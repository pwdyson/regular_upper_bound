#!/bin/bash
# Regression tests for src/triple_kappa.c (kappa3 / kappa4; built as bin/triple_kappa, bin/kappa34,
# bin/kappa34m). Builds its own copies from the current source (plain and, if available, with
# AddressSanitizer) so it never touches a binary that running jobs use. Fixtures: tests/data/triple_kappa/.
set -e
cd "$(dirname "$0")"

PASS=0
FAIL=0
check() {
    local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then
        echo "PASS: $desc"; PASS=$((PASS+1))
    else
        echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1))
    fi
}

D=data/triple_kappa
T=$(mktemp -d "${TMPDIR:-/tmp}/triple_kappa_test_XXXXXX")
trap 'rm -rf $T' EXIT
SRC=${SRC:-../src/triple_kappa.c}   # SRC=<other copy> points the test at a modified source
gcc -O3 -march=x86-64-v2 -Wall -o $TO $T/tk "$SRC"
ASAN=""
TO="timeout ${TEST_TIMEOUT:-120}"   # every program call is time-limited, so a broken build fails instead of hanging
if gcc -O1 -g -fsanitize=address -march=x86-64-v2 -o $T/tk_asan "$SRC" 2>/dev/null; then   # run through a wrapper that lifts a soft
    printf '#!/bin/bash\nulimit -Sv unlimited\nexec %q "$@"\n' $T/tk_asan > $T/tk_asan.sh   # ulimit -v (ASan reserves ~15 TB of
    chmod +x $T/tk_asan.sh; ASAN=$T/tk_asan.sh; fi                                           # address space; 2026-11-12)
field() { grep -oE "(^| )$1=[0-9]+\+?" | sed "s/.*$1=//"; }   # values of one field, one per line
summary() { sort | uniq -c | awk '{printf "%s%s:%s", (NR>1?" ":""), $2, $1}'; }

# 1. order 3, (6,6) target, mu capped at 3: all 8 rows, every pair/triple/quadruple realisable -> 8 x 3.
out=$($TO $T/tk --omega 6 --alpha 6 --mu-cap 3 < $D/g65_n3_target66.m)
check "order 3 cap 3: kappa"  "24:4" "$(echo "$out" | field kappa | summary)"
check "order 3 cap 3: kappa3" "24:4" "$(echo "$out" | field kappa3 | summary)"
check "order 3 cap 3: kappa4" "24:4" "$($TO $T/tk --omega 6 --alpha 6 --mu-cap 3 --quads < $D/g65_n3_target66.m | field kappa4 | summary)"

# 2. overflow regression (fixed 2026-10-05): cap 9 -> 72 expanded vertices (the old row buffer held
#    4 x 8 + 1 = 33) and kappa3 = 67 (the old clique array held 64). Under ASan any overflow aborts.
in3=$(head -1 $D/g65_n3_target66.m)
check "overflow case: kappa3 = 67" "67" "$(echo "$in3" | $TO $T/tk --omega 6 --alpha 6 --mu-cap 9 | field kappa3)"
check "overflow case: kappa4 = 67" "67" "$(echo "$in3" | $TO $T/tk --omega 6 --alpha 6 --mu-cap 9 --quads | field kappa4)"
if [ -n "$ASAN" ]; then
    check "overflow case under ASan (kappa3)" "67" "$(echo "$in3" | $TO $ASAN --omega 6 --alpha 6 --mu-cap 9 2>&1 | field kappa3)"
    check "overflow case under ASan (kappa4)" "67" "$(echo "$in3" | $TO $ASAN --omega 6 --alpha 6 --mu-cap 9 --quads 2>&1 | field kappa4)"
    check "order-16 sample under ASan" "2:10" "$($TO $ASAN --omega 6 --alpha 6 < $D/g65_n16_target66.m 2>&1 | field kappa3 | summary)"
else
    echo "SKIP: AddressSanitizer not available"
fi

# 3. soundness and tightness on real witnesses: order-14 neighbourhoods of order-19 ge6_5_6 witnesses
#    have exactly 4 non-neighbours, so kappa3' and kappa4' must be >= 4 (and are exactly 4).
w=$($TO $T/tk --omega 6 --alpha 5 --complement-input < $D/ge6_4_6_n14_witness_nbhds.m)
check "witness nbhds order 14: kappa3' all 4" "4:74" "$(echo "$w" | field kappa3 | summary)"
check "witness nbhds order 14: kappa4' all 4" "4:74" \
    "$($TO $T/tk --omega 6 --alpha 5 --complement-input --quads < $D/ge6_4_6_n14_witness_nbhds.m | field kappa4 | summary)"

# 4. kappa column = pool_filter's kappa (same mu cap 14); kappa3 values on the (6,6) order-16 sample.
o=$($TO $T/tk --omega 6 --alpha 6 < $D/g65_n16_target66.m)
pf=$($TO ../bin/pool_filter --kappa --mu-cap 14 --omega 6 --alpha 6 --node-limit 50000000 < $D/g65_n16_target66.m | field kappa | tr '\n' ' ')
check "order-16 sample: kappa = pool_filter kappa" "$pf" "$(echo "$o" | field kappa | tr '\n' ' ')"
check "order-16 sample: kappa3" "2:10" "$(echo "$o" | field kappa3 | summary)"

# 5. kappa4 <= kappa3 <= kappa on every line computed above.
bad=$( { echo "$w"; echo "$o"; } | awk '{k=k3=""; for(i=1;i<=NF;i++){if($i~/^kappa=/)k=substr($i,7)+0; if($i~/^kappa3=/)k3=substr($i,8)+0} if(k3>k)print}' | wc -l)
check "kappa3 <= kappa on every line" "0" "$bad"

# 6. worker mode: HIST over the batch equals the standalone histogram; COUNT/DONE; --report-min filters.
$TO $T/tk 6 $D/ge6_4_6_n14_witness_nbhds.m $T/wk --omega 6 --alpha 5 --complement-input --report-min 5
check "worker HIST" "HIST 14 4:74" "$(grep '^HIST' $T/wk.g6)"
check "worker reported lines (none >= 5)" "0" "$(grep -vcE '^(HIST|COUNT|DONE)' $T/wk.g6 || true)"
check "worker DONE" "DONE 74" "$(grep '^DONE' $T/wk.g6)"

# 7. --target T (decision mode "kappa3 >= T?", for pruning): keep = T rows found or a node limit hit; discard only
#    after a completed search; the decision must agree with the exact value from the normal mode.
dec() { field result | sort | uniq -c | awk '{printf "%s%s:%s", (NR>1?" ":""), $2, $1}'; }
decvia() { grep -oE 'result=\S+ via=\S+' | sort | uniq -c | awk '{printf "%s%s/%s:%s", (NR>1?" ":""), substr($2,8), substr($3,5), $1}'; }
field_s() { grep -oE "(^| )$1=[a-z]+" | sed "s/.*$1=//"; }
result() { field_s result | sort | uniq -c | awk '{printf "%s%s:%s", (NR>1?" ":""), $2, $1}'; }
W="--omega 6 --alpha 5 --complement-input"
check "target 4 on witness nbhds (kappa3' = 4): all kept, found" "keep/found:74" "$($TO $T/tk $W --target 4 < $D/ge6_4_6_n14_witness_nbhds.m | decvia)"
check "target 5 on witness nbhds: all discarded (pairs kappa' = 4)" "discard/pairs:74" "$($TO $T/tk $W --target 5 < $D/ge6_4_6_n14_witness_nbhds.m | decvia)"
check "target 4/5 with --quads agree" "keep/found:74 | discard/pairs:74" \
    "$($TO $T/tk $W --quads --target 4 < $D/ge6_4_6_n14_witness_nbhds.m | decvia) | $($TO $T/tk $W --quads --target 5 < $D/ge6_4_6_n14_witness_nbhds.m | decvia)"
check "order-16 sample (kappa 5-7, kappa3 2), target 3: discarded by the triple search" "discard/triples:10" \
    "$($TO $T/tk --omega 6 --alpha 6 --target 3 < $D/g65_n16_target66.m | decvia)"
check "order-16 sample, target 8: discarded by pairs" "discard/pairs:10" "$($TO $T/tk --omega 6 --alpha 6 --target 8 < $D/g65_n16_target66.m | decvia)"
agree=yes
exact=$(echo "$o" | field kappa3 | tr '\n' ' ')
for t in 1 2 3 4 5 6 7 8; do
    want=$(for v in $exact; do [ $v -ge $t ] && echo keep || echo discard; done | tr '\n' ' ')
    got=$($TO $T/tk --omega 6 --alpha 6 --target $t < $D/g65_n16_target66.m | field_s result | tr '\n' ' ')
    [ "$want" = "$got" ] || agree="no (T=$t)"
done
check "order-16 sample, T = 1..8: decision == (exact kappa3 >= T) on every graph" yes "$agree"
check "node limit hit -> keep (never discard undecided)" "keep/limit:10" "$($TO $T/tk --omega 6 --alpha 6 --target 3 --node-limit 1 < $D/g65_n16_target66.m | decvia)"
check "order 2, --mu-cap 2: exact mode gives 8 (capped)" "8:2" "$($TO $T/tk --omega 6 --alpha 6 --mu-cap 2 < $D/g65_n2_target66.m | field kappa3 | summary)"
check "order 2, --mu-cap 2 --target 9: cap raised to T, kept (true kappa3 >= 33)" "keep/found:2" "$($TO $T/tk --omega 6 --alpha 6 --mu-cap 2 --target 9 < $D/g65_n2_target66.m | decvia)"
$TO $T/tk 6 $D/g65_n16_target66.m $T/wt --omega 6 --alpha 6 --target 2
check "worker --target 2: HIST 1 (keep) for all" "HIST 16 1:10" "$(grep '^HIST' $T/wt.g6)"
$TO $T/tk 6 $D/g65_n16_target66.m $T/wt3 --omega 6 --alpha 6 --target 3
check "worker --target 3: HIST 0 (discard), no lines" "HIST 16 0:10 / 0" "$(grep '^HIST' $T/wt3.g6) / $(grep -vcE '^(HIST|COUNT|DONE)' $T/wt3.g6 || true)"
# candidate ordering (most-connected rows first; order only): with a 100,000-node triple limit the order-11 graph
# must be kept because 9 rows were FOUND (index order needed 1.27M nodes and would stop at the limit instead)
check "ordering: order 11, T = 9 found within 100,000 nodes" "keep/found:1" \
    "$($TO $T/tk --omega 6 --alpha 6 --target 9 --node-limit 100000 < $D/g65_n11_target66.m | decvia)"
if [ -n "$ASAN" ]; then
    check "ASan: target 3 on order-16 sample" "discard/triples:10" "$($TO $ASAN --omega 6 --alpha 6 --target 3 < $D/g65_n16_target66.m 2>&1 | decvia)"
fi

echo "triple_kappa: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
