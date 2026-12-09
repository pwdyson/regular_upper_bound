#!/bin/bash
# test_glue_sse42.sh (2026-12-03) -- bin/glue_sse42 (glue.c on nauty's SSE4.2 build) for the sse42 fleet hosts.
# 1. no AVX instruction in the binary (objdump: no ymm / zmm register);
# 2. the D7 step (scripts/kappa_d0_step.sh, launch.sh's glue and pool_filter args) on tests/data/d7_kappa (402 order-13
#    complements from runs/slices_20261130/d7: its first 300 + every kappa' >= 5 one, kappa' 1..9) gives every kappa' as the
#    slice did, with glue_sse42 and with the avx2 glue, and the two builds' per-graph lines are identical.
# Usage: bash tests/test_glue_sse42.sh [--keep]
set -u -o pipefail; export LC_ALL=C
G=$(cd "$(dirname "$0")/.." && pwd); cd "$G" || exit 1
make -s bin/glue bin/glue_sse42 bin/pool_filter > /dev/null || { echo "FAIL: build"; exit 1; }
T=$(mktemp -d); [ "${1:-}" = --keep ] && echo "kept: $T" || trap 'rm -rf "$T"' EXIT
pass=0; fail=0; ok() { echo "PASS: $*"; pass=$((pass + 1)); }; bad() { echo "FAIL: $*"; fail=$((fail + 1)); }
n=$(objdump -d bin/glue_sse42 | grep -cE '%[yz]mm'); [ "$n" = 0 ] && ok "no ymm/zmm in glue_sse42" || bad "glue_sse42 has $n ymm/zmm instructions"
n=$(objdump -d bin/glue | grep -cE '%ymm'); [ "$n" -gt 0 ] && ok "control: the avx2 glue has ymm ($n)" || bad "control: avx2 glue has no ymm"
D0="--omega 6 --alpha 5 --b-only-pruning --case2-pruning --precompute-masks"
PF="--kappa --mu-cap 14 --omega 6 --alpha 5 --node-limit 50000000 --report-min 1"
F=tests/data/d7_kappa; N=$(awk 'END { print NR }' $F/sc.g6); [ "$N" = 402 ] || bad "fixture has $N graphs"
awk '{ for (i = 2; i <= NF; i++) if ($i ~ /^kappa=/) print $1, $i }' $F/kappa.txt | sort > $T/want.txt
for b in glue glue_sse42; do
    d=$T/$b; mkdir -p $d/dep; cp scripts/kappa_d0_step.sh bin/pool_filter data/K1/K1.g6 $d/dep/; cp bin/$b $d/dep/glue
    ( cd $d && bash dep/kappa_d0_step.sh 6 $G/$F/sc.g6 out $D0 --a-pool $d/dep/K1.g6 --depth0-list --pf $PF > step.err 2>&1 ) \
        || { bad "$b: step failed ($(head -2 $d/step.err))"; continue; }
    grep -q '^DONE ' $d/out.g6 || { bad "$b: no DONE line"; continue; }
    awk '{ for (i = 2; i <= NF; i++) if ($i ~ /^kappa=/) print $1, $i }' $d/out.g6 | sort > $d/got.txt
    c=$(awk 'END { print NR }' $d/got.txt)
    cmp -s $d/got.txt $T/want.txt && ok "$b: all $c kappa' = the slice's" || bad "$b: kappa' differs from the slice ($c lines)"
    grep -v -E '^(DONE|COUNT|HIST|#)' $d/out.g6 | sort > $d/lines.txt
done
cmp -s $T/glue/lines.txt $T/glue_sse42/lines.txt && ok "avx2 and sse42 per-graph lines identical ($(awk 'END { print NR }' $T/glue/lines.txt))" \
    || bad "avx2 and sse42 per-graph lines differ"
echo "test_glue_sse42: $pass passed, $fail failed"; [ $fail = 0 ]
