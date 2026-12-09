#!/bin/bash
# tests for src/edge_glue.c (2026-11-15; Fable T1 closure_spec.txt "TESTS"; fixtures tests/data/edge_glue/, from
# runs/eq27_closure_20261115_132341/in/ and data/eq6_5_6/eq6_5_6_n2{5,6}_witness_only.g6):
#  (1) positive control: every edge of one order-26 and one order-25 witness glues YES both ways (G10 and G15, true sigma),
#      and the T10 closure over each witness's neighbourhoods keeps all of them;
#  (2) regular mode on the 15 order-27 A (r10.g6): fixed point 0, 646 glues, 0 YES (the run of 2026-11-15);
#  (3) mutants change the result: MUT_LINKFREE and MUT_NOREG each give YES glues on r10.g6 (the real build gives none);
#  (4) Python reference (tests/edge_glue_ref.py = Fable's prototype functions): the 60 glues of ref60.txt -- same verdict AND node count
#      (C run with --py-degree); skipped without numpy;
#  (5) mixed mode on one A (a1.g6) x k15.g6: the YES completion is clean by bin/check_clean, has order 13 + t, and vertex 0's
#      neighbourhood is the input A (its g6 in the completion, relabelled, equals A up to isomorphism via labelg);
#      every NO with <= 12 free bits re-derived by brute force (independent whole-graph check): 0 disagreements;
#  (6) refusals: an A of the wrong order, a missing file.
set -u
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/edge_glue_test_XXXXXX"); trap 'rm -rf $T' EXIT
ulimit -v 4000000
D=data/edge_glue
gcc -O3 -march=x86-64-v2 -Wall -Wno-misleading-indentation -o $T/eg ../src/edge_glue.c 2> $T/b.err || { echo "FAIL: build"; cat $T/b.err; exit 1; }
gcc -O3 -march=x86-64-v2 -DMUT_LINKFREE -o $T/eg_lf ../src/edge_glue.c 2> /dev/null || { echo "FAIL: build LINKFREE"; exit 1; }
gcc -O3 -march=x86-64-v2 -DMUT_NOREG -o $T/eg_nr ../src/edge_glue.c 2> /dev/null || { echo "FAIL: build NOREG"; exit 1; }

# (1)
$T/eg --mode control --w $D/w_ctl.g6 > $T/ctl.log 2>&1; rc=$?
check "(1) control on 2 known witnesses: exit 0" "0" "$rc"
check "(1) control: PASS line" "1" "$(grep -c 'control PASS$' $T/ctl.log)"
check "(1) control: both closures keep every neighbourhood" "2" "$(grep -cE 'closure over its ([0-9]+) neighbourhoods keeps \1$' $T/ctl.log)"

# (2)
$T/eg --mode regular --a $D/r10.g6 > $T/reg.log 2>&1
check "(2) regular on the 15: fixed point 0, 646 glues, 0 YES" "1" "$(grep -c 'regular: fixed point 0 of 15; glues YES 0 NO 646 UNK 0' $T/reg.log)"

# (3)
# (2026-11-19) on the first A of r10.g6 only: 10 YES glues in < 1 s; the mutant's fixed point over all 15 ran past the weekly
# sweep's 3,600 s cap (2026-11-18)
head -1 $D/r10.g6 > $T/r10_1.g6
$T/eg_lf --mode regular --a $T/r10_1.g6 > $T/lf.log 2>&1
ylf=$(grep -o 'regular: fixed point [0-9]* of 1; glues YES [0-9]*' $T/lf.log | awk '{print $NF}')
check "(3) mutant LINKFREE finds YES glues" "1" "$([ "${ylf:-0}" -gt 0 ] && echo 1 || echo 0)"
# NOREG (regular-set patterns dropped) changes nothing on r10 (degree cap + K5 / I6 decide there); on the mixed input it makes a
# "YES" completion that the independent whole-graph check rejects: exit 4, INTERNAL line
$T/eg_nr --mode mixed --a $D/a1.g6 --b $D/k15.g6 > $T/nr.log 2>&1; rc=$?
check "(3) mutant NOREG: its false YES is caught by the whole-graph check (exit 4)" "4 1" "$rc $(grep -c 'INTERNAL: YES completion not clean' $T/nr.log)"

