#!/bin/bash
# Regression tests for gluing/src/glue_mac.c (gluing by search with maintained arc consistency), and for glue's
# degree window under auto-mirroring (fixed 2026-10-06). Builds private copies of glue_mac and glue from the current
# sources (SRC= / GLUE_SRC= override; every call time-limited). Fixtures: tests/data/glue_mac/. Needs nauty's labelg and
# complg (NAUTY_DIR, default ~/nauty2_9_3). About 2 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
D=data/glue_mac; K1=../data/K1/K1.g6
NAUTY=${NAUTY_DIR:-$HOME/nauty2_9_3}
T=$(mktemp -d "${TMPDIR:-/tmp}/glue_mac_test_XXXXXX"); trap 'rm -rf $T' EXIT
TO="timeout ${TEST_TIMEOUT:-120}"
SRC=${SRC:-../src/glue_mac.c}; GLUE_SRC=${GLUE_SRC:-../src/glue.c}
gcc -O3 -march=x86-64-v2 -o $T/gm "$SRC" -I../src
gcc -O3 -mpopcnt -I../src -I$HOME/builds_nauty2_9_3/avx2 -o $T/glue "$GLUE_SRC" $HOME/builds_nauty2_9_3/avx2/nauty.a -lm
ASAN=""; if gcc -O1 -g -fsanitize=address -march=x86-64-v2 -o $T/gm_asan "$SRC" -I../src 2>/dev/null; then   # wrapper lifts a soft
    printf '#!/bin/bash\nulimit -Sv unlimited\nexec %q "$@"\n' $T/gm_asan > $T/gm_asan.sh   # ulimit -v (ASan reserves ~15 TB of
    chmod +x $T/gm_asan.sh; ASAN=$T/gm_asan.sh; fi                                           # address space; 2026-11-12)
P="--b-only-pruning --case2-pruning --precompute-masks"
lists() { $TO $T/glue 6 --omega $2 --alpha $3 $K1 "$1" $T/l.txt $P --depth0-list > /dev/null 2>&1; grep -vE '^(COUNT|DONE)' $T/l.txt; }
canon() { grep -vE '^(COUNT|DONE)' | cut -d' ' -f1 | $NAUTY/labelg -q 2>/dev/null | sort -u; }

# 1. soundness: every one of the 185 witness splits -- the witness's own rows survive every check on the search path
ok=0; n=0
while read -r A B lo hi rows mrows w; do n=$((n+1))
    printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6; lists $T/b.g6 5 6 > $T/b.m
    got=$($TO $T/gm --omega 5 --alpha 6 --lo $lo --hi $hi --rows --force "$rows" $T/a.g6 $T/b.m 2>/dev/null | grep -c " rows=$rows\$" || true)
    [ "$got" = 1 ] && ok=$((ok+1))
done < $D/witness_splits_n19.txt
check "forced witness paths accepted (185 order-19 witness splits)" "185/185" "$ok/$n"

# 1b. the same in the mirrored orientation (A' = complement of B, B' = complement of A, target (6,5), window
#     [n-1-hi, n-1-lo]): here B' vertices reach the window's ends, which exercises the B-degree bounds
ok=0; n=0
while read -r A B lo hi rows mrows w; do n=$((n+1))
    printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6; N=$(( $(printf '%s' "$w" | head -c1 | od -An -tu1) - 63 ))
    $NAUTY/complg -q < $T/b.g6 > $T/ma.g6; $NAUTY/complg -q < $T/a.g6 > $T/mb.g6; lists $T/mb.g6 6 5 > $T/mb.m
    got=$($TO $T/gm --omega 6 --alpha 5 --lo $((N-1-hi)) --hi $((N-1-lo)) --rows --force "$mrows" $T/ma.g6 $T/mb.m 2>/dev/null | grep -c " rows=$mrows\$" || true)
    [ "$got" = 1 ] && ok=$((ok+1))
