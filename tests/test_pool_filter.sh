#!/bin/bash
# Regression tests for src/pool_filter.c and src/kappa_core.h (pairs kappa; also used by the generator
# extend_range_k_i and by triple_kappa). Builds its own copies from the current source (plain and, if
# available, with AddressSanitizer), so binaries in use are never touched. Fixtures: tests/data/pool_filter/.
set -e
cd "$(dirname "$0")"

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

D=data/pool_filter
TK=data/triple_kappa
T=$(mktemp -d "${TMPDIR:-/tmp}/pool_filter_test_XXXXXX")
trap 'rm -rf $T' EXIT
SRC=${SRC:-../src/pool_filter.c}   # SRC=<other copy> points the test at a modified source
gcc -O3 -march=x86-64-v2 -Wall -o $TO $T/pf "$SRC"
ASAN=""
TO="timeout ${TEST_TIMEOUT:-120}"   # every program call is time-limited, so a broken build fails instead of hanging
if gcc -O1 -g -fsanitize=address -march=x86-64-v2 -o $T/pf_asan "$SRC" 2>/dev/null; then   # run through a wrapper that lifts a soft
    printf '#!/bin/bash\nulimit -Sv unlimited\nexec %q "$@"\n' $T/pf_asan > $T/pf_asan.sh   # ulimit -v (ASan reserves ~15 TB of
    chmod +x $T/pf_asan.sh; ASAN=$T/pf_asan.sh; fi                                           # address space; 2026-11-12)
field() { grep -oE "(^| )$1=[0-9]+\+?" | sed "s/.*$1=//"; }
triples() { paste -d' ' <(field kappa < "$1") <(field self_compatible < "$1") <(field maxmu < "$1"); }
A13="--kappa --complement-input --mu-cap 14 --omega 6 --alpha 5 --node-limit 50000000"
EQ20="--kappa --maxreg 6 --mu-cap 20 --omega 5 --alpha 6 --node-limit 50000000"

# 1. stored production results: order-13 ge A side (kappa' 5..43) and all eq order-20 B graphs
$TO $T/pf $A13 < $D/ge6_4_6_n13_a.m > $T/a13.out
check "ge A order 13 (37 graphs): kappa/self_compatible/maxmu = stored" same "$(triples $T/a13.out | cmp -s - $D/ge6_4_6_n13_a.expected && echo same || echo DIFFERENT)"
$TO $T/pf $EQ20 < $D/eq6_5_5_n20_b.m > $T/e20.out
check "eq B order 20 (331 graphs): kappa/self_compatible/maxmu = stored" same "$(triples $T/e20.out | cmp -s - $D/eq6_5_5_n20_b.expected && echo same || echo DIFFERENT)"
check "eq B order 20: max kappa 4 (= plain glue (5,20))" 4 "$(field kappa < $T/e20.out | sort -n | tail -1)"

# 2. soundness on real witnesses: order-14 neighbourhoods with exactly 4 non-neighbours -> kappa' >= 4
check "witness nbhds order 14: no kappa' below the true count 4" 0 \
    "$($TO $T/pf --kappa --complement-input --mu-cap 14 --omega 6 --alpha 5 < $TK/ge6_4_6_n14_witness_nbhds.m | field kappa | awk '$1<4' | wc -l)"

# 3. fast pair test == slow pair test (--check-compat exits 3 on any disagreement; --slow-compat gives the same output)
check "--check-compat (ge A 13): no mismatch" 0 "$($TO $T/pf $A13 --check-compat < $D/ge6_4_6_n13_a.m > /dev/null 2>&1; echo $?)"
check "--check-compat (eq B 20): no mismatch" 0 "$($TO $T/pf $EQ20 --check-compat < $D/eq6_5_5_n20_b.m > /dev/null 2>&1; echo $?)"
check "--slow-compat output == default (eq B 20)" same "$($TO $T/pf $EQ20 --slow-compat < $D/eq6_5_5_n20_b.m | cmp -s - $T/e20.out && echo same || echo DIFFERENT)"

