#!/bin/bash
# Test for pool_filter --compute-rows [--prefix-reuse] (2026-11-07; src/rows_core.h shared with glue_mac): the output must
# equal "glue_mac --list-rows | pool_filter" byte for byte (the t= field dropped) on: 400 sorted complemented order-13
# eq6_4_6 (eq N = 27 degree 13 options, two windows), with and without --prefix-reuse; 300 complemented order-11 ge6_5_6
# at (6,6) window 9:2:9 (o21d9); the 21-line guard fixture (rows dying out, then a longer shared prefix); --kappa; input
# lines that still carry masks (ignored). Option errors. Mutant: rows_core.h without the pf_valid guard must differ on
# the guard fixture (the planted-mutant practice, 2026-11-07). SRC=<pool_filter.c> tests another copy (headers beside it).
set -u
cd "$(dirname "$0")"
T=$(mktemp -d "${TMPDIR:-/tmp}/pf_cr_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
S=${SRC:-../src/pool_filter.c}; SD=$(dirname "$S")
gcc -O3 -march=x86-64-v2 -I"$SD" -o $T/pf "$S" 2> $T/b.err || { echo "FAIL: build pool_filter"; cat $T/b.err; exit 1; }
gcc -O3 -march=x86-64-v2 -I../src -o $T/gm ../src/glue_mac.c 2> $T/b.err || { echo "FAIL: build glue_mac"; exit 1; }
COMPLG=${NAUTY_COMPLG:-nauty-complg}
strip() { sed 's/ t=[0-9.]*$//'; }
same() {   # same NAME "GLUE_MAC TARGET" "POOL_FILTER OPTIONS" INPUT [EXTRA]: pipeline vs --compute-rows [EXTRA]
    local name=$1 tg=$2 po=$3 in=$4 ex=${5:-}
    $T/gm $tg --list-rows $in 2> /dev/null | $T/pf $tg $po 2> /dev/null | strip > $T/p1
    $T/pf --compute-rows $ex $tg $po < $in 2> $T/p2.err | strip > $T/p2
    check "$name: identical output ($(grep -c . $T/p1) lines)" "same" "$(cmp -s $T/p1 $T/p2 && echo same)"; }
EQ="--omega 6 --alpha 5 --maxreg 6"
OEQ="--windows 13:11:16,14:11:16 --node-limit 1000000 --mu-window --demand-bounds --triple-prop"
cut -d' ' -f1 data/seeds/eq6_4_6_n13_head400.g6 | $COMPLG -q | LC_ALL=C sort > $T/a13.g6   # fixture = head -400 of the unsorted eq6_4_6_n13 (2026-11-07)
same "order-13 eq A, two windows" "$EQ" "$OEQ" $T/a13.g6
same "order-13 eq A, two windows, --prefix-reuse" "$EQ" "$OEQ" $T/a13.g6 --prefix-reuse
check "  ... levels reused (> 0)" "1" "$(awk '/prefix-reuse:/ { print ($6 > 0) ? 1 : 0 }' $T/p2.err)"
check "  ... not vacuous (400 lines)" "400" "$(grep -c . $T/p1)"
cut -d' ' -f1 data/catalogue_samples/ge6_5_6_n11_head300.g6 | $COMPLG -q > $T/b11.g6
same "order-11 ge6_5_6 complements, (6,6) 9:2:9" "--omega 6 --alpha 6" "--windows 9:2:9 --node-limit 100000" $T/b11.g6 --prefix-reuse
G=data/glue_mac_prefix/guard_e16c.g6
same "guard fixture, 10:11:16" "$EQ" "--windows 10:11:16 --node-limit 100000 --mu-window" $G --prefix-reuse
check "  ... some graphs have no row (no line)" "1" "$([ $(grep -c . $T/p1) -lt 21 ] && [ -s $T/p1 ] && echo 1)"
same "--kappa" "$EQ" "--kappa --mu-cap 20" $T/a13.g6 --prefix-reuse
$T/gm $EQ --list-rows $T/a13.g6 2> /dev/null > $T/withmasks
$T/pf --compute-rows $EQ $OEQ < $T/withmasks 2> /dev/null | strip > $T/p3
$T/pf --compute-rows $EQ $OEQ < $T/a13.g6 2> /dev/null | strip > $T/p4
check "input lines carrying masks: masks ignored" "same" "$(cmp -s $T/p3 $T/p4 && echo same)"
$T/pf --prefix-reuse $EQ $OEQ < /dev/null > /dev/null 2>&1; check "--prefix-reuse without --compute-rows: exit 1" "1" "$?"
$T/pf --compute-rows --complement-input $EQ $OEQ < /dev/null > /dev/null 2>&1; check "--compute-rows with --complement-input: exit 1" "1" "$?"
# --complement-graph (2026-11-07): = complg -q | pool_filter --compute-rows, byte for byte; the complement and key writer
# against complg at orders 5, 12, 20, 24 (= KC_MAXN, the largest pool_filter accepts; pool_filter's read_g6 and
# rows_core.h's wr, compiled into a harness with main renamed); an order-25 input is refused
$COMPLG -q < $T/a13.g6 > $T/a13s.g6   # the stored (uncomplemented) graphs again
$COMPLG -q < $T/a13s.g6 | $T/pf --compute-rows --prefix-reuse $EQ $OEQ 2> /dev/null | strip > $T/c1
$T/pf --compute-rows --prefix-reuse --complement-graph $EQ $OEQ < $T/a13s.g6 2> /dev/null | strip > $T/c2
check "--complement-graph = complg | pool_filter --compute-rows (400 eq A, two windows)" "same 400" "$(cmp -s $T/c1 $T/c2 && echo same) $(grep -c . $T/c1)"
cat > $T/h.c <<'EOF'
#define main pf_main
#include "pool_filter.c"
#undef main
int main(void) { char s[200], o[200]; uint32_t a[KC_MAXN];
    while (scanf("%199s", s) == 1) { int n = read_g6(s, a); uint32_t full = (1u << n) - 1;
        for (int v = 0; v < n; v++) a[v] = ~a[v] & full & ~(1u << v); wr(a, n, o); puts(o); } return 0; }
EOF
gcc -O1 -I"$SD" -w -o $T/h $T/h.c 2> $T/h.err
for n in 5 12 20 24; do ${NAUTY_GENRANG:-nauty-genrang} -g -P50 $n 40 2> /dev/null; done > $T/gs.g6
check "complement + wr = complg at orders 5, 12, 20, 24 ($(grep -c . $T/gs.g6) random graphs)" "same 160" "$(cmp -s <($T/h < $T/gs.g6) <($COMPLG -q < $T/gs.g6) && echo same) $(grep -c . $T/gs.g6)"
${NAUTY_GENRANG:-nauty-genrang} -g -P50 25 1 2> /dev/null > $T/g25.g6
$T/pf --compute-rows --complement-graph $EQ $OEQ < $T/g25.g6 > /dev/null 2>&1; check "an order-25 input is refused (KC_MAXN 24): exit 1" "1" "$?"
$T/pf --complement-graph $EQ $OEQ < /dev/null > /dev/null 2>&1; check "--complement-graph without --compute-rows: exit 1" "1" "$?"
# mutant: no pf_valid guard (reuse levels a graph whose rows died never computed)
mkdir $T/m; cp "$SD"/*.h "$S" $T/m/
sed -i 's/sh < nb \&\& sh <= pf_valid \&\&/sh < nb \&\&/' $T/m/rows_core.h
if cmp -s "$SD/rows_core.h" $T/m/rows_core.h; then check "mutant planted" "changed" "unchanged"; else
  gcc -O3 -march=x86-64-v2 -I$T/m -o $T/pfm $T/m/$(basename "$S") 2> /dev/null
  $T/pf --compute-rows --prefix-reuse $EQ --kappa --mu-cap 20 < $G 2> /dev/null > $T/k1
  $T/pfm --compute-rows --prefix-reuse $EQ --kappa --mu-cap 20 < $G 2> /dev/null > $T/k2
  check "mutant without the pf_valid guard differs on the guard fixture" "differs" "$(cmp -s $T/k1 $T/k2 || echo differs)"; fi
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