done < $D/witness_splits_n19.txt
check "forced witness paths accepted, mirrored orientation (185)" "185/185" "$ok/$n"

# 2. completions equal glue's (canonical forms) on 6 witness splits, glue_mac run mirrored (A side = complement of B:
#    the small side), and the witness is among them. Also tests glue's mirrored window (its default auto-mirror).
same=0; wit=0; gfix=0
head -6 $D/witness_splits_n19.txt > $T/six.txt
while read -r A B lo hi rows mrows w; do
    printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6; n=$(( $(printf '%s' "$A" | head -c1 | od -An -tu1) - 63 + $(printf '%s' "$B" | head -c1 | od -An -tu1) - 63 + 1 ))
    $TO $T/glue 6 --omega 5 --alpha 6 $T/a.g6 $T/b.g6 $T/g.g6 $P --degree-min $lo --degree-max $hi > /dev/null 2>&1
    canon < $T/g.g6 > $T/g.can
    # glue without the window, filtered by degree (independent of glue's window code)
    $TO $T/glue 6 --omega 5 --alpha 6 $T/a.g6 $T/b.g6 $T/g0.g6 $P > /dev/null 2>&1
    grep -vE '^(COUNT|DONE)' $T/g0.g6 | python3 -c "
import sys
lo,hi=$lo,$hi
for l in sys.stdin:
    s=l.split()[0]; n=ord(s[0])-63; bits=[]
    for c in s[1:]: bits+=[((ord(c)-63)>>k)&1 for k in range(5,-1,-1)]
    d=[0]*n; t=0
    for j in range(1,n):
        for i in range(j):
            if bits[t]: d[i]+=1; d[j]+=1
            t+=1
    if lo<=min(d) and max(d)<=hi: print(s)" | canon > $T/g0.can
    cmp -s $T/g.can $T/g0.can && [ -s $T/g.can ] && gfix=$((gfix+1))
    # glue_mac mirrored: A pool = complement of B, B lists = depth-0 lists of the complement of A for target (6,5),
    # window [n-1-hi, n-1-lo]; complement the completions back
    $NAUTY/complg -q < $T/b.g6 > $T/ma.g6; $NAUTY/complg -q < $T/a.g6 > $T/mb.g6; lists $T/mb.g6 6 5 > $T/mb.m
    $TO $T/gm --omega 6 --alpha 5 --lo $((n-1-hi)) --hi $((n-1-lo)) $T/ma.g6 $T/mb.m 2>/dev/null | grep -vE '^(COUNT|DONE)' > $T/m.g6
    $NAUTY/complg -q < $T/m.g6 > $T/mc.g6 2>/dev/null; canon < $T/mc.g6 > $T/m.can
    cmp -s $T/m.can $T/g.can && [ -s $T/m.can ] && same=$((same+1))
    printf '%s\n' "$w" | $NAUTY/labelg -q 2>/dev/null > $T/w.can; grep -qxF -f $T/w.can $T/m.can && wit=$((wit+1))
done < $T/six.txt
check "glue's mirrored window == unwindowed glue filtered by degree (6 splits)" 6 "$gfix"
check "glue_mac (mirrored) completions == glue's (6 splits, canonical)" 6 "$same"
check "the witness is among glue_mac's completions (6 splits)" 6 "$wit"

# 3. without a window the forced witness is still found; an impossible window prunes it (a degree lies outside)
read -r A B lo hi rows mrows w < $D/witness_splits_n19.txt; printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6; lists $T/b.g6 5 6 > $T/b.m
check "no window: forced witness found" 1 "$($TO $T/gm --omega 5 --alpha 6 --rows --force "$rows" $T/a.g6 $T/b.m 2>/dev/null | grep -c ' rows=')"
check "window [lo+1, hi]: forced witness pruned" 0 "$($TO $T/gm --omega 5 --alpha 6 --lo $((lo+1)) --hi $hi --rows --force "$rows" $T/a.g6 $T/b.m 2>/dev/null | grep -c ' rows=' || true)"