# 4. --complement-input == complementing graph and masks by hand (independent decoder)
python3 - $D/ge6_4_6_n13_a.m > $T/a13c.m <<'PY'
import sys
for l in open(sys.argv[1]):
    f = l.split(); s = f[0]; n = ord(s[0]) - 63; bits = []
    for c in s[1:]: bits += [((ord(c) - 63) >> k) & 1 for k in range(5, -1, -1)]
    adj = [[0] * n for _ in range(n)]; t = 0
    for j in range(1, n):
        for i in range(j): adj[i][j] = adj[j][i] = bits[t]; t += 1
    out = [1 - adj[i][j] for j in range(1, n) for i in range(j)]; out += [0] * (-len(out) % 6)
    g = chr(63 + n) + ''.join(chr(63 + int(''.join(map(str, out[k:k + 6])), 2)) for k in range(0, len(out), 6))
    full = (1 << n) - 1
    print(' '.join([g] + [str(full & ~int(m)) for m in f[1:]]))
PY
$TO $T/pf --kappa --mu-cap 14 --omega 6 --alpha 5 --node-limit 50000000 < $T/a13c.m > $T/a13c.out
check "--complement-input == hand-complemented input" same "$(cmp -s <(triples $T/a13c.out) <(triples $T/a13.out) && echo same || echo DIFFERENT)"

# 5. worker mode: HIST == standalone histogram; --report-min; COUNT/DONE
$TO $T/pf 6 $D/eq6_5_5_n20_b.m $T/wk $EQ20 --report-min 3
check "worker HIST == standalone" "HIST 20 $(field kappa < $T/e20.out | sort -n | uniq -c | awk '{printf "%s%s:%s", (NR>1?" ":""), $2, $1}')" "$(grep '^HIST' $T/wk.g6)"
check "worker --report-min 3 lines" "$(field kappa < $T/e20.out | awk '$1>=3' | wc -l)" "$(grep -vcE '^(HIST|COUNT|DONE)' $T/wk.g6)"
check "worker DONE" "DONE 331" "$(grep '^DONE' $T/wk.g6)"

# 6. --print-masks: masklist = the input masks (before any complementing)
check "--print-masks reproduces the input lists" same "$(cmp -s <($TO $T/pf $A13 --print-masks < $D/ge6_4_6_n13_a.m | sed -E 's/^(\S+) .*masklist=(\S*).*/\1 \2/; s/,/ /g') <(sed 's/ *$//' $D/ge6_4_6_n13_a.m) && echo same || echo DIFFERENT)"

# 7. large multiplicities (order 3, (6,6) target, mu-cap 9: 8 rows x up to 9 copies) and memory safety
check "order 3 cap 9: kappa 67 (= triple_kappa's kappa column)" 67 "$(head -1 $TK/g65_n3_target66.m | $TO $T/pf --kappa --mu-cap 9 --omega 6 --alpha 6 | field kappa)"
if [ -n "$ASAN" ]; then
    check "ASan: order 3 cap 9" 67 "$(head -1 $TK/g65_n3_target66.m | $TO $ASAN --kappa --mu-cap 9 --omega 6 --alpha 6 2>&1 | field kappa)"
    check "ASan: ge A order 13 fixtures" same "$($ASAN $A13 < $D/ge6_4_6_n13_a.m 2>&1 | cmp -s - $T/a13.out && echo same || echo DIFFERENT)"
    check "ASan: eq B order 20 fixtures" same "$($ASAN $EQ20 < $D/eq6_5_5_n20_b.m 2>&1 | cmp -s - $T/e20.out && echo same || echo DIFFERENT)"
else
    echo "SKIP: AddressSanitizer not available"
fi

