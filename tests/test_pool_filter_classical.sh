#!/bin/bash
# test_pool_filter_classical.sh (2026-12-01; the R(4,6) / R(5,5) pilots, TODO) -- pool_filter --classical (no regular
# size forbidden: classical Ramsey targets, only the OMEGA-clique and the ALPHA-independent set count):
# (1) rows: --compute-rows --classical = tests/classical_rows_ref.py (every subset, from the definition) on every graph of
#     orders 3-6 with B + u clean, targets (3,4), (3,5), (4,4), (4,5); not vacuous: rows exist, and the default mode
#     (regular sizes >= 6 forbidden) gives different kappa / mu lines somewhere;
# (2) window verdicts: --windows T:LO:HI --classical = tests/window_ref.py with MINREG 99 (classical) on those rows,
#     targets (3,5) orders 4-6, (4,5) and (4,4) orders 4-5, six windows (3:3:3, 4:4:4, 4:4:5 refute: classical rows are
#     permissive, the wider ones nearly always pass), three modes (plain; twin limits + demand bounds; + triples); not
#     vacuous: PASS and PRUNE both occur;
# (3) sound on real Ramsey graphs: the non-neighbourhood of a vertex of the Paley graph of order 17 (a (4,4)-graph,
#     every degree 8) passes W(8; 8, 8), and of the circulant C13(1,5) (a (3,5)-graph, every degree 4) passes W(4; 4, 4),
#     in the strongest mode (twin limits, demand bounds, triples, A-degrees, structure test); their actual rows are
#     among the computed rows.
# Every classical twin-limit call has a cap (--mu-cap / --mu-window-cap): uncapped (18) the (4,5) kappa ran > 35 min.
# SRC=<other pool_filter.c> tests another copy (mutants). About 5 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}
T=$(mktemp -d "${TMPDIR:-/tmp}/pfclassical_test_XXXXXX"); trap 'rm -rf $T' EXIT
cp ../src/kappa_core.h ../src/rows_core.h ../src/window_core.h $T/; cp "${SRC:-../src/pool_filter.c}" $T/pool_filter.c
gcc -O3 -march=x86-64-v2 -I$T -o $T/pf $T/pool_filter.c
TO="timeout ${TEST_TIMEOUT:-1200}"
# masks per graph from pool_filter's --kappa --print-masks line ("<g6> masks=.. ... masklist=a,b,c")
pfrows() { awk '{ml = ""; for (i = 2; i <= NF; i++) if ($i ~ /^masklist=/) { ml = substr($i, 10); gsub(/,/, " ", ml) }
                 print $1 (ml == "" ? "" : " " ml)}'; }
# (1) rows
okr=0; totr=0; nrows=0; differ=0
for tgt in "3 4" "3 5" "4 4" "4 5"; do set -- $tgt; totr=$((totr+1))
    for n in 3 4 5 6; do $N/geng -q $n; done > $T/all.g6
    python3 -I classical_rows_ref.py $1 $2 < $T/all.g6 > $T/ref.txt
    awk '{print $1}' $T/ref.txt > $T/bu.g6                      # B + u clean graphs (pool_filter assumes it)
    $T/pf --compute-rows --kappa --print-masks --omega $1 --alpha $2 --classical --mu-cap 4 < $T/bu.g6 2>/dev/null > $T/pfk.txt
    pfrows < $T/pfk.txt > $T/pfr.txt
    # graphs with no row: no pool_filter line; the reference prints the bare g6
    awk 'FILENAME == ARGV[1] {have[$1] = 1; print; next} !($1 in have) {print $1}' $T/pfr.txt $T/bu.g6 | sort > $T/c.txt
    sort $T/ref.txt > $T/r.txt
    [ -s $T/r.txt ] && cmp -s $T/r.txt $T/c.txt && okr=$((okr+1))
    nrows=$((nrows + $(awk '{n += NF - 1} END {print n + 0}' $T/ref.txt)))
    $T/pf --compute-rows --kappa --print-masks --omega $1 --alpha $2 --mu-cap 4 < $T/bu.g6 2>/dev/null > $T/pfk6.txt
    cmp -s $T/pfk.txt $T/pfk6.txt || differ=$((differ+1))