# 4. AddressSanitizer
if [ -n "$ASAN" ]; then
    check "ASan: forced witness path" 1 "$($TO $ASAN --omega 5 --alpha 6 --lo $lo --hi $hi --rows --force "$rows" $T/a.g6 $T/b.m 2>&1 | grep -c ' rows=')"
    sed -n 2p $T/six.txt > $T/s2.txt; read -r A B lo hi rows mrows w < $T/s2.txt; printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6
    n=$(( $(printf '%s' "$A" | head -c1 | od -An -tu1) - 63 + $(printf '%s' "$B" | head -c1 | od -An -tu1) - 63 + 1 ))
    $NAUTY/complg -q < $T/b.g6 > $T/ma.g6; $NAUTY/complg -q < $T/a.g6 > $T/mb.g6; lists $T/mb.g6 6 5 > $T/mb.m
    check "ASan: mirrored search runs clean" 0 "$($TO $ASAN --omega 6 --alpha 5 --lo $((n-1-hi)) --hi $((n-1-lo)) $T/ma.g6 $T/mb.m 2>&1 | grep -c ERROR || true)"
else echo "SKIP: AddressSanitizer not available"; fi

# 5. the targeted forbidden-set test (bad_with_set) == the subset enumeration (bad_containing) on random graphs
gcc -O2 -march=x86-64-v2 -I../src -DGLUE_MAC_SRC="\"$(realpath "$SRC")\"" -o $T/equiv glue_mac_inc_equiv.c
check "bad_with_set == bad_containing (300,000 random graphs)" "0 mismatches" "$($TO $T/equiv 300000 | grep -o '[0-9]* mismatches')"
# 5b. the same under inc_bad's condition (a forbidden regular set must contain >= needQ vertices of Q; reg_dfs forces
#     and branches on Q, 2026-10-07) against brute force over all subsets (6-15 vertices); a mutant that forces every Q
#     candidate whenever short of needQ gives ~10% mismatches
gcc -O2 -march=x86-64-v2 -I../src -DGLUE_MAC_SRC="\"$(realpath "$SRC")\"" -o $T/qequiv glue_mac_q_equiv.c
check "bad_with_set with a Q condition == brute force (100,000 random graphs)" "0 mismatches" "$($TO $T/qequiv 100000 | grep -o '[0-9]* mismatches')"
# 6. --check-inc: during a real search every incremental test agrees with the subset enumeration (exit 3 otherwise)
sed -n 1p $D/witness_splits_n19.txt > $T/s1.txt; read -r A B lo hi rows mrows w < $T/s1.txt; printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6
n=$(( $(printf '%s' "$w" | head -c1 | od -An -tu1) - 63 ))
$NAUTY/complg -q < $T/b.g6 > $T/ma.g6; $NAUTY/complg -q < $T/a.g6 > $T/mb.g6; lists $T/mb.g6 6 5 > $T/mb.m
check "--check-inc on a full mirrored witness search: no mismatch" 0 "$($TO $T/gm --omega 6 --alpha 5 --lo $((n-1-hi)) --hi $((n-1-lo)) --check-inc $T/ma.g6 $T/mb.m > /dev/null 2>&1; echo $?)"

