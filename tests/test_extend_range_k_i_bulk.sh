#!/bin/bash
# extend_range_k_i's kappa pair table built in bulk (kappa_core.h fill_pairs_bulk, default since 2026-10-11) against
# the per-pair path (--no-bulk-compat), the direct test (--check-compat) and the deployed fleet build (bin/rangekid1_avx2,
# built before the change: an independent reference). The fleet's own options (kappa thresholds and kappa pruning), so
# kappa decides which graphs are written and which subtrees are cut: any pair-table difference changes the output.
# Both classes: B = (5,5) graphs, target (5,6); A = complemented (4,6) graphs, target (6,5) (the mirrored side).
# Builds private copies from the source (single-threaded as the fleet's rangekid1, and OpenMP with 4 threads: the
# pair-table switches are thread-local), so binaries in use are never touched. About 8 minutes on a 2020s desktop core.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
DATA=../data
SRC=${SRC:-../src/extend_range_k_i.c}   # SRC=<other copy> points the test at a modified source
T=$(mktemp -d "${TMPDIR:-/tmp}/rk_bulk_test_XXXXXX")
trap 'rm -rf $T' EXIT
NA=$HOME/builds_nauty2_9_3/avx2; NT=$HOME/builds_nauty2_9_3/skylake_threads
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -I$NA -I$(dirname $SRC) -I../src -o $T/rk "$SRC" $NA/nauty.a -lm
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -I$NT -I$(dirname $SRC) -I../src -o $T/rk_omp "$SRC" $NT/nauty.a -lm
OLD=../bin/rangekid1_avx2
TO="timeout ${TEST_TIMEOUT:-600}"
# run <binary> <tag> [flags]: the fleet's options on $T/seeds.g6 (omega/alpha/thresholds from $W $A $KMIN), output $T/<tag>.g6
run() { local b=$1 tag=$2; shift 2
    $TO $b 6 $T/seeds.g6 $T/$tag --omega $W --alpha $A --to $TO_N --save-from 12 --skip-base-check --prune-depth0 \
        --kappa-min-at $KMIN --kappa-prune-from 12 "$@" > $T/$tag.err 2>&1; echo $?; }
body() { grep -vE '^(COUNT|DONE) ' $T/$1.g6 | sort | md5sum; }      # graph lines with kappa fields, and STATS lines

for class in B A; do
    if [ $class = B ]; then   # late in the fleet's input, where its remaining work is
        cp data/catalogue_samples/ge6_5_5_n11_tail3M_every100k.g6 $T/seeds.g6   # = tail -n 3000000 of the order-11 catalogue, every 100,000th
        W=5; A=5; TO_N=14; KMIN=12:6,13:5,14:4
    else
        cp data/catalogue_samples/ge6_4_6_n11_every5M.g6 $T/s46.g6; ${NAUTY_DIR:-$HOME/nauty2_9_3}/complg -q < $T/s46.g6 > $T/seeds.g6
        W=6; A=4; TO_N=12; KMIN=12:5   # A subtrees are large (2 seeds: ~60 MB at order 13): order 12 only
    fi
    ns=$(wc -l < $T/seeds.g6)
    rc=$(run $T/rk ${class}_bulk); rc2=$(run $T/rk ${class}_pair --no-bulk-compat)
    check "[$class, $ns seeds] both pair-table paths finish" "0 0" "$rc $rc2"
    nk=$(grep -c 'kappa=' $T/${class}_bulk.g6 || true)
    hist=$(grep -E '^STATS' $T/${class}_bulk.g6 | head -1)
    echo "    $class: $nk graph lines written; $(grep -o 'kappa time [0-9.]*s' $T/${class}_bulk.err) bulk, $(grep -o 'kappa time [0-9.]*s' $T/${class}_pair.err) per pair"
    check "[$class] not vacuous: graphs with kappa written" yes "$([ $nk -gt 0 ] && echo yes)"
    check "[$class] bulk = per pair (graph lines, kappa/self_compatible/maxmu, STATS)" "$(body ${class}_pair)" "$(body ${class}_bulk)"
    if [ -x $OLD ]; then
        rc=$(run $OLD ${class}_old)
        check "[$class] bulk = the deployed pre-change build ($OLD)" "0 $(body ${class}_old)" "$rc $(body ${class}_bulk)"
    fi
    rc=$(run $T/rk_omp ${class}_omp --depth0 --threads 4)
    check "[$class] OpenMP build, 4 threads, bulk = single-threaded bulk" "0 $(body ${class}_bulk)" "$rc $(body ${class}_omp)"
    if [ $class = B ]; then   # A's long row lists make the direct test take > 10 min even for 1 seed; mirrored A is
                              # --check-compat'ed in test_pool_filter.sh (same fill_pairs_bulk)
        head -n 2 $T/seeds.g6 > $T/full && cp $T/seeds.g6 $T/seeds_all.g6 && mv $T/full $T/seeds.g6
        rc=$(run $T/rk ${class}_chk --check-compat)
        check "[$class] --check-compat (every bulk pair vs the direct test, 2 seeds): no mismatch" "0 0" \
            "$rc $(grep -c mismatch $T/${class}_chk.err || true)"
        mv $T/seeds_all.g6 $T/seeds.g6
    fi
done
echo "extend_range_k_i_bulk: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
