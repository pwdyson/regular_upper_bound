#!/bin/bash
# extend_range_k_i S5 hardening (2026-11-17; Fable T29-combo runs/fable_t29_combo_20261116_151043/spec.txt S5; the T29 pass uses
# --window-L 18 --window-nested with cases 14,16 at N = 29). Fixtures: tests/data/l18/s18_order11.g6 (18 order-11 seeds from the
# T29 S1 record runs/t29_s1_20261116_160806/c0/c0.cases: 8 kept 14:U, 8 pruned 14:R, 2 kept 14:P -- ~5 s), and 2 seeds of
# tests/data/extremal/s20_order11.g6 for the quick guard runs.
#  (a) S5a kappa guard in the global family: a --kappa-min-at threshold above the smallest case applicable at that order is refused
#      (11:15 with cases 14,16 -- T30's thresholds copied to the T29 pass; and 11:16 with cases 15,16 at L 20); 11:14 is accepted.
#      (The old code accepted these silently: this part fails on it.)
#  (b) S5b case-table family: a text table without --window-case-table-family is refused; L=18 table -> L=20 run refused (tighter
#      -> looser); L=20 table -> L=18 run accepted; hi below the run's refused; extremal table -> global run refused; global table
#      -> extremal run accepted unless a case exceeds the table's hi; --window-case-table-save writes WTBIN02 with the family and a
#      later run needs no option; a WTBIN02 L=18 snapshot -> L=20 run refused; an option contradicting the header refused; a WTBIN01
#      snapshot (no family) refused without the option and accepted with it.
#  (c) S5c regression: the T29 options (--window-L 18 --window-nested, cases 14,16, N 29, to 14) on the fixture: the verifier with
#      --L 18 re-derives the record with 0 disagreements and passes the L = 18 windows (order 11: 14:8:17,16:10:17); the nested cut
#      rule holds on the record (a line is pruned iff case 14 -- the smallest, applicable to order 14 -- is refuted).
set -u
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/avx2}
[ -f $NB/nauty.a ] || { echo "SKIP: no $NB/nauty.a"; exit 0; }
grep -q avx2 /proc/cpuinfo || { echo "SKIP: no AVX2"; exit 0; }
T=$(mktemp -d "${TMPDIR:-/tmp}/l18_guards_XXXXXX"); trap 'rm -rf $T' EXIT
ulimit -v 4000000; export OMP_NUM_THREADS=1
SRC=${SRC:-../src/extend_range_k_i.c}
gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -I$NB -o $T/erk "$SRC" $NB/nauty.a -lm 2> $T/b.err || { echo "FAIL: build"; cat $T/b.err; exit 1; }
S=data/l18/s18_order11.g6; head -2 data/extremal/s20_order11.g6 > $T/s2.g6
K="--omega 6 --alpha 5 --skip-base-check --prune-depth0 --kappa-colour-clique --kappa-cap 20 --no-masks"
X="--window-row-order degree --window-end-deletions --window-struct-root-fast --window-triple --window-prune-from 11 --window-seeds"
NL="--window-node-limit 100000 --window-end-node-limit 1000000"
P29="--to 14 --save-from 11 --kappa-min-at 11:14,12:14,13:14,14:14 --kappa-prune-from 11 --kappa-incremental-from 11 --window-prune 14,16 --window-L 18 --window-nested --window-all-cases --window-order 29"
rc() { "$@" > $T/rc.err 2>&1; echo $?; }
# (c) first: the T29 run on the fixture gives the record the table checks below use
$T/erk 6 $S $T/o29 $K $X $NL $P29 --window-log $T/r29.log > $T/r29.err 2>&1; check "(c) T29 options run" "0" "$?"
VERIFY_SHOW_WINDOWS=1 bash ../scripts/verify_window_log.sh $T/r29.log --order 29 --cases 14,16 --L 18 --triple --struct-root-fast > $T/v.out 2>&1
check "(c) verifier --L 18: 0 disagreements" "0" "$(grep -o 'case checks, [0-9]* disagreements' $T/v.out | awk '{print $3}')"
check "(c) verifier passes the L = 18 windows at order 11" "1" "$(grep -c '^windows at order 11: 14:8:17,16:10:17$' $T/v.out)"
check "(c) record non-trivial (> 20 lines, some pruned, some kept)" "1 1 1" "$([ $(wc -l < $T/r29.log) -gt 20 ] && echo 1 || echo 0) $(grep -c 'decision=pruned' $T/r29.log | awk '{print ($1 > 0)}') $(grep -c 'decision=kept' $T/r29.log | awk '{print ($1 > 0)}')"
nested='{ c = ""; dec = ""; for (i = 1; i <= NF; i++) { if ($i ~ /^cases=/) c = substr($i, 7); if ($i ~ /^decision=/) dec = substr($i, 10) }
    if (dec == "aux") next; n = split(c, a, ","); v = ""; for (j = 1; j <= n; j++) { split(a[j], b, ":"); if (b[1] == 14) v = b[2] }
    want = (v ~ /^[RBCSEKDI]$/) ? "pruned" : "kept"; if (dec != want) bad++ } END { print bad + 0 }'