# 7. pruning strength: the delta=8 sample (50 A8 x 4 B11 window survivors, N=20 (5,6), window [8,10]) has a fixed search
#    tree. A change that weakens arc consistency or the incremental test keeps the answers but grows the tree (the
#    2026-10-06 union-AC bug gave 71,040 nodes); update the numbers only for an intended change of the pruning.
st=$($TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 $D/delta8_a.g6 $D/delta8_b.m 2>&1 >/dev/null | awk '{for(i=1;i<=NF;i++){split($i,a,"="); v[a[1]]+=a[2]}} END{print v["pairs"], v["ac_survive"], v["completions"], v["nodes"]}')
check "delta=8 sample: pairs, AC survivors, completions, nodes (forward checking + --ac-small 4, the defaults since 2026-10-15)" "200 164 0 11347" "$st"
st=$($TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --ac-small 0 $D/delta8_a.g6 $D/delta8_b.m 2>&1 >/dev/null | awk '{for(i=1;i<=NF;i++){split($i,a,"="); v[a[1]]+=a[2]}} END{print v["pairs"], v["ac_survive"], v["completions"], v["nodes"]}')
check "delta=8 sample with --ac-small 0 (full arc consistency with forward checking)" "200 164 0 8966" "$st"
st=$($TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --no-forward-check $D/delta8_a.g6 $D/delta8_b.m 2>&1 >/dev/null | awk '{for(i=1;i<=NF;i++){split($i,a,"="); v[a[1]]+=a[2]}} END{print v["pairs"], v["ac_survive"], v["completions"], v["nodes"]}')
check "delta=8 sample with --no-forward-check: the previous tree" "200 164 0 54875" "$st"

# 8. --parents (parent sharing): a parent pair (one A vertex removed, window [lo-1, hi]) with no completion clears its
#    children. (a) mirrored witness splits, where the parent pairs DO have completions: identical output to a plain run;
#    (b) the delta=8 fixtures with a cover from scripts/parent_cover.py: parents clear children, same result;
#    (c) a parent that is not a one-vertex deletion of its child is refused.
same=0; hits=0; nonempty=0
while read -r A B lo hi rows mrows w; do
    printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6; n=$(( $(printf '%s' "$A" | head -c1 | od -An -tu1) - 63 + $(printf '%s' "$B" | head -c1 | od -An -tu1) - 63 + 1 ))
    $NAUTY/complg -q < $T/b.g6 > $T/ma.g6; $NAUTY/complg -q < $T/a.g6 > $T/mb.g6; lists $T/mb.g6 6 5 > $T/mb.m
    python3 ../scripts/parent_cover.py --ratio 0 --labelg $NAUTY/labelg $T/ma.g6 $T/par.txt 2>/dev/null
    $TO $T/gm --omega 6 --alpha 5 --lo $((n-1-hi)) --hi $((n-1-lo)) $T/ma.g6 $T/mb.m 2>/dev/null | sort > $T/p0.out
    $TO $T/gm --omega 6 --alpha 5 --lo $((n-1-hi)) --hi $((n-1-lo)) --parents $T/par.txt $T/ma.g6 $T/mb.m 2>$T/p1.err | sort > $T/p1.out
    cmp -s $T/p0.out $T/p1.out && same=$((same+1))
    [ "$(grep -c '^COUNT .* 0$' $T/p0.out)" = 0 ] && nonempty=$((nonempty+1))
    grep -q 'parent_hits=[1-9]' $T/p1.err && hits=$((hits+1))
