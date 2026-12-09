#!/bin/bash
# glue_mac depth-0 rows built along the vertex order (rows_incremental, 2026-10-16) against the old 2^nb loop
# (--rows-brute) and against the independent glue --depth0-list, on real samples:
#   (5,6) target, ge6_5_5 orders 8-11 and the N = 19 B12/B13 pools (the N = 19/20 B side); (6,5) target, complemented ge6_5_6 orders 9-12 (mirrored
#   cases); (6,6) target, complemented ge6_5_6 orders 10-12 (the (6,6) D = 7/8 window passes); (5,5) target, ge6_4_5
#   order 10; and a small target (--omega 3 --alpha 3) where many graphs have no row at all.
# Then whole glue runs (--compute-rows) give byte-identical stdout and identical per-B stats with and without
# --rows-brute (a delta = 7 sample with its parent cover, a mirrored D12 sample), and the worker form agrees too.
# SRC=<other glue_mac.c> tests another copy (mutants). About 2 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
SRC=${SRC:-../src/glue_mac.c}; N=${NAUTY_DIR:-$HOME/nauty2_9_3}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/gm_rows_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/kappa_core.h $T/ 2>/dev/null || true
gcc -O3 -march=x86-64-v2 -I../src -o $T/gm "$SRC"
TO="timeout ${TEST_TIMEOUT:-600}"
GLUE=../bin/glue; GP="--b-only-pruning --case2-pruning --precompute-masks --depth0-list"
# rows <tag> <omega> <alpha> <file>: incremental and brute lists, and their comparison
ok=0; tot=0; nrows=0; empty=0
rows() { local tag=$1 w=$2 a=$3 f=$4; tot=$((tot+1))
    $TO $T/gm --omega $w --alpha $a --list-rows $f > $T/$tag.inc 2>/dev/null
    $TO $T/gm --omega $w --alpha $a --list-rows --rows-brute $f > $T/$tag.bru 2>/dev/null
    [ -s $T/$tag.bru ] && cmp -s $T/$tag.inc $T/$tag.bru && ok=$((ok+1))
    nrows=$((nrows + $(awk '{s+=NF-1} END{print s+0}' $T/$tag.bru)))
    empty=$((empty + $(wc -l < $f) - $(wc -l < $T/$tag.bru))); }
samp() { local fx=data/catalogue_samples/$(basename "${1%.g6}")_samp300.g6   # order 11: the same sample, cut once
    if [ -s "$fx" ]; then cat "$fx"; else awk -v k=$(( $(wc -l < $1) / 300 + 1 )) 'NR % k == 1' $1 | cut -d' ' -f1 | head -300; fi; }   # ~300 spread lines
P=../runs/n19_glue_inputs
for o in 8 9 10 11; do samp $DATA/ge6_5_5/ge6_5_5_n$o.g6 > $T/b$o.g6; rows b$o 5 6 $T/b$o.g6; done
# order-12/13 B pools (runs/n19_glue_inputs): fixtures = samp of their first 3,000,000 lines (2026-12-07)
for x in "12 d6_B12" "13 d5_B13"; do set -- $x; fx=data/catalogue_samples/$2_pool_head3M_samp300.g6
    if [ -s $P/$2_pool.g6 ]; then head -3000000 $P/$2_pool.g6 > $T/p$1; samp $T/p$1 > $T/b$1.g6; else cp $fx $T/b$1.g6; fi
    rows b$1 5 6 $T/b$1.g6; done
for o in 9 10 11; do samp $DATA/ge6_5_6/ge6_5_6_n$o.g6 | $N/complg -q > $T/c$o.g6; rows m$o 6 5 $T/c$o.g6; rows s$o 6 6 $T/c$o.g6; done
samp $DATA/ge6_4_5/ge6_4_5_n10.g6 > $T/f10.g6; rows f10 5 5 $T/f10.g6
head -300 $T/b8.g6 > $T/small.g6; rows small 3 3 $T/small.g6
check "--list-rows: incremental = --rows-brute, byte for byte ($tot sample files, $nrows rows)" "$tot/$tot" "$ok/$tot"
check "not vacuous: many rows, and some graphs with no row (the 3,3 target)" "yes yes" \
    "$([ $nrows -gt 50000 ] && echo yes) $([ $(wc -l < $T/small.g6) -gt $(wc -l < $T/small.bru) ] && echo yes)"
