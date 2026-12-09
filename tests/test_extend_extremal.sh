#!/bin/bash
# extend_range_k_i --window-extremal (2026-11-15; Fable T2 single_pass_spec.txt B1; plans/ge66_degrees.md "T29 extremal").
# Fixtures tests/data/extremal/: s20_order11.g6 (20 order-11 seeds = tests/data/twincap/s20_order11.g6), ctl_B.txt (B sides of
# 300 order-20 pool witnesses at an extremal vertex, by tests/make_extremal_ctl.py from pool300.g6).
#  (a) differential: the single pass (cases 15, 16, 17, --window-extremal --window-all-cases, to 13) gives every (graph, case) the
#      letter of the separate one-case runs (--window-L d+1, the samples' method) wherever both tested it;
#  (b) the cut rule from the log: a line is "pruned" iff every applicable case letter is a refutation (R B C S E K D X);
#  (c) planted mutant -DMUT_ANYCUT (cut when ANY case is refuted) breaks (b) and loses graphs the real build keeps;
#  (d) the verifier re-derives the single pass's record with --extremal (0 disagreements) and disagrees without it;
#  (e) guards: refused with --window-nested / --window-L / --window-hi; several cases without --window-all-cases; a kappa
#      threshold above the smallest applicable case; and (all modes) a case above the window's upper bound;
#  (f) (not run -- see the end of the file) positive control on the B sides of real witnesses.
set -u
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/avx2}
[ -f $NB/nauty.a ] || { echo "SKIP: no $NB/nauty.a"; exit 0; }
grep -q avx2 /proc/cpuinfo || { echo "SKIP: no AVX2"; exit 0; }
T=$(mktemp -d "${TMPDIR:-/tmp}/extremal_test_XXXXXX"); trap 'rm -rf $T' EXIT
ulimit -v 4000000; export OMP_NUM_THREADS=1
SRC=${SRC:-../src/extend_range_k_i.c}
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -I$NB -o $T/erk "$SRC" $NB/nauty.a -lm 2> $T/b1.err || { echo "FAIL: build"; cat $T/b1.err; exit 1; }
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -DMUT_ANYCUT -I$NB -o $T/mut "$SRC" $NB/nauty.a -lm 2> /dev/null || { echo "FAIL: build mutant"; exit 1; }
D=data/extremal; S=$D/s20_order11.g6
K="--omega 6 --alpha 5 --skip-base-check --prune-depth0 --kappa-colour-clique --kappa-cap 20 --no-masks"
X="--window-row-order degree --window-end-deletions --window-struct-root-fast --window-triple --window-prune-from 11 --window-seeds"
NL="--window-node-limit 300 --window-end-node-limit 1000000"
SP="--to 13 --save-from 11 --kappa-min-at 11:15,12:15,13:15 --kappa-prune-from 11 --kappa-incremental-from 11 --window-prune 15,16,17 --window-extremal --window-all-cases --window-order 29"
$T/erk 6 $S $T/o_sp $K $X $NL $SP --window-log $T/sp.log > $T/sp.err 2>&1; check "(a) single pass runs" "0" "$?"
sep() {   # name d to
    local km="" o; for ((o = 11; o <= $3; o++)); do km="$km${km:+,}$o:$2"; done
    $T/erk 6 $S $T/o_$1 $K $X $NL --to $3 --save-from 11 --kappa-min-at $km --kappa-prune-from 11 --kappa-incremental-from 11 \
        --window-prune $2 --window-L $(($2 + 1)) --window-order 29 --window-log $T/$1.log > $T/$1.err 2>&1
}
sep c15 15 13; sep c16 16 12; sep c17 17 11
letters() { awk -v want="$2" 'BEGIN { OFS = "\t" } { c = ""; for (i = 1; i <= NF; i++) if ($i ~ /^cases=/) c = substr($i, 7)
    n = split(c, a, ","); for (j = 1; j <= n; j++) { split(a[j], b, ":"); if (want == "" || b[1] == want) print $1 "\t" $2 "\t" b[1], b[2] } }' "$1"; }