done < $T/six.txt
check "--parents: same output as a plain run (6 mirrored witness splits)" 6 "$same"
check "--parents: those splits have completions, and their parent pairs too" "6 6" "$nonempty $hits"
python3 ../scripts/parent_cover.py --ratio 1 --labelg $NAUTY/labelg $D/delta8_a.g6 $T/p8.txt 2>/dev/null
$TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 $D/delta8_a.g6 $D/delta8_b.m > $T/q0.out 2>/dev/null
$TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --parents $T/p8.txt $D/delta8_a.g6 $D/delta8_b.m > $T/q1.out 2>$T/q1.err
check "--parents: delta=8 fixtures, same output; children skipped" "same 164" "$(cmp -s $T/q0.out $T/q1.out && echo same) $(grep -o 'skipped=[0-9]*' $T/q1.err | cut -d= -f2 | paste -sd+ | bc)"
# multi-level covers (grandparents of order |A|-2, window [lo-2, hi], then parents): (a') the mirrored witness splits
# whose A' has >= 3 vertices, (b') the delta=8 fixtures
same=0; tried=0; deep=0
while read -r A B lo hi rows mrows w; do
    printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6; n=$(( $(printf '%s' "$A" | head -c1 | od -An -tu1) - 63 + $(printf '%s' "$B" | head -c1 | od -An -tu1) - 63 + 1 ))
    [ $(( $(printf '%s' "$B" | head -c1 | od -An -tu1) - 63 )) -ge 3 ] || continue
    tried=$((tried+1))
    $NAUTY/complg -q < $T/b.g6 > $T/ma.g6; $NAUTY/complg -q < $T/a.g6 > $T/mb.g6; lists $T/mb.g6 6 5 > $T/mb.m
    python3 ../scripts/parent_cover.py --level 2:0 --level 1:0 --labelg $NAUTY/labelg $T/ma.g6 $T/par.txt 2>/dev/null
    $TO $T/gm --omega 6 --alpha 5 --lo $((n-1-hi)) --hi $((n-1-lo)) $T/ma.g6 $T/mb.m 2>/dev/null | sort > $T/p0.out
    $TO $T/gm --omega 6 --alpha 5 --lo $((n-1-hi)) --hi $((n-1-lo)) --parents $T/par.txt $T/ma.g6 $T/mb.m 2>$T/p1.err | sort > $T/p1.out
    cmp -s $T/p0.out $T/p1.out && [ "$(grep -c '^COUNT .* 0$' $T/p0.out)" = 0 ] && same=$((same+1))
    grep -q 'parents_run=1 parent_hits=1' $T/p1.err && deep=$((deep+1))
done < $T/six.txt
check "--parents, two levels: same output as a plain run (mirrored witness splits with |A'| >= 3, at least one)" "yes $tried" "$([ $tried -ge 1 ] && echo yes) $same"
check "--parents, two levels: the grandparent pair has a completion there (so the children run)" "$tried" "$deep"
python3 ../scripts/parent_cover.py --level 2:1 --level 1:1 --labelg $NAUTY/labelg $D/delta8_a.g6 $T/p8b.txt 2>/dev/null
$TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --parents $T/p8b.txt $D/delta8_a.g6 $D/delta8_b.m > $T/q2.out 2>$T/q2.err
check "--parents, two levels: delta=8 fixtures, same output; children skipped" "same yes" "$(cmp -s $T/q0.out $T/q2.out && echo same) $([ "$(grep -o 'skipped=[0-9]*' $T/q2.err | cut -d= -f2 | paste -sd+ | bc)" -gt 0 ] && echo yes)"
printf 'E??? 0\n' > $T/bad2.txt
check "--parents: an order-6 parent that is not an induced subgraph is refused" "1 1" "$($TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --parents $T/bad2.txt $D/delta8_a.g6 $D/delta8_b.m > /dev/null 2>$T/bad2.err; echo $?) $(grep -c 'not an induced subgraph' $T/bad2.err)"
printf 'F???? 0\n' > $T/bad.txt
check "--parents: a parent that is not an induced subgraph of its child is refused" "1 1" "$($TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --parents $T/bad.txt $D/delta8_a.g6 $D/delta8_b.m > /dev/null 2>$T/bad.err; echo $?) $(grep -c 'not an induced subgraph' $T/bad.err)"