done
check "--compute-rows --classical = brute force ($totr targets, orders 3-6, B + u clean)" "$totr/$totr" "$okr/$totr"
check "not vacuous: > 1000 rows; the default mode differs for some target" "yes yes" \
    "$([ $nrows -gt 1000 ] && echo yes) $([ $differ -gt 0 ] && echo yes)"
# (2) window verdicts
ok=0; tot=0; npass=0; nprune=0
for spec in "3 5 4 6" "4 5 4 5" "4 4 4 5"; do set -- $spec; om=$1 al=$2
    for n in $(seq $3 $4); do $N/geng -q $n; done > $T/all.g6
    python3 -I classical_rows_ref.py $om $al < $T/all.g6 | awk 'NF > 1 && NF <= 33' > $T/rows.txt
    for win in 3:2:4 4:3:5 3:3:6 3:3:3 4:4:4 4:4:5; do IFS=: read t lo hi <<< "$win"
        for mode in plain mu tri; do tot=$((tot+1))
            case $mode in plain) ra=""; pa="";; mu) ra="--mu 4"; pa="--mu-window --mu-window-cap 4 --demand-bounds";;
                         tri) ra="--mu 4 --triple"; pa="--mu-window --mu-window-cap 4 --demand-bounds --triple-prop";; esac
            $TO python3 -I window_ref.py $om $al 99 $t $lo $hi $ra < $T/rows.txt > $T/ref.txt
            $T/pf --windows $win --omega $om --alpha $al --classical --node-limit 50000000 $pa < $T/rows.txt 2>/dev/null \
                | awk '{print $1, $3}' | sed "s/w$t:$lo:$hi=//" > $T/c.txt
            [ -s $T/ref.txt ] && cmp -s $T/ref.txt $T/c.txt && ok=$((ok+1))
            npass=$((npass + $(grep -c PASS $T/ref.txt || true))); nprune=$((nprune + $(grep -c PRUNE $T/ref.txt || true)))
        done; done; done
check "window test --classical = brute force MINREG 99 ($tot target/window/mode cases)" "$tot/$tot" "$ok/$tot"
check "not vacuous: PASS and PRUNE occur" "yes yes" "$([ $npass -gt 50 ] && echo yes) $([ $nprune -gt 50 ] && echo yes)"
# (3) real Ramsey graphs: B = non-neighbourhood of vertex 0 (g6), and the actual rows (neighbourhoods in B of the
#     neighbours of 0) as masks
python3 -I - "$T" <<'EOF'
import sys
d = sys.argv[1]
def g6(adj):
    n = len(adj); bits = [adj[i][j] for j in range(1, n) for i in range(j)]
    bits += [0] * (-len(bits) % 6)
    return chr(n + 63) + ''.join(chr(63 + int(''.join(map(str, bits[k:k + 6])), 2)) for k in range(0, len(bits), 6))
for name, n, conn in (("paley17", 17, {1, 2, 4, 8, 9, 13, 15, 16}), ("c13", 13, {1, 5, 8, 12})):
    a = lambda i, j: (i - j) % n in conn
    B = [v for v in range(1, n) if not a(0, v)]; A = [v for v in range(1, n) if a(0, v)]
    with open(f"{d}/{name}.g6", "w") as f: f.write(g6([[int(a(x, y)) for y in B] for x in B]) + "\n")
    with open(f"{d}/{name}.rows", "w") as f:
        f.write(" ".join(str(sum(1 << i for i, b in enumerate(B) if a(x, b))) for x in A) + "\n")
EOF
STRONG="--mu-cap 8 --mu-window --mu-window-cap 8 --demand-bounds --triple-prop --a-degrees --struct-test"
for spec in "paley17 4 4 8:8:8" "c13 3 5 4:4:4"; do set -- $spec
    v=$($T/pf --compute-rows --classical --omega $2 --alpha $3 --windows $4 $STRONG < $T/$1.g6 2>/dev/null | awk '{print $3}')
    check "$1: the vertex's non-neighbourhood passes W($4) --classical, strongest mode" "w$4=PASS" "$v"
    got=$($T/pf --compute-rows --kappa --print-masks --classical --mu-cap 8 --omega $2 --alpha $3 < $T/$1.g6 2>/dev/null | pfrows | cut -d' ' -f2-)
    miss=$(for m in $(cat $T/$1.rows); do echo " $got " | grep -q " $m " || echo $m; done | wc -l)
    check "$1: its actual rows are all admissible rows" "0" "$miss"
done
echo "pool_filter --classical: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
