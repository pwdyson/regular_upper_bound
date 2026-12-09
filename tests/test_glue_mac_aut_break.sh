#!/bin/bash
# Test for glue_mac --aut-break (2026-10-31; N = 18 maximum degree 11: the completions were 11.3x duplicated by
# Aut(B)). Fixture tests/data/aut_break/: apool_b6c.g6 = the 138 complemented order-6 graphs (the project's B, glue_mac's
# A pool), apool_b6c.cov = their parent cover (scripts/parent_cover.py --ratio 1), blines4.m = 4 order-11 row lists
# (lines 1, 20, 27, 53 of runs/n18_maxdeg11_split_20261031_134735/keep.m; 4,568 plain completions). Checks: the same H
# up to isomorphism; exactly one line per Aut(A) orbit, the lex-least one (tests/aut_break_orbits.py, brute force);
# fewer search nodes; --parents gives the same lines; the mean |Aut| (countg: 928 / 138); refusals; an ASAN run.
# About 1 minute.
set -u
cd "$(dirname "$0")"
export LC_ALL=C
T=$(mktemp -d "${TMPDIR:-/tmp}/aut_break_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
D=data/aut_break; LABELG=${LABELG:-/usr/bin/nauty-labelg}
SRC=${SRC:-../src/glue_mac.c}
gcc -O3 -march=x86-64-v2 -o $T/gm "$SRC" -I../src || { echo "FAIL: build"; exit 1; }
ulimit -Sv 4000000   # soft, so the ASAN run can lift it (ASAN reserves terabytes of virtual memory)
C="--omega 6 --alpha 5 --lo 6 --hi 15 --rows"
canon() { grep -vE '^(COUNT|DONE)' "$1" | cut -d' ' -f1 | $LABELG -q 2>/dev/null | sort -u; }
nodes() { awk '{for (i = 1; i <= NF; i++) if ($i ~ /^nodes=/) n += substr($i, 7)} END {print n + 0}' "$1"; }
check "fixture: 138 A-pool graphs, 4 B lists, masks ascending" "138 4 1" "$(grep -c . $D/apool_b6c.g6) $(grep -c . $D/blines4.m) $(awk '{for (i = 3; i <= NF; i++) if ($i + 0 <= $(i - 1) + 0) bad = 1} END {print bad ? 0 : 1}' $D/blines4.m)"
timeout 300 $T/gm $C $D/apool_b6c.g6 $D/blines4.m > $T/p.out 2> $T/p.err
timeout 300 $T/gm $C --aut-break $D/apool_b6c.g6 $D/blines4.m > $T/a.out 2> $T/a.err; rc=$?
check "aut-break: rc 0, COUNT = its lines" "0 1" "$rc $(awk '$1 == "COUNT" {c = $3} $1 != "COUNT" && $1 != "DONE" {n++} END {print c == n}' $T/a.out)"
check "plain: 4568 completions" "4568" "$(grep -cvE '^(COUNT|DONE)' $T/p.out)"
check "same H up to isomorphism" "$(canon $T/p.out | md5sum)" "$(canon $T/a.out | md5sum)"
check "orbits: plain 4568, orbits 448, kept 448, not lex-least 0, missing 0, extra 0" "4568 448 448 0 0 0" "$(python3 -I aut_break_orbits.py $T/p.out $T/a.out 11)"
check "fewer search nodes" "1" "$(( $(nodes $T/a.err) < $(nodes $T/p.err) ))"
check "stderr: mean |Aut| 6.72, none capped" "1" "$(grep -c 'mean |Aut| 6.72 (0 capped' $T/a.err)"
check "stderr: aut_dropped on every B line" "4" "$(grep -c ' aut_dropped=' $T/a.err)"
timeout 300 $T/gm $C --aut-break --parents $D/apool_b6c.cov $D/apool_b6c.g6 $D/blines4.m > $T/ap.out 2> /dev/null
check "--parents with --aut-break: the same lines" "$(sort $T/a.out | md5sum)" "$(sort $T/ap.out | md5sum)"
for bad in "--aut-break --force 1,2,3,4,5,6|cannot be combined" "--aut-break --list-rows|not --list-rows"; do
    a=${bad%|*} msg=${bad#*|}
    err=$($T/gm --omega 6 --alpha 5 $a $D/apool_b6c.g6 $D/blines4.m 2>&1 >/dev/null); rc=$?
    check "refused: $a" "1 1" "$rc $(echo "$err" | grep -c -- "$msg")"
done
if gcc -O1 -g -fsanitize=address -march=x86-64-v2 -o $T/gm_asan "$SRC" -I../src 2>/dev/null; then
    head -1 $D/blines4.m > $T/b1.m
    (ulimit -Sv unlimited; timeout 300 $T/gm_asan $C --aut-break $D/apool_b6c.g6 $T/b1.m > $T/asan.out 2> $T/asan.err); rc=$?
    check "ASAN, one B list: rc 0, no report, 2 lines" "0 0 2" "$rc $(grep -c 'ERROR: AddressSanitizer' $T/asan.err) $(grep -cvE '^(COUNT|DONE)' $T/asan.out)"
else echo "SKIP: no ASAN"; fi
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