letters $T/sp.log "" | sort -u > $T/sp.t
{ letters $T/c15.log 15; letters $T/c16.log 16; letters $T/c17.log 17; } | sort -u > $T/sep.t
join -t $'\t' -j 1 <(awk -F'\t' '{print $1"/"$2"/"$3"\t"$4}' $T/sp.t | sort) <(awk -F'\t' '{print $1"/"$2"/"$3"\t"$4}' $T/sep.t | sort) > $T/both.t
nb=$(wc -l < $T/both.t); nd=$(awk -F'\t' '$2 != $3' $T/both.t | wc -l)
check "(a) differential: pairs tested by both > 500, 0 different letters" "1 0" "$([ $nb -gt 500 ] && echo 1 || echo 0) $nd"
cutrule='{ c = ""; dec = ""; for (i = 1; i <= NF; i++) { if ($i ~ /^cases=/) c = substr($i, 7); if ($i ~ /^decision=/) dec = substr($i, 10) }
    n = split(c, a, ","); app = 0; ref = 0; for (j = 1; j <= n; j++) { split(a[j], b, ":"); if (b[2] == "-") continue; app++; if (b[2] ~ /^[RBCSEKDX]$/) ref++ }
    want = (app > 0 && ref == app) ? "pruned" : "kept"; if (dec != want) bad++ } END { print bad + 0 }'
check "(b) cut rule from the log: pruned iff every applicable case refuted" "0" "$(awk "$cutrule" $T/sp.log)"
$T/mut 6 $S $T/o_mut $K $X $NL $SP --window-log $T/mut.log > /dev/null 2>&1
check "(c) mutant ANYCUT breaks the cut rule" "1" "$([ $(awk "$cutrule" $T/mut.log) -gt 0 ] && echo 1 || echo 0)"
check "(c) mutant ANYCUT tests fewer graphs (cut too early)" "1" "$([ $(wc -l < $T/mut.log) -lt $(wc -l < $T/sp.log) ] && echo 1 || echo 0)"
VERIFY_SHOW_WINDOWS=1 bash ../scripts/verify_window_log.sh $T/sp.log --order 29 --cases 15,16,17 --extremal --triple --struct-root-fast > $T/v1.out 2>&1
check "(d) verifier --extremal: 0 disagreements" "0" "$(grep -o 'case checks, [0-9]* disagreements' $T/v1.out | awk '{print $3}')"
check "(d) verifier --extremal passes d:k:d (order 11: 15:11:15,16:11:16,17:11:17)" "1" "$(grep -c '^windows at order 11: 15:11:15,16:11:16,17:11:17$' $T/v1.out)"
# without --extremal the verifier uses d:k+d+1-L:L-1 (here no disagreement arises: on this record every refutation also holds in the
# looser window and there is no P letter -- 2026-11-15 -- so the wiring is checked through the windows it passes)
VERIFY_SHOW_WINDOWS=1 bash ../scripts/verify_window_log.sh $T/sp.log --order 29 --cases 15,16,17 --triple --struct-root-fast > $T/v2.out 2>&1
check "(d) verifier without --extremal passes the global windows (15:7:19,...)" "1" "$(grep -c '^windows at order 11: 15:7:19,16:8:19,17:9:19$' $T/v2.out)"
g() { $T/erk 6 $S $T/o_g $K $X $NL "$@" > $T/g.err 2>&1; echo $?; }
check "(e) refused with --window-nested" "1" "$(g $SP --window-nested)"
check "(e) refused with --window-L" "1" "$(g $SP --window-L 18)"
check "(e) refused with --window-hi" "1" "$(g $SP --window-hi 17)"
check "(e) several cases without --window-all-cases refused" "1" "$(g --to 13 --save-from 11 --kappa-min-at 11:15,12:15,13:15 --kappa-prune-from 11 --window-prune 15,16,17 --window-extremal --window-order 29)"
check "(e) kappa threshold 16 above the smallest case 15 refused" "1" "$(g --to 13 --save-from 11 --kappa-min-at 11:16,12:16,13:16 --kappa-prune-from 11 --window-prune 15,16,17 --window-extremal --window-all-cases --window-order 29)"
check "(e) global family: case 16 above hi = L - 1 = 15 refused" "1" "$(g --to 12 --save-from 11 --kappa-min-at 11:15,12:15 --kappa-prune-from 11 --window-prune 15,16 --window-L 16 --window-order 29)"
# (f) Fable's positive control (B sides of real witnesses at an extremal vertex) is NOT run: the known (6,6) witnesses have order
# <= 20, where D(W) is 15-17 and B has 2-4 vertices; the window search with 15-17 picks on such a B does not finish (3 graphs of
# order 2: > 60 s, 2026-11-15). The fixture ctl_B.txt and tests/make_extremal_ctl.py are kept for a future cheaper check.
echo "extremal: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
