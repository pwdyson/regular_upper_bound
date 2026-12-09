#!/bin/bash
# test_pool_filter_posdeg.sh (2026-12-01; R(4,6) pilot, TODO) -- pool_filter --pos-degrees (each position's degree in
# the A graph within [T - N(s-1,t-1), N(s-2,t) - 1]: row sizes, size totals, --a-degrees):
# (1) = tests/window_ref.py --posdeg PLO PHI, the interval worked out here by hand from the Ramsey numbers (not from
#     pool_filter's table): classical (3,5) [A a (2,5)-graph: PHI = N(1,5) - 1 = 0, PLO = T - N(2,4) = T - 4], classical
#     (4,4) [PHI = N(2,4) - 1 = 3, PLO = T - N(3,3) = T - 6] and the ge family's (3,5) and (4,4) [N_ge(1,5) = 1,
#     N_ge(2,4) = 4, N_ge(3,3) = 6: the same intervals]; windows with T = 3..5 (T = 5 bites at (4,4)), three modes
#     (plain; twin limits + demand bounds + triples; twin limits + demand bounds + --a-degrees);
#     not vacuous: PASS without --pos-degrees -> PRUNE with it occurs;
# (2) sound at scale: the sides of three (4,6,35)-graphs (fixture) with their own windows (complement, target (6,4):
#     [max(0, T - 14), min(T - 1, 17)]) never PRUNE with --pos-degrees, default and big builds, strongest mode; the size
#     cut removes rows there (stderr count > 0).
# Without the flag nothing changes: tests/test_window_ref.sh, test_pool_filter.sh, test_pool_filter_large_rows.sh.
# SRC=<other pool_filter.c> / WC=<other window_core.h> test other copies (mutants). About 5 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}
T=$(mktemp -d "${TMPDIR:-/tmp}/pfposdeg_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/kappa_core.h ../src/rows_core.h $T/; cp "${WC:-../src/window_core.h}" $T/window_core.h; cp "${SRC:-../src/pool_filter.c}" $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -I$T -o $T/pf $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -I$T -DMAXW_TRI=2048 -o $T/pfbig $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
TO="timeout ${TEST_TIMEOUT:-1200}"
# (1) brute force; instances: every graph of orders 4-5 with B + u clean, at most MAXR rows
ok=0; tot=0; bite=0; np=0; nr=0
for spec in "classical 3 5" "classical 4 4" "ge 3 5" "ge 4 4"; do set -- $spec; fam=$1 om=$2 al=$3
    for n in 4 5; do $N/geng -q $n; done > $T/all.g6
    if [ $fam = classical ]; then mr=99; cl=--classical; python3 -I classical_rows_ref.py $om $al < $T/all.g6 > $T/ra.txt
    else mr=6; cl=; $T/gm --omega $om --alpha $al --list-rows $T/all.g6 2>/dev/null | awk 'NF > 1 && NF <= 33' | python3 -I window_triple_ref.py $om $al 6 3 --bu-clean > $T/ra.txt; fi
    for win in 3:2:4 4:3:5 4:4:5 5:5:6 5:4:6; do IFS=: read t lo hi <<< "$win"
        if [ $om = 3 ]; then phi=0; plo=$((t - 4)); else phi=3; [ $phi -gt $((t - 1)) ] && phi=$((t - 1)); plo=$((t - 6)); fi
        [ $plo -lt 0 ] && plo=0
        maxr=33; [ $t -ge 5 ] && maxr=16
        awk -v m=$maxr 'NF > 1 && NF <= m' $T/ra.txt > $T/r.txt
        for mode in plain tri adeg; do tot=$((tot+1))
            case $mode in plain) ra=""; pa="";; tri) ra="--mu 4 --triple"; pa="--mu-window --mu-window-cap 4 --demand-bounds --triple-prop";;
                         adeg) ra="--mu 4 --adeg"; pa="--mu-window --mu-window-cap 4 --demand-bounds --a-degrees";; esac
            $TO python3 -I window_ref.py $om $al $mr $t $lo $hi $ra --posdeg $plo $phi < $T/r.txt > $T/ref.txt
            $T/pf --windows $win --omega $om --alpha $al $cl --mu-cap 4 --node-limit 50000000 $pa --pos-degrees < $T/r.txt 2>/dev/null \
                | awk '{print $1, $3}' | sed "s/w$t:$lo:$hi=//" > $T/c.txt
            $T/pf --windows $win --omega $om --alpha $al $cl --mu-cap 4 --node-limit 50000000 $pa < $T/r.txt 2>/dev/null \
                | awk '{print $1, $3}' | sed "s/w$t:$lo:$hi=//" > $T/c0.txt
            [ -s $T/ref.txt ] && cmp -s $T/ref.txt $T/c.txt && ok=$((ok+1))
            np=$((np + $(grep -c PASS $T/ref.txt || true))); nr=$((nr + $(grep -c PRUNE $T/ref.txt || true)))
            bite=$((bite + $(paste -d' ' $T/c0.txt $T/c.txt | awk '$2 == "PASS" && $4 == "PRUNE"' | wc -l)))
        done; done; done
