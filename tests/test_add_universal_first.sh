#!/bin/bash
# tests for scripts/add_universal_first.py (2026-12-08): each graph gets a new vertex 0 joined to every vertex.
# References (nauty): addptg -c (a new vertex joined to all, added last), compared up to isomorphism line by line; and
# delptg -v0 (delete vertex 0, no relabelling), which must give back exactly the input line. Together these imply that
# vertex 0 is joined to every other vertex. Inputs: catalogues of orders 1 to 10 shipped with the release and the
# order-18 fixture (the runs used order 18). A mutant (vertex added last, as nauty's addptg does) must fail.
set -u
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
NAUTY=${NAUTY_DIR:-$HOME/nauty2_9_3}
AU=${ADD_UNIVERSAL:-../scripts/add_universal_first.py}
T=$(mktemp -d "${TMPDIR:-/tmp}/add_universal_test_XXXXXX"); [ -n "${KEEP:-}" ] || trap 'rm -rf "$T"' EXIT
D=../data
{ cat $D/K1/K1.g6 $D/ge6_3_5/ge6_3_5_n2.g6 $D/ge6_4_5/ge6_4_5_n5.g6 $D/ge6_4_6/ge6_4_6_n7.g6 $D/ge6_5_5/ge6_5_5_n8.g6
  head -n 3000 $D/ge6_5_6/ge6_5_6_n10.g6; cat data/check_clean_run_n18_clean.g6; } | cut -d' ' -f1 > $T/in.g6
n=$(wc -l < $T/in.g6)
n18=$(awk 'substr($1, 1, 1) == "Q"' $T/in.g6 | wc -l)
echo "    $n input graphs ($n18 of order 18)"
check "not vacuous: order-18 graphs in the input" yes "$([ "$n18" -gt 0 ] && echo yes)"

python3 -I $AU < $T/in.g6 > $T/out.g6
check "one output line per input line" "$n" "$(wc -l < $T/out.g6)"
check "deleting vertex 0 gives back exactly the input" same "$($NAUTY/delptg -q -v0 < $T/out.g6 | cmp -s - $T/in.g6 && echo same)"
$NAUTY/addptg -q -c < $T/in.g6 | $NAUTY/labelg -q > $T/ref.can
check "isomorphic to addptg -c, line by line" same "$($NAUTY/labelg -q < $T/out.g6 | cmp -s - $T/ref.can && echo same)"

# mutant: the new vertex last (addptg -c itself) passes the isomorphism check but not the vertex-0 check
$NAUTY/addptg -q -c < $T/in.g6 > $T/last.g6
check "mutant (vertex added last): deleting vertex 0 does not give back the input" differs \
    "$($NAUTY/delptg -q -v0 < $T/last.g6 | cmp -s - $T/in.g6 && echo same || echo differs)"
echo "add_universal_first: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
