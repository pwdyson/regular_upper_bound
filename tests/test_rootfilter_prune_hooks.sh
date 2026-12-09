#!/bin/bash
# test_rootfilter_prune_hooks.sh (2026-12-07) -- sources moved into src/ for the paper's code release:
#  (1) src/rootfilter.c (copy of runs/eq27_d15_vbv_20261112_174300/rootfilter.c) and src/rangeki_hybrid.c, built here,
#      pass tests/test_vbv_checks.sh in place of the run directory's binaries (HYB, RF);
#  (2) src/prune646.c (copy of runs/d14_timing_20261202_184512/prune646.c; geng646 = geng + the eq6_4_6 hook): geng646 -u n =
#      data/eq6_4_6 catalogue count for n = 4..10; order-9 graph set = the catalogue file; mutant without the 6-set test
#      overcounts at order 8;
#  (3) src/prune656.c (geng656, the ge6_5_6 hook): geng656 -u n = data/ge6_5_6 count for n = 4..9; mutant with MINREG 7
#      overcounts at order 8.
set -u
cd "$(dirname "$0")/.." || exit 1
G=$PWD; NA=${NAUTY_SRC:-$HOME/Documents/erdos_82/nauty2_9_1}; N3=${NAUTY:-$HOME/nauty2_9_3}; NAV=${NAUTY_AVX2:-$HOME/builds_nauty2_9_3/avx2}
# NAUTY_SRC: a nauty source tree with geng.c; NAUTY: a nauty 2.9 build (nauty.a); NAUTY_AVX2: the same built with -mavx2
for f in $NA/geng.c $N3/nauty.a $NAV/nauty.a; do [ -f "$f" ] || { echo "SKIP: $f missing"; exit 0; }; done
T=$(mktemp -d "${TMPDIR:-/tmp}/rfph_test_XXXXXX"); trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
ulimit -v 4000000 2> /dev/null
# (1)
gcc -O3 -march=native -I$N3 -o $T/rootfilter src/rootfilter.c $N3/nauty.a 2> $T/b1.err || { echo "FAIL: build rootfilter"; cat $T/b1.err; exit 1; }
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -Isrc -I$NAV -o $T/hyb src/rangeki_hybrid.c $NAV/nauty.a -lm 2> $T/b2.err || { echo "FAIL: build rangeki_hybrid"; cat $T/b2.err; exit 1; }
out=$(HYB=$T/hyb RF=$T/rootfilter bash tests/test_vbv_checks.sh 2>&1); rc=$?
check "(1) test_vbv_checks.sh with src builds: rc 0, no SKIP, 0 failed" "0 0 1" \
  "$rc $(grep -c '^SKIP' <<< "$out") $(grep -c ' 0 failed' <<< "$out")"
# (2), (3)
B="gcc -O3 -march=native -DMAXN=WORDSIZE -DWORDSIZE=32 -I$NA"
O="$NA/gtoolsW.o $NA/nautyW1.o $NA/nautilW1.o $NA/naugraphW1.o $NA/schreierW.o $NA/naurng.o"
$B -DPRUNE=prune646 -o $T/g646 $NA/geng.c src/prune646.c $O 2> $T/b3.err || { echo "FAIL: build geng646"; cat $T/b3.err; exit 1; }
$B -DPRUNE=prune656 -o $T/g656 $NA/geng.c src/prune656.c $O 2> $T/b4.err || { echo "FAIL: build geng656"; cat $T/b4.err; exit 1; }
cnt() { "$1" -u "$2" 2>&1 | grep -o '[0-9]* graphs generated' | cut -d' ' -f1; }
want() { awk -v n=$2 '$2 == n {print $3}' "$1"; }
for n in 4 5 6 7 8 9 10; do check "(2) prune646 order $n" "$(want data/eq6_4_6/eq6_4_6_counts.txt $n)" "$(cnt $T/g646 $n)"; done
$T/g646 -q 9 | $NA/labelg -q | sort > $T/a; $NA/labelg -q < data/eq6_4_6/eq6_4_6_n9.g6 | sort > $T/b
check "(2) prune646 order-9 set = catalogue file" "0" "$(cmp -s $T/a $T/b; echo $?)"
awk '/if \(n < 6\) return 0;/ { print "    return 0;"; next } { print }' src/prune646.c > $T/m646.c
$B -DPRUNE=prune646 -o $T/gm646 $NA/geng.c $T/m646.c $O 2> /dev/null
check "(2) mutant prune646 (no 6-set test) overcounts at order 8" "1" "$([ "$(cnt $T/gm646 8)" -gt "$(cnt $T/g646 8)" ] && echo 1 || echo 0)"
for n in 4 5 6 7 8 9; do check "(3) prune656 order $n" "$(want data/ge6_5_6/ge6_5_6_counts.txt $n)" "$(cnt $T/g656 $n)"; done
sed 's/^#define MINREG 6$/#define MINREG 7/' src/prune656.c > $T/m656.c
$B -DPRUNE=prune656 -o $T/gm656 $NA/geng.c $T/m656.c $O 2> /dev/null
check "(3) mutant prune656 (MINREG 7) overcounts at order 8" "1" "$([ "$(cnt $T/gm656 8)" -gt "$(cnt $T/g656 8)" ] && echo 1 || echo 0)"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