# 8. window mode (--t --lo --hi) soundness on real witnesses: for each of the 185 order-19 ge6_5_6 witnesses split at a
#    maximum-degree vertex u (tests/data/glue_mac/witness_splits_n19.txt), the non-neighbourhood B with t = deg(u) and
#    the witness's own degree range, and the complemented neighbourhood (target (6,5), t = |B|, window [18-max, 18-min]),
#    must never be PRUNE (PASS, or UNKNOWN at the node limit).
NAUTY=${NAUTY_DIR:-$HOME/nauty2_9_3}
GLUE=../bin/glue; K1=../data/K1/K1.g6; GP="--b-only-pruning --case2-pruning --precompute-masks --depth0-list"
bpr=0; apr=0; n=0
while read -r A B lo hi rows mrows w; do n=$((n+1))
    printf '%s\n' "$A" > $T/wa.g6; printf '%s\n' "$B" > $T/wb.g6
    na=$(( $(printf '%s' "$A" | head -c1 | od -An -tu1) - 63 )); nbw=$(( $(printf '%s' "$B" | head -c1 | od -An -tu1) - 63 ))
    $TO $GLUE 6 --omega 5 --alpha 6 $K1 $T/wb.g6 $T/wl.txt $GP > /dev/null 2>&1; grep -vE '^(COUNT|DONE)' $T/wl.txt > $T/wb.m
    $TO $T/pf --t $na --lo $lo --hi $hi --omega 5 --alpha 6 --node-limit 5000000 < $T/wb.m | grep -q 'result=PRUNE' && bpr=$((bpr+1))
    $NAUTY/complg -q < $T/wa.g6 > $T/wac.g6; $TO $GLUE 6 --omega 6 --alpha 5 $K1 $T/wac.g6 $T/wl2.txt $GP > /dev/null 2>&1; grep -vE '^(COUNT|DONE)' $T/wl2.txt > $T/wa.m
    $TO $T/pf --t $nbw --lo $((18-hi)) --hi $((18-lo)) --omega 6 --alpha 5 --node-limit 5000000 < $T/wa.m | grep -q 'result=PRUNE' && apr=$((apr+1))
done < data/glue_mac/witness_splits_n19.txt
check "window mode: no witness non-neighbourhood pruned (185)" "0/$n" "$bpr/$n"
check "window mode: no witness neighbourhood (complemented) pruned (185)" "0/$n" "$apr/$n"
# 9. the column-driven window search (default) and --old-search never disagree on a decided graph (PASS vs PRUNE)
$TO $T/pf --t 9 --lo 9 --hi 10 --omega 5 --alpha 6 --node-limit 5000000 < $D/ge6_5_5_n10_b_window.m | sed -E 's/.*result=(\S+).*/\1/' > $T/w_new
$TO $T/pf --t 9 --lo 9 --hi 10 --omega 5 --alpha 6 --node-limit 5000000 --old-search < $D/ge6_5_5_n10_b_window.m | sed -E 's/.*result=(\S+).*/\1/' > $T/w_old
check "window search: new and --old-search agree on every decided graph (100 B10)" 0 "$(paste -d' ' $T/w_new $T/w_old | grep -cE 'PASS PRUNE|PRUNE PASS' || true)"
check "window search: new search decides at least as many (100 B10)" yes "$([ $(grep -c UNKNOWN $T/w_new) -le $(grep -c UNKNOWN $T/w_old) ] && echo yes || echo no)"

# Hard A9 window cases (delta = 9 split, mirrored A side: --t 10, window [9,10], target (6,5)): 12 graphs that the
# old search left UNKNOWN at 1e9 nodes or decided slowly; the column-driven search decides all (2026-10-06 comparison
# on 189 UNKNOWNs: no decision ever flipped). Expected results recorded from that run.
check "window search: 12 hard A9 cases decided as recorded" "PASS PASS PASS PASS PRUNE PRUNE PRUNE PRUNE PRUNE PRUNE PRUNE PASS" "$($TO $T/pf --t 10 --lo 9 --hi 10 --omega 6 --alpha 5 --node-limit 1000000000 < $D/ge6_4_6_n9_a_window_hard.m | sed -E 's/.*result=([A-Z]+).*/\1/' | paste -sd' ')"