# 9. --list-rows / --compute-rows (depth-0 rows computed by glue_mac: masks m with B + u + a clean) and the worker form
#    ("glue_mac <k> <batch> <out_base> --a-pool A ..." writing <out_base>.g6, as worker.py runs binaries)
head -200 ../data/ge6_5_5/ge6_5_5_n10.g6 > $T/r1.g6; head -200 ../data/ge6_4_6/ge6_4_6_n9.g6 > $T/r2a.g6; $NAUTY/complg -q < $T/r2a.g6 > $T/r2.g6
lists $T/r1.g6 5 6 > $T/r1_glue.m; lists $T/r2.g6 6 5 > $T/r2_glue.m
$TO $T/gm --omega 5 --alpha 6 --list-rows $T/r1.g6 > $T/r1_mac.m 2>/dev/null; $TO $T/gm --omega 6 --alpha 5 --list-rows $T/r2.g6 > $T/r2_mac.m 2>/dev/null
check "--list-rows == glue --depth0-list (200 ge6_5_5_n10, target (5,6); 200 complemented ge6_4_6_n9, target (6,5))" "same same" "$(cmp -s $T/r1_glue.m $T/r1_mac.m && echo same) $(cmp -s $T/r2_glue.m $T/r2_mac.m && echo same)"
same=0
while read -r A B lo hi rows mrows w; do
    printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6; n=$(( $(printf '%s' "$A" | head -c1 | od -An -tu1) - 63 + $(printf '%s' "$B" | head -c1 | od -An -tu1) - 63 + 1 ))
    $NAUTY/complg -q < $T/b.g6 > $T/ma.g6; $NAUTY/complg -q < $T/a.g6 > $T/mb.g6; lists $T/mb.g6 6 5 > $T/mb.m; cut -d' ' -f1 $T/mb.m > $T/mbare.g6
    W="--omega 6 --alpha 5 --lo $((n-1-hi)) --hi $((n-1-lo))"
    $TO $T/gm $W $T/ma.g6 $T/mb.m > $T/c0.out 2>/dev/null
    $TO $T/gm $W --compute-rows $T/ma.g6 $T/mbare.g6 > $T/c1.out 2>/dev/null
    rm -f $T/wo.g6; $TO $T/gm 6 $T/mbare.g6 $T/wo --a-pool $T/ma.g6 $W --compute-rows > /dev/null 2>&1
    cmp -s $T/c0.out $T/c1.out && cmp -s $T/c0.out $T/wo.g6 && [ "$(grep -c '^COUNT .* 0$' $T/c0.out)" = 0 ] && same=$((same+1))
done < $T/six.txt
check "lists, --compute-rows and the worker form give identical output (6 mirrored witness splits, with completions)" 6 "$same"
check "worker form without --a-pool is refused" 1 "$($TO $T/gm 6 $T/mbare.g6 $T/wo2 --omega 6 --alpha 5 > /dev/null 2>&1; echo $?)"

# 10. the triple memo and forward checking (2026-10-15, default): forbidden sets through the new row and exactly two
#     assigned rows kept per B as row bitsets; forward checking removes such rows from the unassigned domains. (a)
#     mirrored witness splits (with completions): identical output to --no-forward-check and to --no-triple-memo; (b)
#     the delta=8 fixtures: same output, the memo-only tree equal to the plain one, forward checking smaller; (c)
#     --check-inc there (every inc_bad answer against the subset enumeration, exit 3 otherwise); (d) a build with a
#     tiny memory cap (the memo cleared again and again): same output and tree
same=0; samefc=0
while read -r A B lo hi rows mrows w; do
    printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6; n=$(( $(printf '%s' "$A" | head -c1 | od -An -tu1) - 63 + $(printf '%s' "$B" | head -c1 | od -An -tu1) - 63 + 1 ))
    $NAUTY/complg -q < $T/b.g6 > $T/ma.g6; $NAUTY/complg -q < $T/a.g6 > $T/mb.g6; lists $T/mb.g6 6 5 > $T/mb.m
    W="--omega 6 --alpha 5 --lo $((n-1-hi)) --hi $((n-1-lo))"
    $TO $T/gm $W $T/ma.g6 $T/mb.m > $T/t0.out 2>/dev/null; $TO $T/gm $W --no-triple-memo $T/ma.g6 $T/mb.m > $T/t1.out 2>/dev/null
    $TO $T/gm $W --no-forward-check $T/ma.g6 $T/mb.m > $T/t2.out 2>/dev/null
    cmp -s $T/t0.out $T/t1.out && [ "$(grep -c '^COUNT .* 0$' $T/t0.out)" = 0 ] && same=$((same+1))
    cmp -s $T/t0.out $T/t2.out && samefc=$((samefc+1))
