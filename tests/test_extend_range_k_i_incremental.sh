#!/bin/bash
# extend_range_k_i --kappa-incremental-from L (2026-10-15): kappa pair tables kept per size and built incrementally from
# the parent's, plus the parent-table pre-filter. The graphs written must equal a plain run's; --check-incremental builds
# every incremental table in full too and exits 3 on a difference. Two classes: C = (6,6) neighbourhood pools (the
# complements of four ge6_5_6 order-11 graphs, --omega 6 --alpha 5, kappa >= 6 at orders 13, 14, pruning from 13); B =
# (5,5) graphs to order 14 at the N = 19 thresholds (as test_extend_range_k_i_bulk). L = 11, 12, 13; an OpenMP build
# with 4 threads; --check-d0 (the depth-0 rows' incremental tests against the full ones). Not vacuous: incremental tables and pre-filtered graphs both occur. SRC=<other extend_range_k_i.c>
# (with its kappa_core.h beside it) tests another copy (mutants). About 3 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
DATA=../data; SRC=${SRC:-../src/extend_range_k_i.c}
NA=$HOME/builds_nauty2_9_3/avx2; NT=$HOME/builds_nauty2_9_3/skylake_threads
T=$(mktemp -d "${TMPDIR:-/tmp}/rk_inc_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -I$NA -I$(dirname $SRC) -I../src -o $T/rk "$SRC" $NA/nauty.a -lm
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -I$NT -I$(dirname $SRC) -I../src -o $T/rk_omp "$SRC" $NT/nauty.a -lm
TO="timeout ${TEST_TIMEOUT:-900}"
# run <binary> <tag> [flags]: prints the exit code; output $T/<tag>.g6, stderr $T/<tag>.err
run() { local b=$1 tag=$2; shift 2; local rc=0
    OMP_NUM_THREADS=${THREADS:-1} $TO $T/$b 6 $T/seeds.g6 $T/$tag --omega $W --alpha $A --to 14 --save-from $SF \
        --skip-base-check --prune-depth0 --kappa-min-at $KMIN --kappa-prune-from $KPF --kappa-cap 11 --no-masks "$@" > $T/$tag.err 2>&1 || rc=$?
    echo $rc; }
graphs() { grep -E '^[0-9]+ ' $T/$1.g6 | sort | md5sum | cut -c1-32; }
hist_sum() { grep '^STATS [0-9]* kappa [0-9]' $T/$1.g6 | awk '{s += $5} END {print s + 0}'; }   # STATS n kappa K count
pref_sum() { grep '^STATS [0-9]* kappa_prefiltered ' $T/$1.g6 | awk '{s += $4} END {print s + 0}'; }
incr() { grep -oE 'tables: [0-9]+ incremental' $T/$1.err | awk '{s += $2} END {print s + 0}'; }
for class in C B; do
    if [ $class = C ]; then
        # four order-11 roots of the 2026-10-15 sample tree with small subtrees (~3 s in all; some roots take minutes)
        sed -n '100p;200p;250p;400p' data/ge6_5_6_samples/ge6_5_6_n11_sampletree_roots_20261015.g6 > $T/s.g6
        ~/nauty2_9_3/complg -q < $T/s.g6 > $T/seeds.g6
        W=6; A=5; SF=13; KMIN=13:6,14:6; KPF=13
    else
        awk 'NR % 3 == 1' data/catalogue_samples/ge6_5_5_n11_tail3M_every100k.g6 > $T/seeds.g6   # = tail -n 3000000 of the order-11 catalogue, every 300,000th
        W=5; A=5; SF=12; KMIN=12:6,13:5,14:4; KPF=12
    fi
    ns=$(wc -l < $T/seeds.g6)
    check "[$class, $ns seeds] plain run" 0 "$(run rk ${class}_plain)"
    ref=$(graphs ${class}_plain)
    check "[$class] not vacuous: graphs written" yes "$([ $(grep -cE '^[0-9]+ ' $T/${class}_plain.g6) -gt 20 ] && echo yes)"
    for L in 11 12 13; do
        check "[$class] --kappa-incremental-from $L --check-incremental: exit 0, same graphs" "0 $ref" \
            "$(run rk ${class}_L$L --kappa-incremental-from $L --check-incremental) $(graphs ${class}_L$L)"
    done
    check "[$class] not vacuous (L = 11): incremental tables and pre-filtered graphs" "yes yes" \
        "$([ $(incr ${class}_L11) -gt 0 ] && echo yes) $([ $(pref_sum ${class}_L11) -gt 0 ] && echo yes)"
    check "[$class] kappa histogram + pre-filtered = plain run's histogram total" "$(hist_sum ${class}_plain)" \
        "$(( $(hist_sum ${class}_L11) + $(pref_sum ${class}_L11) ))"
    check "[$class] OpenMP, 4 threads, L = 12: same graphs" "0 $ref" "$(THREADS=4 run rk_omp ${class}_omp --kappa-incremental-from 12) $(graphs ${class}_omp)"
    # depth-0 rows built incrementally (2026-10-15): --check-d0 runs the full (b)/(c) tests on every candidate too
    check "[$class] --check-d0 (incremental depth-0 tests = full ones on every candidate): exit 0, same graphs" "0 $ref" \
        "$(run rk ${class}_d0 --check-d0) $(graphs ${class}_d0)"
done
echo "extend_range_k_i incremental: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
