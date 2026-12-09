#!/bin/bash
# extend_range_k_i --window-seeds / --window-all-cases / --window-case-table and per-case refutations passed parent ->
# child (2026-10-17, TODO plan G: the T_ge(6,6) <= 33 certificate's seed stage). 30 spread complemented ge6_5_6_n11 seeds,
# cases 19, 18, 17 at order 33 (the plan's cases), window node limit 1e4, kappa >= 14 at orders 11-12 (low, so that
# children reach the window test and inherit refuted cases). The table: every distinct order-10 deletion of the seeds,
# window-tested with --window-seeds --window-all-cases.
# (1) the table has every applicable case tested (no '.'), and verify_window_log.sh confirms it (0 disagreements);
# (2) graphs written with the table + seed test are a subset of those with the seed test alone, which are a subset of
#     those without either; every deletion lookup finds its graph; the table drops some seeds untested; D cases occur at
#     orders 11 and 12;
# (3) the full log of the table run is confirmed by verify_window_log.sh --source TABLE --require-d: every D case has a
#     one-vertex deletion whose line refutes it, every decided case re-checked by pool_filter;
# (4) 3 threads write the same graphs and log lines as 1;
# (5) a table written in other labellings (each graph relabelled at random) gives the same graphs (the table is
#     re-canonicalised on load);
# (6) a forged D (an unrefuted case turned into D) is caught by --require-d; the options are refused without
#     --window-prune.
# (7) seeds with no depth-0 row get a record (kappa=0, all K) and it verifies;
# (8) a nested table (I codes) as the seeds' table: D cases resting on I lines are confirmed;
# (9) --window-table-subgraphs: graphs written are a subset, and the record verifies with --subgraph-order 10.
# SRC=<other extend_range_k_i.c> or VERIFY=<other verify_window_log.sh> tests another copy (mutants). About 2 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}; NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/skylake_threads}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/wct_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -I$NB -I../src -o $T/erk "${SRC:-../src/extend_range_k_i.c}" $NB/nauty.a -lm 2>/dev/null
gcc -O3 -march=x86-64-v2 -I../src -o $T/pf ../src/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
export PF_BIN=$T/pf GM_BIN=$T/gm LABELG_BIN=$N/labelg
TO="timeout ${TEST_TIMEOUT:-900}"; VERIFY=${VERIFY:-../scripts/verify_window_log.sh}
ulimit -v 4000000
cat data/seeds/ge6_5_6_n11_nr4490000_1234.g6 | cut -d' ' -f1 | head -30 | $N/complg -q > $T/seeds.g6   # fixture = awk 'NR % 4490000 == 1234' of the unsorted ge6_5_6_n11 (2026-11-07)
python3 -I ../scripts/g6_deletions.py --g6-only < $T/seeds.g6 | $N/labelg -q 2>/dev/null | sort -u > $T/del10.g6
C="--omega 6 --alpha 5 --skip-base-check --prune-depth0 --kappa-colour-clique --kappa-cap 20 --no-masks --window-prune 19,18,17 --window-order 33 --window-node-limit 10000"
V="--order 33 --cases 19,18,17 --node-limit 1000000"
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/del10.g6 $T/tab --to 10 --kappa-min-at 10:14 --kappa-prune-from 10 $C --window-prune-from 10 \
    --window-seeds --window-all-cases --window-log $T/table.log > $T/tab.err 2>&1
out=$($TO bash $VERIFY $T/table.log $V 2>&1 | tail -1 || true)
check "table: one line per order-10 graph ($(wc -l < $T/del10.g6)), no case left untested, verified with 0 disagreements" "$(wc -l < $T/del10.g6) 0 0" \
    "$(wc -l < $T/table.log) $(grep -c 'cases=[^ ]*\.' $T/table.log) $(sed -n 's/.*, \([0-9]*\) disagreements/\1/p' <<< "$out")"
S="$C --window-prune-from 11 --to 12 --save-from 12 --kappa-min-at 11:14,12:14 --kappa-prune-from 11"
S="$S --window-case-table-family L=20"   # 2026-11-17 S5b: a text table must declare its family (made here at the default L 20)
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/seeds.g6 $T/a $S > $T/a.err 2>&1
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/seeds.g6 $T/b $S --window-seeds > $T/b.err 2>&1
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/seeds.g6 $T/c $S --window-seeds --window-case-table $T/table.log --window-log $T/c.log > $T/c.err 2>&1
g() { grep "^12 " $T/$1.g6 | cut -d' ' -f2 | sort; }
sub() { [ -z "$(comm -23 <(g $1) <(g $2))" ] && echo yes; }
miss=$(sed -n 's/.*lookups found, \([0-9]*\) missing.*/\1/p' $T/c.err); drop=$(sed -n 's/.* missing; \([0-9]*\) inputs dropped.*/\1/p' $T/c.err)
check "table + seed test written <= seed test <= neither; 0 lookups missing; table drops seeds; D at orders 11 and 12" \
    "yes yes 0 yes yes yes" \
    "$(sub c b) $(sub b a) $miss $([ "${drop:-0}" -gt 0 ] && echo yes) $(grep -q '^11 .*:D' $T/c.log && echo yes) $(grep -q '^12 .*:D' $T/c.log && echo yes)"
out=$($TO bash $VERIFY $T/c.log $V --source $T/table.log --require-d 2>&1 || true)
check "full log with the table: --require-d verification, D cases confirmed, 0 disagreements" "yes 0" \
    "$(grep -q 'D cases: [1-9][0-9]* confirmed by a deletion.s line, 0 unchecked' <<< "$out" && echo yes) $(tail -1 <<< "$out" | sed -n 's/.*, \([0-9]*\) disagreements/\1/p')"
