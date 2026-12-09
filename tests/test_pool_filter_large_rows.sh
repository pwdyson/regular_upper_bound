#!/bin/bash
# test_pool_filter_large_rows.sh (2026-12-01; R(4,6) pilot, TODO) -- pool_filter on sides with many rows:
# (1) --a-degrees without triple tables reads the pair bits from the kept planes (no nm^2 PB table): on an order-14
#     classical (3,6) side (11,614 rows) its peak RSS is within 40 MB of --triple-prop's (the old code added ~131 MB:
#     PB, an unchecked malloc that segfaulted under ulimit -v on a 66,600-row side), with the same verdict line;
# (2) the compile-time switch -DMAXW_TRI=2048 (bin/pool_filter_bigrows) changes nothing at <= 4,096 rows: the same
#     output lines as the default build on (3,6) sides of orders 11-12 (classical, target (6,4) in the complement) in
#     four modes (plain; twin limits + demand bounds; + triples + A-degrees; + structure root check);
# (3) above 4,096 rows the big build builds the triple tables (its structure root check runs: "struct root: 1 windows")
#     where the default build skips it ("0 windows");
# (4) sound at scale: for three of McKay's (4,6,35)-graphs (fixture), one vertex of each degree d: the complement of
#     its neighbourhood with 34 - d positions and the graph's own degree window (in the complement) is never PRUNE --
#     default and big builds, strongest mode (twin limits, demand bounds, triples, A-degrees, structure root check);
#     sides up to ~39k rows, so the big build's triple tables are exercised.
# SRC=<other pool_filter.c> / WC=<other window_core.h> test other copies (mutants). About 5 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/pflarge_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/kappa_core.h ../src/rows_core.h $T/; cp "${WC:-../src/window_core.h}" $T/window_core.h; cp "${SRC:-../src/pool_filter.c}" $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -I$T -o $T/pf $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -I$T -DMAXW_TRI=2048 -o $T/pfbig $T/pool_filter.c
TO="timeout ${TEST_TIMEOUT:-1200}"
R36=data/r36_sample_o11_14.g6; R46=data/r46_35_sample3.g6
CL="--compute-rows --complement-graph --classical --omega 6 --alpha 4"
# (1) --a-degrees memory
awk 'length($1) > 0 && substr($1, 1, 1) == "M"' $R36 | head -1 > $T/o14.g6   # order 14 ("M" = 14 + 63)
for x in --triple-prop --a-degrees; do
    /usr/bin/time -f "%M" -o $T/rss$x $TO $T/pf $CL --windows 25:22:24 --mu-cap 4 --node-limit 100000 $x < $T/o14.g6 2>/dev/null \
        | awk '{print $1, $2, $3}' > $T/v$x; done
d=$(( $(cat $T/rss--a-degrees) - $(cat $T/rss--triple-prop) ))
check "--a-degrees: no nm^2 pair-bit table (peak RSS - --triple-prop's < 40 MB; old code ~131 MB)" "yes" "$([ $d -lt 40000 ] && echo yes || echo "no ($d KB)")"
check "--a-degrees: same verdict line as --triple-prop on that side" "same" "$(cmp -s $T/v--a-degrees $T/v--triple-prop && echo same || echo differ)"
# (2) default = big build at <= 4,096 rows
awk 'substr($1, 1, 1) == "J" || substr($1, 1, 1) == "K"' $R36 > $T/small.g6   # orders 11, 12
ok=0; tot=0
for mode in "" "--mu-window --mu-window-cap 8 --demand-bounds" "--mu-window --mu-window-cap 8 --demand-bounds --triple-prop --a-degrees" \
            "--mu-window --mu-window-cap 8 --demand-bounds --triple-prop --a-degrees --struct-test --struct-root-fast"; do
    for win in 27:22:24 28:21:24; do tot=$((tot+1))
        $TO $T/pf $CL --windows $win --mu-cap 8 --node-limit 200000 $mode < $T/small.g6 2>/dev/null | sed 's/ t=[0-9.]*//' > $T/a.txt
        $TO $T/pfbig $CL --windows $win --mu-cap 8 --node-limit 200000 $mode < $T/small.g6 2>/dev/null | sed 's/ t=[0-9.]*//' > $T/b.txt
        [ -s $T/a.txt ] && cmp -s $T/a.txt $T/b.txt && ok=$((ok+1))
    done; done
check "-DMAXW_TRI=2048 = default build at <= 4,096 rows ($tot mode/window cases, $(grep -c . $T/small.g6) sides)" "$tot/$tot" "$ok/$tot"
# (3) > 4,096 rows: triple tables only in the big build
awk 'substr($1, 1, 1) == "L"' $R36 | head -1 > $T/o13.g6   # order 13: 6,464 rows
SR="--mu-cap 8 --struct-test --struct-root-fast --triple-prop --node-limit 1000 --windows 26:22:24"
a=$($TO $T/pf $CL $SR < $T/o13.g6 2>&1 >/dev/null | grep -o 'struct root: [0-9]* windows')
b=$($TO $T/pfbig $CL $SR < $T/o13.g6 2>&1 >/dev/null | grep -o 'struct root: [0-9]* windows')
check "6,464 rows: structure root check skipped by the default build, run by the big build" \
    "struct root: 0 windows / struct root: 1 windows" "$a / $b"
# (4) soundness on the sides of real (4,6,35)-graphs
python3 -I - $R46 $T <<'EOF'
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
    lo, hi = n - 1 - max(deg), n - 1 - min(deg)           # degree window of the complement
    seen = set()
    for u in range(n):
        if deg[u] in seen: continue
        seen.add(deg[u]); A = [v for v in range(n) if a[u][v]]
        out.write(f"{g6([[a[x][y] for y in A] for x in A])} {n - 1 - deg[u]} {lo} {hi}\n")
EOF
STRONG="--mu-cap 8 --mu-window --mu-window-cap 8 --demand-bounds --triple-prop --a-degrees --struct-test --struct-root-fast --node-limit 200000"
nside=0; bad=0; big=0
while read -r g t lo hi; do nside=$((nside+1))
    for b in pf pfbig; do
        v=$(printf '%s\n' "$g" | $TO $T/$b $CL --windows $t:$lo:$hi $STRONG 2>/dev/null | awk '{print $2, $3}')
        case "$v" in *PRUNE*|"") bad=$((bad+1)); echo "  $b PRUNE or no output: $g $t:$lo:$hi ($v)";; esac
        nm=${v%% *}; nm=${nm#masks=}
        if [ $b = pfbig ] && [ "${nm:-0}" -gt 4096 ] 2>/dev/null; then big=$((big+1)); fi
    done
done < $T/sides.txt
check "(4,6,35) sides never PRUNE ($nside sides, both builds, strongest mode)" "0" "$bad"
check "not vacuous: some of those sides have > 4,096 rows" "yes" "$([ $big -gt 0 ] && echo yes)"
echo "pool_filter large rows: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
