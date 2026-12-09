#!/bin/bash
# Regression tests for the depth-0 / kappa options of gluing/src/extend_range_k_i.c:
#   --depth0, --prune-depth0, --kappa-min, --kappa-min-at, --kappa-prune-from (and their STATS lines).
# Builds a private copy from the source (OpenMP + threaded nauty, as bin/extend_range_k_i_omp), so binaries in use are
# never touched. Independent references: masks from glue --depth0-list, kappa from pool_filter (both from bin/, which
# have their own tests). Uses seeds from ../data. About 11 minutes on a 2020s desktop core (mostly the A-class generation to order 13).
set -e
cd "$(dirname "$0")"
export LC_ALL=C   # byte-order sorting: locale collation ignores punctuation and breaks line comparisons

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

DATA=../data
NT=$HOME/builds_nauty2_9_3/skylake_threads
T=$(mktemp -d "${TMPDIR:-/tmp}/rk_depth0_test_XXXXXX")
trap 'rm -rf $T' EXIT
TO="timeout ${TEST_TIMEOUT:-300}"
SRC=${SRC:-../src/extend_range_k_i.c}   # SRC=<other copy> points the test at a modified source
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -o $T/rk "$SRC" -I../src -I$NT $NT/nauty.a -lm
GLUE=../bin/glue
PF=../bin/pool_filter
GP="--b-only-pruning --case2-pruning --precompute-masks --depth0-list"

# rk <tag> <seeds> <omega> <alpha> <to> <save_from> [flags...]: run, keep $T/<tag>.g6
rk() { local tag=$1 in=$2 w=$3 a=$4 to=$5 sf=$6; shift 6
       $TO $T/rk 6 $in $T/$tag --omega $w --alpha $a --to $to --save-from $sf --skip-base-check "$@" > $T/$tag.err 2>&1; }
