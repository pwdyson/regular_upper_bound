#!/bin/bash
# Every option a tool parses is in its usage text (2026-11-03; the user, after --kappa-incremental-from and --window-prune
# were missed: 28 extend_range_k_i options were parsed but not listed). For src/extend_range_k_i.c (usage on no
# arguments), src/glue_mac.c (usage on no files) and src/pool_filter.c (--help): the options in the source's
# strcmp(..., "--x") calls must each appear as a whole option in the printed usage. A new option without a usage line
# fails here. Also: pool_filter --help exits 0 and the usage texts are non-empty.
set -u
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/optdoc_test_XXXXXX"); trap 'rm -rf $T' EXIT
NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/sse42}
gcc -O3 -march=x86-64-v2 -I../src -o $T/pool_filter ../src/pool_filter.c 2> /dev/null || { echo "FAIL: build pool_filter"; exit 1; }
gcc -O3 -march=x86-64-v2 -I../src -o $T/glue_mac ../src/glue_mac.c 2> /dev/null || { echo "FAIL: build glue_mac"; exit 1; }
if [ -f $NB/nauty.a ]; then
    gcc -O3 -mpopcnt -msse4.2 -DUSE_SSE42 -I$NB -I../src -o $T/extend_range_k_i ../src/extend_range_k_i.c $NB/nauty.a -lm 2> /dev/null || { echo "FAIL: build extend_range_k_i"; exit 1; }
else echo "SKIP: extend_range_k_i (no $NB/nauty.a)"; fi
$T/pool_filter --help > $T/pool_filter.u 2>&1; rc=$?
check "pool_filter --help exits 0" "0" "$rc"
$T/glue_mac > $T/glue_mac.u 2>&1
[ -x $T/extend_range_k_i ] && $T/extend_range_k_i > $T/extend_range_k_i.u 2>&1
for t in pool_filter glue_mac extend_range_k_i; do
    [ -f $T/$t.u ] || continue
    grep -o -E 'strcmp\([^,()]+, *"--[a-zA-Z0-9-]+"' ../src/$t.c | sed 's/.*"\(--[^"]*\)"/\1/' | sort -u > $T/$t.src
    grep -oE -- '--[a-zA-Z0-9-]+' $T/$t.u | sort -u > $T/$t.doc
    check "$t: usage text non-empty, >= 10 options parsed" "yes" "$( [ -s $T/$t.u ] && [ $(grep -c . $T/$t.src) -ge 10 ] && echo yes)"
    check "$t: every parsed option is in the usage text" "" "$(comm -23 $T/$t.src $T/$t.doc | tr '\n' ' ' | sed 's/ $//')"
done
echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