check "(c) nested cut rule: pruned iff case 14 refuted" "0" "$(awk "$nested" $T/r29.log)"
# (a) kappa guard
check "(a) 11:14 with cases 14,16 (L 18) accepted" "0" "$(rc $T/erk 6 $T/s2.g6 $T/oa $K $X $NL $P29)"
check "(a) 11:15 with cases 14,16 (L 18) refused" "1 1" "$(rc $T/erk 6 $T/s2.g6 $T/oa $K $X $NL ${P29/11:14,12:14,13:14,14:14/11:15,12:15,13:15,14:15}) $(grep -c 'kappa threshold 15 at order 11 exceeds the smallest case 14' $T/rc.err)"
P20="--to 13 --save-from 11 --kappa-min-at 11:16,12:16,13:16 --kappa-prune-from 11 --window-prune 15,16 --window-nested --window-order 29"
check "(a) 11:16 with cases 15,16 (L 20) refused" "1" "$(rc $T/erk 6 $T/s2.g6 $T/oa $K $X $NL $P20)"
check "(a) 11:15 with cases 15,16 (L 20) accepted" "0" "$(rc $T/erk 6 $T/s2.g6 $T/oa $K $X $NL ${P20//:16/:15})"
# (b) case-table family: table = the order-11 lines of the T29 record (any valid table reaches the guard)
awk '$1 == 11' $T/r29.log > $T/t11.log
G20="--to 12 --save-from 11 --kappa-min-at 11:15,12:15 --kappa-prune-from 11 --window-prune 15,16 --window-order 29"
check "(b) text table, no family: refused" "1 1" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $P29 --window-case-table $T/t11.log) $(grep -c 'family is unknown' $T/rc.err)"
check "(b) text table L=18 -> L=18 run: accepted" "0" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $P29 --window-case-table $T/t11.log --window-case-table-family L=18)"
check "(b) text table L=20 -> L=18 run: accepted (looser -> tighter)" "0" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $P29 --window-case-table $T/t11.log --window-case-table-family L=20)"
check "(b) text table L=18 -> L=20 run: refused (tighter -> looser)" "1 1" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $G20 --window-case-table $T/t11.log --window-case-table-family L=18) $(grep -c 'is tighter than the run' $T/rc.err)"
check "(b) text table L=20,hi=16 -> L=18 run (hi 17): refused" "1" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $P29 --window-case-table $T/t11.log --window-case-table-family L=20,hi=16)"
check "(b) extremal table -> global run: refused" "1" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $P29 --window-case-table $T/t11.log --window-case-table-family extremal)"
EXT="--to 13 --save-from 11 --kappa-min-at 11:15,12:15,13:15 --kappa-prune-from 11 --window-prune 15,16,17 --window-extremal --window-all-cases --window-order 29"
check "(b) global table L=20 -> extremal run: accepted" "0" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $EXT --window-case-table $T/t11.log --window-case-table-family L=20)"
check "(b) global table L=18,hi=16 -> extremal run with case 17: refused" "1" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $EXT --window-case-table $T/t11.log --window-case-table-family L=18,hi=16)"
check "(b) bad family string refused" "1" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $P29 --window-case-table $T/t11.log --window-case-table-family 18)"
check "(b) save without a family: refused" "1" "$(rc $T/erk 6 /dev/null $T/ob $K $P29 --window-case-table $T/t11.log --window-case-table-save $T/t18.bin)"
$T/erk 6 /dev/null $T/ob $K $P29 --window-case-table $T/t11.log --window-case-table-family L=18 --window-case-table-save $T/t18.bin > $T/save.err 2>&1
check "(b) save with L=18: WTBIN02 written" "0 WTBIN02" "$? $(head -c 7 $T/t18.bin)"
check "(b) WTBIN02 L=18 -> L=18 run, no option: accepted, family reported" "0 1" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $P29 --window-case-table-bin $T/t18.bin) $(grep -c 'family L=18 hi=0' $T/rc.err)"
check "(b) WTBIN02 L=18 -> L=20 run: refused" "1" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $G20 --window-case-table-bin $T/t18.bin)"
check "(b) option contradicting the header: refused" "1 1" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $P29 --window-case-table-bin $T/t18.bin --window-case-table-family L=20) $(grep -c 'differs from the snapshot header' $T/rc.err)"
# a WTBIN01 snapshot from the WTBIN02 one: header magic(8) order(4) pad(4) n(8) cap(8) = 32 bytes, then the same arrays
{ printf 'WTBIN01\0'; dd if=$T/t18.bin bs=1 skip=8 count=4 2> /dev/null; printf '\0\0\0\0'; dd if=$T/t18.bin bs=1 skip=24 count=16 2> /dev/null; tail -c +41 $T/t18.bin; } > $T/t01.bin
check "(b) WTBIN01 size = WTBIN02 size - 8" "1" "$([ $(stat -c%s $T/t01.bin) -eq $(( $(stat -c%s $T/t18.bin) - 8 )) ] && echo 1 || echo 0)"
check "(b) WTBIN01, no option: refused" "1" "$(rc $T/erk 6 $T/s2.g6 $T/ob $K $X $NL $P29 --window-case-table-bin $T/t01.bin)"
check "(b) WTBIN01 + family L=18: accepted, same output as WTBIN02" "0 1" "$(rc $T/erk 6 $T/s2.g6 $T/o01 $K $X $NL $P29 --window-case-table-bin $T/t01.bin --window-case-table-family L=18) $($T/erk 6 $T/s2.g6 $T/o02 $K $X $NL $P29 --window-case-table-bin $T/t18.bin > /dev/null 2>&1; cat $T/o01*.g6 | md5sum | cmp -s - <(cat $T/o02*.g6 | md5sum) && echo 1 || echo 0)"
echo "$PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