lines() { grep -E '^[0-9]+ ' $T/$1.g6 | sort; }                       # graph lines only
masks_of() { sed -E 's/^[0-9]+ (\S+) .*masks=(\S*).*/\1 \2/' | tr ',' ' ' | sed 's/ *$//'; }   # "<g6> m1 m2 ..."
sortmasks() { python3 -c 'import sys
for l in sys.stdin:
    f = l.split(); print(" ".join([f[0]] + [str(x) for x in sorted(int(m) for m in f[1:])]))' | sort; }   # (mawk has no asort)
# same <cmd-output-a> <cmd-output-b>: "same" only if equal AND non-empty (an empty comparison must not pass)
same() { cat "$1" > $T/same_a; cat "$2" > $T/same_b   # copy first: [ -s ] cannot measure a <(...) pipe
          if [ ! -s $T/same_a ]; then echo EMPTY; elif cmp -s $T/same_a $T/same_b; then echo same; else echo DIFFERENT; fi; }
stat() { awk -v n=$2 -v k=$3 '$1=="STATS" && $2==n && $3==k {print $4}' $T/$1.g6; }

for class in B A; do
    if [ $class = B ]; then   # (5,5) graphs, B role, target (5,6) -- the ge6_5_5 side
        cp data/catalogue_samples/ge6_5_5_n11_every2M.g6 $T/seeds.g6; W=5; A=5; GW="--omega 5 --alpha 6"; KTO=13; SAMP=20
    else                      # complemented (4,6) graphs = (6,4), target (6,5) -- the ge6_4_6 A side (order-13 fleet run)
        cp data/catalogue_samples/ge6_4_6_n11_every5M.g6 $T/s46.g6; ${NAUTY_DIR:-$HOME/nauty2_9_3}/complg -q < $T/s46.g6 > $T/seeds.g6; W=6; A=4; GW="--omega 6 --alpha 5"; KTO=12; SAMP=200   # A seeds' subtrees are large (~93k at 13): kappa checks at 12
    fi
    ns=$(wc -l < $T/seeds.g6)

    # 1. --depth0 does not change which graphs are generated; STATS agree with the lines
    rk plain $T/seeds.g6 $W $A 13 12
    rk d0 $T/seeds.g6 $W $A 13 12 --depth0 --threads 1
    check "[$class, $ns seeds] --depth0 generates the same graphs" same \
        "$(same <(lines plain | cut -d' ' -f1,2 | sort) <(lines d0 | cut -d' ' -f1,2 | sort))"
    for n in 12 13; do
        check "[$class] STATS $n depth0_checked = graphs of size $n" "$(lines d0 | grep -c "^$n ")" "$(stat d0 $n depth0_checked)"
        check "[$class] STATS $n depth0_mask = graphs with a mask" "$(lines d0 | grep "^$n " | grep -vc 'masks= *$' || true)" "$(stat d0 $n depth0_mask)"
    done

    # 2. masks (relabelled to the printed g6) == glue --depth0-list on the same g6, on a spread sample
    for n in 12 13; do   # glue takes one size per pool file
        lines d0 | grep "^$n " | awk -v s=$SAMP 'NR % s == 1' > $T/samp.lines
        cut -d' ' -f2 $T/samp.lines > $T/samp.g6
        $TO $GLUE 6 $GW ../data/K1/K1.g6 $T/samp.g6 $T/gl.txt $GP > /dev/null 2>&1 || echo "glue failed" >> $T/gl.txt
        check "[$class] size $n masks == glue --depth0-list ($(wc -l < $T/samp.g6) graphs)" same \
            "$(same <(masks_of < $T/samp.lines | awk 'NF>1' | sortmasks) <(grep -vE '^(COUNT|DONE)' $T/gl.txt | sortmasks))"
    done

    # 3. --prune-depth0: exactly the graphs that have a mask (the property is hereditary)
    rk pd $T/seeds.g6 $W $A 13 12 --prune-depth0 --threads 1
    check "[$class] --prune-depth0 output == the --depth0 lines with a mask" same \
        "$(same <(lines pd) <(lines d0 | grep -v 'masks= *$'))"

    # 4. kappa at size $KTO == pool_filter on the same masks; written lines and histogram
    rk k1 $T/seeds.g6 $W $A $KTO $KTO --kappa-min-at $KTO:1 --threads 1
    lines k1 | masks_of > $T/k1.m
    $TO $PF --kappa $GW --node-limit 50000000 < $T/k1.m > $T/k1.pf
    check "[$class] kappa (generator) == pool_filter kappa ($(wc -l < $T/k1.m) graphs)" same \
        "$(same <(lines k1 | sed -E 's/^[0-9]+ (\S+) kappa=(\S+) .*/\1 \2/' | sort) <(sed -E 's/^(\S+) .*kappa=(\S+) .*/\1 \2/' $T/k1.pf | sort))"
    check "[$class] --kappa-min-at $KTO:1 writes every graph with a mask" "$(lines d0 | grep "^$KTO " | grep -vc 'masks= *$')" "$(lines k1 | wc -l | tr -d ' ')"

    # 4b. --no-masks: identical lines except "masks=m1,..." -> "nmasks=<count>"
    rk k1n $T/seeds.g6 $W $A $KTO $KTO --kappa-min-at $KTO:1 --threads 1 --no-masks
    check "[$class] --no-masks == mask lines with the list replaced by its count" same \
        "$(same <(lines k1n) <(lines k1 | awk '{n = 0; for (i = 1; i <= NF; i++) if ($i ~ /^masks=/) { m = substr($i, 7); n = (m == "") ? 0 : split(m, x, ","); $i = "nmasks=" n } print}' | sort))"

    # 5. pruning on kappa: output is a subset of the unpruned kappa >= T lines (sound: hereditary property P_T)
    rk k3 $T/seeds.g6 $W $A $KTO $KTO --kappa-min-at $KTO:3 --threads 1
    rk k3p $T/seeds.g6 $W $A $KTO $KTO --kappa-min-at $KTO:3 --kappa-prune-from $((KTO - 1)) --prune-depth0 --threads 1
    check "[$class] --kappa-min-at $KTO:3 writes exactly the kappa >= 3 graphs" same \
        "$(same <(lines k3) <(lines k1 | awk '{split($3,a,"="); if (a[2]+0 >= 3) print}'))"
    check "[$class] --kappa-prune-from: pruned output is a subset of unpruned" 0 "$(comm -13 <(lines k3) <(lines k3p) | wc -l)"
    # pruning only at the last size (nothing below it to cut) must change nothing -- catches a wrong prune comparison,
    # which the subset check cannot (over-pruning still gives a subset)
    rk k3l $T/seeds.g6 $W $A $KTO $KTO --kappa-min-at $KTO:3 --kappa-prune-from $KTO --threads 1
    check "[$class] --kappa-prune-from $KTO (last size only) == no pruning" same "$(same <(lines k3l) <(lines k3))"

    # 6. threads: 4 threads == 1 thread
    rk k1t $T/seeds.g6 $W $A $KTO $KTO --kappa-min-at $KTO:1 --threads 4
    check "[$class] 4 threads == 1 thread (kappa run)" same "$(same <(lines k1) <(lines k1t))"
done

echo "extend_range_k_i depth0/kappa: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