# --windows (2026-10-07): several windows in one pass (pair table built once) give exactly the separate runs' results
for w in 9:9:10 8:8:10 7:6:10; do IFS=: read -r t lo hi <<< "$w"
    $TO $T/pf --t $t --lo $lo --hi $hi --omega 5 --alpha 6 --node-limit 5000000 < $D/ge6_5_5_n10_b_window.m | sed -E "s/.*result=([A-Z]+).*/w$w=\1/" > $T/sep_$t.txt; done
paste -d' ' <(awk '{print $1}' $D/ge6_5_5_n10_b_window.m) $T/sep_9.txt $T/sep_8.txt $T/sep_7.txt > $T/sep.txt
$TO $T/pf --windows 9:9:10,8:8:10,7:6:10 --omega 5 --alpha 6 --node-limit 5000000 < $D/ge6_5_5_n10_b_window.m | sed -E 's/ masks=[0-9]+//; s/ t=[0-9.]+$//' > $T/one.txt
check "--windows: same verdicts as three separate runs (100 B10)" same "$(cmp -s $T/sep.txt $T/one.txt && echo same)"
check "--windows with --t is refused" 1 "$($TO $T/pf --windows 9:9:10 --t 9 --lo 9 --hi 10 --omega 5 --alpha 6 < $D/ge6_5_5_n10_b_window.m > /dev/null 2>&1; echo $?)"

# Bulk pair table (2026-10-11, default; --no-bulk-compat = the per-pair compat_fast): identical verdicts, kappa values
# and node counts, and every pair equal to the direct test (--check-compat compares each pair with compat_slow)
$TO $T/pf --windows 9:9:10,8:8:10,7:6:10 --omega 5 --alpha 6 --node-limit 5000000 --no-bulk-compat < $D/ge6_5_5_n10_b_window.m | sed -E 's/ t=[0-9.]+$//' > $T/nb.txt
$TO $T/pf --windows 9:9:10,8:8:10,7:6:10 --omega 5 --alpha 6 --node-limit 5000000 < $D/ge6_5_5_n10_b_window.m | sed -E 's/ t=[0-9.]+$//' > $T/bk.txt
check "bulk pair table: --windows verdicts = per-pair table (100 B10)" same "$(cmp -s $T/nb.txt $T/bk.txt && echo same)"
check "bulk pair table: 12 hard A9 cases (target (6,5)) decided as recorded" "PASS PASS PASS PASS PRUNE PRUNE PRUNE PRUNE PRUNE PRUNE PRUNE PASS" "$($TO $T/pf --t 10 --lo 9 --hi 10 --omega 6 --alpha 5 --node-limit 1000000000 < $D/ge6_4_6_n9_a_window_hard.m | sed -E 's/.*result=([A-Z]+).*/\1/' | paste -sd' ')"
head -n 40 $D/ge6_5_5_n10_b_window.m | $TO $T/pf --kappa --mu-cap 12 --omega 5 --alpha 6 --node-limit 5000000 --no-bulk-compat > $T/knb.txt
head -n 40 $D/ge6_5_5_n10_b_window.m | $TO $T/pf --kappa --mu-cap 12 --omega 5 --alpha 6 --node-limit 5000000 > $T/kbk.txt
check "bulk pair table: kappa lines (kappa, self_compatible, maxmu, nodes) = per-pair table (40 B10)" same "$(cmp -s $T/knb.txt $T/kbk.txt && echo same)"
check "bulk pair table: every pair equals the direct test (--check-compat, 100 B10, B and mirrored A)" "0 0" "$($TO $T/pf --windows 9:9:10 --omega 5 --alpha 6 --check-compat < $D/ge6_5_5_n10_b_window.m > /dev/null 2>&1; echo $?) $($TO $T/pf --t 10 --lo 9 --hi 10 --omega 6 --alpha 5 --node-limit 1000000 --check-compat < $D/ge6_4_6_n9_a_window_hard.m > /dev/null 2>&1; echo $?)"

echo "pool_filter: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