# (4)
if python3 -c 'import numpy' 2> /dev/null; then
    python3 -I edge_glue_ref.py $D/ref60.txt 1000000 10 > $T/ref.out 2>&1
    check "(4) Python reference: 60 glues, same verdict and node count" "ref: 60 agree, 0 disagree" "$(tail -1 $T/ref.out)"
    # and the C side reproduces the fixture's own lines (py-degree run of the 15)
    $T/eg --mode regular --a $D/r10.g6 --py-degree --glues $T/g.txt > /dev/null 2>&1
    sed 's/^\[[^]]*\] //' $T/g.txt | sort > $T/g.s; sort $D/ref60.txt > $T/r.s
    check "(4) the 60 reference lines are lines of a fresh --py-degree run" "60" "$(comm -12 $T/g.s $T/r.s | wc -l)"
else echo "SKIP: (4) no numpy"; fi

# (5)
$T/eg --mode mixed --a $D/a1.g6 --b $D/k15.g6 --brute-max 12 --glues $T/m.txt > $T/m.log 2>&1
check "(5) mixed on a1: vertex 0 has T15 YES" "1" "$(grep -c 'T15 IhCI|M|~O a=0 t=4 YES' $T/m.log)"
c=$(awk '/ YES nodes=/ {print $NF; exit}' $T/m.txt)
printf '%s\n' "$c" > $T/c.g6
NB=../bin/check_clean
if [ -x $NB ]; then
    check "(5) the YES completion is clean (bin/check_clean, k 6, omega 5, alpha 6)" "1" "$($NB $T/c.g6 --k 6 --max-k 6 --omega 5 --alpha 6 --threads 1 2> /dev/null | wc -l)"
else echo "SKIP: (5) no bin/check_clean"; fi
check "(5) the completion has order 13 + t = 17" "17" "$(( $(printf '%d' "'${c:0:1}") - 63 ))"
bd=$(grep -o 'brute checked [0-9]*, disagreements [0-9]*' $T/m.log | awk '{print $3, $5}')
check "(5) brute force re-derived some NO glues, 0 disagreements" "1 0" "$(echo $bd | awk '{print ($1 > 0), $2}')"
if command -v nauty-labelg > /dev/null; then
    python3 -I - "$c" > $T/nu.g6 <<'EOF'
import sys
s = sys.argv[1]; n = ord(s[0]) - 63; bits = []
for ch in s[1:]: v = ord(ch) - 63; bits += [(v >> k) & 1 for k in (5, 4, 3, 2, 1, 0)]
adj = [0] * n; p = 0
for j in range(1, n):
    for i in range(j):
        if bits[p]: adj[i] |= 1 << j; adj[j] |= 1 << i
        p += 1
nb = [v for v in range(n) if adj[0] >> v & 1]; bits = []
for j in range(1, len(nb)):
    for i in range(j): bits.append(adj[nb[i]] >> nb[j] & 1)
while len(bits) % 6: bits.append(0)
print(chr(63 + len(nb)) + ''.join(chr(63 + int(''.join(map(str, bits[k:k + 6])), 2)) for k in range(0, len(bits), 6)))
EOF
    check "(5) N(vertex 0) of the completion is the input A (labelg)" "$(nauty-labelg -q < $D/a1.g6)" "$(nauty-labelg -q < $T/nu.g6)"
else echo "SKIP: (5) no nauty-labelg"; fi

# (6)
printf 'J????????_?\n' > $T/bad.g6
$T/eg --mode regular --a $T/bad.g6 > $T/bad.log 2>&1; check "(6) an A of order 11 refused" "1" "$?"
$T/eg --mode mixed --a $T/none.g6 --b $D/k15.g6 > /dev/null 2>&1; check "(6) a missing file refused" "2" "$?"
echo "edge_glue: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
