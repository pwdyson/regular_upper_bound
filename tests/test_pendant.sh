#!/bin/bash
# test_pendant.sh (2026-11-29, D13) -- src/pendant.c against runs/d13_sizing_20261128/pendant.py (the sizing reference):
#  1 pendant.py --test passes;  2 on 2,000 order-17 H (one-vertex extensions by rangeki of the first 120 spread order-16
#  ge6_5_5 graphs of the sizing sample) the two outputs are byte-identical, and "<order> <g6>" input lines give the same;
#  3 on P2 ("A_") the output is the two paths of order 3;  4 a malformed line exits 1;  5 the pipeline
#  pendant | check_clean on those H gives the same clean set as pendant.py | check_clean (sizing route).
# Builds its own copy in tests/t_pendant_<ts>/. Prints PASS / FAIL lines and a summary.
set -u -o pipefail; export LC_ALL=C
cd "$(dirname "$0")/.." || exit 1; G=$PWD; T=$G/tests/t_pendant_$(date +%Y%m%d_%H%M%S); mkdir -p $T
P=0; F=0; ok() { echo "PASS: $*"; P=$((P + 1)); }; no() { echo "FAIL: $*"; F=$((F + 1)); }
# (2026-12-07) fixtures from runs/d13_sizing_20261128 (pendant.py and the first lines of its out_20261128_021442/b.g6, clean.g6)
PY=$G/tests/pendant_ref.py; S=$G/tests/data/pendant/b_head120.g6; CL=$G/tests/data/pendant/clean_head300.g6
cc -O3 -Wall -o $T/pendant src/pendant.c 2> $T/build.err || { no "build"; cat $T/build.err; exit 1; }
python3 -I $PY --test > /dev/null && ok "1 pendant.py self-test" || no "1 pendant.py self-test"
head -120 $S > $T/b.g6
( cd $T && $G/bin/rangeki_avx2 6 b.g6 h --to 17 --omega 5 --alpha 6 --skip-canonical-parent --no-min-degree-filter --threads 1 > /dev/null 2>&1 )
awk '$1 == 17 {print $2}' $T/h.g6 | head -2000 > $T/h17.g6; awk '$1 == 17' $T/h.g6 | head -2000 > $T/h17f.g6
[ "$(grep -c . $T/h17.g6)" = 2000 ] || no "2 setup: want 2,000 H, got $(grep -c . $T/h17.g6)"
$T/pendant < $T/h17.g6 > $T/c.g6 2> $T/c.err; python3 -I $PY < $T/h17.g6 > $T/py.g6
cmp -s $T/c.g6 $T/py.g6 && [ "$(grep -c . $T/c.g6)" = 34000 ] && ok "2 C = python on 2,000 H (34,000 lines)" || no "2 C differs from python"
$T/pendant < $T/h17f.g6 2> /dev/null | cmp -s - $T/c.g6 && ok "2b '<order> <g6>' input lines" || no "2b two-field input"
r=$(echo A_ | $T/pendant 2> /dev/null | tr '\n' ' '); [ "$r" = "Bo Bg " ] && ok "3 P2 -> Bo (01, 02) Bg (01, 12)" || no "3 P2 gave '$r'"
echo 'A_x' | $T/pendant > /dev/null 2>&1; [ $? = 1 ] && ok "4 malformed line exits 1" || no "4 malformed line"
# 5: H that do have clean pendant extensions: the sizing run's first 300 clean graphs minus their pendant vertex 17
head -300 $CL | python3 -I scripts/g6_deletions.py | awk '$3 == 17 {print $1}' > $T/h5.g6
$T/pendant < $T/h5.g6 2> /dev/null > $T/c5.g6; python3 -I $PY < $T/h5.g6 > $T/py5.g6
$G/bin/check_clean $T/c5.g6 --k 6 --omega 5 --alpha 6 --threads 1 2> /dev/null | sort -u > $T/cc_c.g6
$G/bin/check_clean $T/py5.g6 --k 6 --omega 5 --alpha 6 --threads 1 2> /dev/null | sort -u > $T/cc_py.g6
n5=$(grep -c . $T/cc_c.g6)
cmp -s $T/cc_c.g6 $T/cc_py.g6 && [ "$n5" -ge 300 ] && ok "5 clean sets equal on 300 seeded H ($n5 clean, >= 300)" || no "5 clean sets differ or too few ($n5)"
echo "$P passed, $F failed ($T)"; [ $F = 0 ]