check "--pos-degrees = brute force window_ref.py --posdeg ($tot family/target/window/mode cases)" "$tot/$tot" "$ok/$tot"
check "not vacuous: PASS and PRUNE occur; PASS -> PRUNE with --pos-degrees occurs" "yes yes yes" \
    "$([ $np -gt 20 ] && echo yes) $([ $nr -gt 20 ] && echo yes) $([ $bite -gt 0 ] && echo yes)"
# (2) (4,6,35) sides (as test_pool_filter_large_rows.sh (4))
python3 -I - data/r46_35_sample3.g6 $T <<'EOF'
import sys
def rd(s):
    n = ord(s[0]) - 63; bits = []
    for c in s[1:]: bits += [((ord(c) - 63) >> k) & 1 for k in range(5, -1, -1)]
    adj = [[0] * n for _ in range(n)]; t = 0
    for j in range(1, n):
        for i in range(j):
            if bits[t]: adj[i][j] = adj[j][i] = 1
            t += 1
    return adj
def g6(adj):
    n = len(adj); bits = [adj[i][j] for j in range(1, n) for i in range(j)]
    bits += [0] * (-len(bits) % 6)
    return chr(n + 63) + ''.join(chr(63 + int(''.join(map(str, bits[k:k + 6])), 2)) for k in range(0, len(bits), 6))
out = open(sys.argv[2] + '/sides.txt', 'w')
for line in open(sys.argv[1]):
    a = rd(line.split()[0]); n = len(a); deg = [sum(r) for r in a]
    lo, hi = n - 1 - max(deg), n - 1 - min(deg)
    seen = set()
    for u in range(n):
        if deg[u] in seen: continue
        seen.add(deg[u]); A = [v for v in range(n) if a[u][v]]
        out.write(f"{g6([[a[x][y] for y in A] for x in A])} {n - 1 - deg[u]} {lo} {hi}\n")
EOF
CL="--compute-rows --complement-graph --classical --omega 6 --alpha 4"
STRONG="--mu-cap 8 --mu-window --mu-window-cap 8 --demand-bounds --triple-prop --a-degrees --struct-test --struct-root-fast --pos-degrees --node-limit 200000"
nside=0; bad=0; cut=0
while read -r g t lo hi; do nside=$((nside+1))
    for b in pf pfbig; do
        v=$(printf '%s\n' "$g" | $TO $T/$b $CL --windows $t:$lo:$hi $STRONG 2> $T/err.txt | awk '{print $3}')
        case "$v" in *PRUNE*|"") bad=$((bad+1)); echo "  $b PRUNE or no output: $g $t:$lo:$hi ($v)";; esac
        c=$(grep -o 'pos-degrees: [0-9]* rows' $T/err.txt | awk '{print $2}'); cut=$((cut + ${c:-0}))
    done
done < $T/sides.txt
check "(4,6,35) sides never PRUNE with --pos-degrees ($nside sides, both builds, strongest mode)" "0" "$bad"
check "not vacuous: the size cut removed rows on those sides" "yes" "$([ $cut -gt 0 ] && echo yes)"
echo "pool_filter --pos-degrees: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