done < $T/six.txt
check "triple memo + forward checking: same output as --no-triple-memo (6 mirrored witness splits, with completions)" 6 "$same"
check "same output as --no-forward-check (memo only) (6 mirrored witness splits)" 6 "$samefc"
tree() { awk '{for(i=1;i<=NF;i++){split($i,a,"="); v[a[1]]+=a[2]}} END{print v["pairs"], v["ac_survive"], v["completions"], v["nodes"], (v["triple_lookups"] > 0 ? "memo" : "no-memo")}' "$1"; }
$TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --no-triple-memo $D/delta8_a.g6 $D/delta8_b.m > $T/n0.out 2>$T/n0.err
$TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --no-forward-check $D/delta8_a.g6 $D/delta8_b.m > $T/n1.out 2>$T/n1.err
$TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 $D/delta8_a.g6 $D/delta8_b.m > $T/n3.out 2>$T/n3.err
check "triple memo: delta=8 fixtures, same output; memo-only tree = plain tree; forward checking 11,347 nodes" \
    "same same 200 164 0 54875 no-memo 200 164 0 54875 memo 200 164 0 11347 memo" \
    "$(cmp -s $T/n0.out $T/n1.out && echo same) $(cmp -s $T/n0.out $T/n3.out && echo same) $(tree $T/n0.err) $(tree $T/n1.err) $(tree $T/n3.err)"
check "triple memo: --check-inc on the delta=8 fixtures: no mismatch" 0 \
    "$($TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --check-inc $D/delta8_a.g6 $D/delta8_b.m > /dev/null 2>&1; echo $?)"
gcc -O3 -march=x86-64-v2 -DTMEMO_BYTES=200000 -o $T/gmsmall "$SRC" -I../src
$TO $T/gmsmall --omega 5 --alpha 6 --lo 8 --hi 10 $D/delta8_a.g6 $D/delta8_b.m > $T/n2.out 2>$T/n2.err
check "triple memo, 200 kB cap (memo cleared repeatedly): same output and tree" "same 200 164 0 11347 memo yes" \
    "$(cmp -s $T/n0.out $T/n2.out && echo same) $(tree $T/n2.err) $([ $(awk '{for(i=1;i<=NF;i++) if ($i ~ /^triple_tests=/) {split($i,a,"="); s+=a[2]}} END{print s+0}' $T/n2.err) -gt $(awk '{for(i=1;i<=NF;i++) if ($i ~ /^triple_tests=/) {split($i,a,"="); s+=a[2]}} END{print s+0}' $T/n3.err) ] && echo yes)"

# 11. bulk triples (2026-10-15, default for |B| + 1 <= 14): a memo miss fills the bitsets for every third row in one
#     scan of B's near-regular subsets. --check-bulk compares, after each fill, every row pair-compatible with both
#     assigned rows with the per-row search (exit 3).
#     (a) mirrored witness splits (completions, both orientations of the cliques / independent sets): --check-bulk
#     passes and the output equals --no-bulk-triples; (b) the delta=8 fixtures: --check-bulk passes, same output and
#     tree as --no-bulk-triples
ok=0; same=0
while read -r A B lo hi rows mrows w; do
    printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6; n=$(( $(printf '%s' "$A" | head -c1 | od -An -tu1) - 63 + $(printf '%s' "$B" | head -c1 | od -An -tu1) - 63 + 1 ))
    $NAUTY/complg -q < $T/b.g6 > $T/ma.g6; $NAUTY/complg -q < $T/a.g6 > $T/mb.g6; lists $T/mb.g6 6 5 > $T/mb.m
    W="--omega 6 --alpha 5 --lo $((n-1-hi)) --hi $((n-1-lo))"
    rc=0; $TO $T/gm $W --check-bulk $T/ma.g6 $T/mb.m > $T/u0.out 2>/dev/null || rc=$?
    $TO $T/gm $W --no-bulk-triples $T/ma.g6 $T/mb.m > $T/u1.out 2>/dev/null
    [ $rc = 0 ] && ok=$((ok+1)); cmp -s $T/u0.out $T/u1.out && [ "$(grep -c '^COUNT .* 0$' $T/u0.out)" = 0 ] && same=$((same+1))