# independent: glue --depth0-list (masks sorted per line; graphs with no row are absent from both)
sortm() { python3 -c 'import sys
for l in sys.stdin:
    f = l.split(); print(" ".join([f[0]] + [str(x) for x in sorted(int(m) for m in f[1:])]))' | sort; }
gok=0; gtot=0
for spec in "b11 5 6 b11" "b12 5 6 b12" "s11 6 6 c11" "m10 6 5 c10"; do set -- $spec; gtot=$((gtot+1))
    $TO $GLUE 6 --omega $2 --alpha $3 $DATA/K1/K1.g6 $T/$4.g6 $T/gl_$1.txt $GP > /dev/null 2>&1 || true
    cmp -s <(grep -vE '^(COUNT|DONE)' $T/gl_$1.txt | awk 'NF > 1' | sortm) <(sortm < $T/$1.inc) && [ -s $T/$1.inc ] && gok=$((gok+1)); done
check "incremental rows = glue --depth0-list (independent code) on 4 samples at (5,6), (6,6), (6,5)" "$gtot/$gtot" "$gok/$gtot"
# whole runs: identical output and per-B stats
if [ -s $P/d7_cover.txt ]; then
    sed -n '1000001,1000012p' $P/d7_B11_pool.g6 > $T/d7.g6
    $TO $T/gm --omega 5 --alpha 6 --lo 7 --hi 10 --compute-rows --parents $P/d7_cover.txt $DATA/ge6_4_6/ge6_4_6_n7.g6 $T/d7.g6 > $T/d7i.out 2> $T/d7i.err
    $TO $T/gm --omega 5 --alpha 6 --lo 7 --hi 10 --compute-rows --rows-brute --parents $P/d7_cover.txt $DATA/ge6_4_6/ge6_4_6_n7.g6 $T/d7.g6 > $T/d7b.out 2> $T/d7b.err
    st() { grep '^B ' $1 | sed -E 's/ (compat|search)_s=[0-9.]+//g'; }
    check "delta = 7 sample (12 B x 620 A7, cover): stdout and per-B stats (masks, nodes, parents) identical" "same same 12" \
        "$(cmp -s $T/d7i.out $T/d7b.out && echo same) $(cmp -s <(st $T/d7i.err) <(st $T/d7b.err) && echo same) $(grep -c '^B ' $T/d7i.err)"
    sed -n '3000001,3000012p' $P/D12_A12c_pool.g6 > $T/D12.g6
    $TO $T/gm --omega 6 --alpha 5 --lo 6 --hi 12 --compute-rows $P/D12_B6_complements.g6 $T/D12.g6 > $T/D12i.out 2> $T/D12i.err
    $TO $T/gm --omega 6 --alpha 5 --lo 6 --hi 12 --compute-rows --rows-brute $P/D12_B6_complements.g6 $T/D12.g6 > $T/D12b.out 2> $T/D12b.err
    check "mirrored D12 sample (12 B x 138 A): stdout and per-B stats identical" "same same" \
        "$(cmp -s $T/D12i.out $T/D12b.out && echo same) $(cmp -s <(st $T/D12i.err) <(st $T/D12b.err) && echo same)"
    $TO $T/gm 6 $T/D12.g6 $T/wk --a-pool $P/D12_B6_complements.g6 --omega 6 --alpha 5 --lo 6 --hi 12 --compute-rows 2> /dev/null
    check "worker form (k = 6) writes the same output as the direct run" same "$(cmp -s $T/wk.g6 $T/D12i.out && echo same)"
fi
echo "glue_mac rows: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