OMP_NUM_THREADS=3 $TO $T/erk 6 $T/seeds.g6 $T/c3 $S --window-seeds --window-case-table $T/table.log --window-log $T/c3.log > /dev/null 2>&1
check "3 threads: same graphs and log lines as 1" "same same" \
    "$(cmp -s <(g c) <(g c3) && echo same) $(cmp -s <(sort $T/c.log) <(sort $T/c3.log) && echo same)"
python3 -I - $T/table.log > $T/table_shuf.log <<'EOF'
import sys, random
sys.path.insert(0, '../scripts'); from g6_deletions import g6_decode, g6_encode
random.seed(7)
for l in open(sys.argv[1]):
    f = l.split(); n, adj = g6_decode(f[1]); p = list(range(n)); random.shuffle(p)
    f[1] = g6_encode(n, [[adj[p[i]][p[j]] for j in range(n)] for i in range(n)]); print(' '.join(f))
EOF
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/seeds.g6 $T/d $S --window-seeds --window-case-table $T/table_shuf.log > $T/d.err 2>&1
check "table in random labellings (some lines changed): same graphs, 0 lookups missing" "yes same 0" \
    "$(cmp -s $T/table.log $T/table_shuf.log || echo yes) $(cmp -s <(g c) <(g d) && echo same) $(sed -n 's/.*lookups found, \([0-9]*\) missing.*/\1/p' $T/d.err)"
r=$(grep -n 'decision=kept' $T/c.log | grep -E ':(U|P)' | head -1 | cut -d: -f1)
sed -E "${r}s/cases=([0-9]+):[UP]/cases=\1:D/" $T/c.log > $T/forged.log
rc=0; $TO bash $VERIFY $T/forged.log $V --source $T/table.log --require-d > /dev/null 2>&1 || rc=$?
rc1=0; $T/erk 6 $T/seeds.g6 $T/x $S --window-case-table $T/table.log --window-prune-from 11 > /dev/null 2>&1 || true
rc1=0; $T/erk 6 $T/seeds.g6 $T/x --omega 6 --alpha 5 --to 12 --skip-base-check --kappa-min 14 --kappa-prune-from 11 --window-seeds > /dev/null 2>&1 || rc1=$?
check "forged D caught by --require-d; --window-seeds without --window-prune refused" "1 1" "$rc $rc1"
# (7) seeds with no depth-0 row (5 of the 324 order-19 witnesses, complemented: none has a row at (6,6)) get a record each
head -5 $DATA/ge6_5_6/ge6_5_6_n19.g6 | cut -d' ' -f1 | $N/complg -q > $T/norow.g6
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/norow.g6 $T/nr --omega 6 --alpha 5 --to 19 --skip-base-check --prune-depth0 --kappa-min-at 19:14 \
    --kappa-prune-from 19 --kappa-cap 20 --no-masks --window-prune 15,14 --window-order 40 --window-prune-from 19 --window-seeds \
    --window-nested --window-log $T/nr.log > /dev/null 2>&1
out=$($TO bash $VERIFY $T/nr.log --order 40 --cases 15,14 2>&1 || true)
check "seeds without a depth-0 row: one record each (kappa=0, all K, pruned), verified (0 disagreements)" "5 5 0" \
    "$(wc -l < $T/nr.log) $(grep -c 'kappa=0 cases=15:K,14:K decision=pruned' $T/nr.log) $(tail -1 <<< "$out" | sed -n 's/.*, \([0-9]*\) disagreements/\1/p')"
# (8) a nested table (case 17 tested, 18 / 19 logged I) as the seeds' table: D cases resting on I lines are confirmed
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/del10.g6 $T/tabn --to 10 --kappa-min-at 10:14 --kappa-prune-from 10 $C --window-prune-from 10 \
    --window-seeds --window-nested --window-log $T/tablen.log > /dev/null 2>&1
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/seeds.g6 $T/cn $S --window-seeds --window-nested --window-case-table $T/tablen.log --window-log $T/cn.log > /dev/null 2>&1
out=$($TO bash $VERIFY $T/cn.log $V --source $T/tablen.log --require-d 2>&1 || true)
check "nested table (I codes) as the case table: every D confirmed, 0 disagreements" "yes 0" \
    "$(grep -q ':I' $T/tablen.log && grep -q ':D' $T/cn.log && echo yes) $(tail -1 <<< "$out" | sed -n 's/.*, \([0-9]*\) disagreements/\1/p')"
# (9) --window-table-subgraphs: orders 12-13 OR in every order-10 induced subgraph's table entry; written graphs a subset
#     of those without it, lookups made, and the record verifies with --subgraph-order 10 (every D confirmed)
OMP_NUM_THREADS=1 $TO $T/erk 6 $T/seeds.g6 $T/sg $S --window-seeds --window-case-table $T/table.log --window-table-subgraphs \
    --window-log $T/sg.log > $T/sg.err 2>&1
out=$($TO bash $VERIFY $T/sg.log $V --source $T/table.log --require-d --subgraph-order 10 2>&1 || true)
check "--window-table-subgraphs: written <= without; lookups made; record verifies with every D confirmed" "yes yes yes 0" \
    "$(sub sg c) $([ "$(sed -n 's/.*: [0-9]* graphs, \([0-9]*\) subgraph lookups.*/\1/p' $T/sg.err)" -gt 0 ] && echo yes) $(grep -q 'D cases: [0-9]* confirmed by a deletion.s line, 0 unchecked' <<< "$out" && echo yes) $(tail -1 <<< "$out" | sed -n 's/.*, \([0-9]*\) disagreements/\1/p')"
echo "window case table: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