done < $T/six.txt
check "bulk triples: --check-bulk passes; same output as --no-bulk-triples (6 mirrored witness splits, with completions)" "6 6" "$ok $same"
rc=0; $TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --check-bulk $D/delta8_a.g6 $D/delta8_b.m > $T/v0.out 2>$T/v0.err || rc=$?
$TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --no-bulk-triples $D/delta8_a.g6 $D/delta8_b.m > $T/v1.out 2>$T/v1.err
check "bulk triples: delta=8 fixtures, --check-bulk passes; same output and tree as --no-bulk-triples" "0 same 200 164 0 11347 memo 200 164 0 11347 memo" \
    "$rc $(cmp -s $T/v0.out $T/v1.out && echo same) $(tree $T/v0.err) $(tree $T/v1.err)"
# (c) unmirrored, target (5,6) (omega 5 < MINREG: K_5 through three A vertices is a clique-only size): the forced
#     witness paths of all 185 splits with --check-bulk -- accepted, no mismatch
ok=0; n=0
while read -r A B lo hi rows mrows w; do n=$((n+1))
    printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6; lists $T/b.g6 5 6 > $T/b.m
    got=$($TO $T/gm --omega 5 --alpha 6 --lo $lo --hi $hi --rows --force "$rows" --check-bulk $T/a.g6 $T/b.m 2>/dev/null | grep -c " rows=$rows\$" || true)
    [ "$got" = 1 ] && ok=$((ok+1))
done < $D/witness_splits_n19.txt
check "bulk triples, target (5,6): forced witness paths accepted with --check-bulk (185 splits)" "185/185" "$ok/$n"

# 12. --ac-small K (2026-10-15, default 4): propagation below the root only from domains of <= K rows. Same output as
#     full arc consistency (--ac-small 0) and as K = 1 on 6 mirrored witness splits with completions; --check-inc with
#     K = 1 on the delta=8 fixtures (rows tried must stay pair-compatible with the assigned rows)
same=0
while read -r A B lo hi rows mrows w; do
    printf '%s\n' "$A" > $T/a.g6; printf '%s\n' "$B" > $T/b.g6; n=$(( $(printf '%s' "$A" | head -c1 | od -An -tu1) - 63 + $(printf '%s' "$B" | head -c1 | od -An -tu1) - 63 + 1 ))
    $NAUTY/complg -q < $T/b.g6 > $T/ma.g6; $NAUTY/complg -q < $T/a.g6 > $T/mb.g6; lists $T/mb.g6 6 5 > $T/mb.m
    W="--omega 6 --alpha 5 --lo $((n-1-hi)) --hi $((n-1-lo))"
    $TO $T/gm $W $T/ma.g6 $T/mb.m > $T/y0.out 2>/dev/null; $TO $T/gm $W --ac-small 0 $T/ma.g6 $T/mb.m > $T/y1.out 2>/dev/null
    $TO $T/gm $W --ac-small 1 $T/ma.g6 $T/mb.m > $T/y2.out 2>/dev/null
    cmp -s $T/y0.out $T/y1.out && cmp -s $T/y0.out $T/y2.out && [ "$(grep -c '^COUNT .* 0$' $T/y0.out)" = 0 ] && same=$((same+1))
done < $T/six.txt
check "--ac-small: default, 0 and 1 give the same output (6 mirrored witness splits, with completions)" 6 "$same"
check "--ac-small 1 --check-inc on the delta=8 fixtures: no mismatch" 0 \
    "$($TO $T/gm --omega 5 --alpha 6 --lo 8 --hi 10 --ac-small 1 --check-inc $D/delta8_a.g6 $D/delta8_b.m > /dev/null 2>&1; echo $?)"

echo "glue_mac: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
