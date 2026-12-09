#!/bin/bash
# extend_range_k_i --window-nested and the end checks (2026-10-17, TODO plan G). 10 spread complemented ge6_5_6_n11 seeds,
# kappa >= 14 from order 12, window cases 15, 14, node limit 1e7 (every case decided, so row order does not matter).
# (1) nesting on data: with --window-all-cases every line has refuted(14) => refuted(15); and --window-nested keeps
#     exactly the graphs the plain run keeps at orders 12 and 13 (order 33);
# (2) the nested log (codes I, n) verifies with --require-d, 0 disagreements;
# (3) end checks, positive control (order 28: case 15 ends at order 12, case 14 at 13): some graphs are open at a final
#     order; the generator's open counts = the verifier's, and --require-closed makes the verifier fail;
# (4) forged records are caught: an I where the smallest case is not refuted; an n on a pruned line;
# (5) node limit 1000 (UNKNOWNs injected), re-checked at 1e7: no UNKNOWN is treated as a refutation;
# (6) --window-end-node-limit: with node limit 1000 and end checks at 1e7 the open end checks equal the all-1e7 run's;
# (7) --window-row-order degree keeps the same graphs and verifies; (8) --window-end-deletions closes UNKNOWN end checks
#     through deletions, with aux records that the verifier confirms.
# SRC=<other extend_range_k_i.c> or VERIFY=<other verify_window_log.sh> tests another copy (mutants). About 3 minutes.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}; NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/skylake_threads}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/wnest_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -I$NB -I../src -o $T/erk "${SRC:-../src/extend_range_k_i.c}" $NB/nauty.a -lm 2>/dev/null
gcc -O3 -march=x86-64-v2 -I../src -o $T/pf ../src/pool_filter.c
gcc -O3 -march=x86-64-v2 -o $T/gm ../src/glue_mac.c
export PF_BIN=$T/pf GM_BIN=$T/gm LABELG_BIN=$N/labelg
TO="timeout ${TEST_TIMEOUT:-900}"; VERIFY=${VERIFY:-../scripts/verify_window_log.sh}
ulimit -v 4000000
cat data/seeds/ge6_5_6_n11_nr13470000_4321.g6 | cut -d' ' -f1 | head -10 | $N/complg -q > $T/seeds.g6   # fixture = awk 'NR % 13470000 == 4321' of the unsorted ge6_5_6_n11 (2026-11-07)
E="--omega 6 --alpha 5 --to 13 --save-from 12 --skip-base-check --prune-depth0 --kappa-min-at 12:14,13:14 --kappa-prune-from 12 --kappa-cap 20 --kappa-colour-clique --no-masks --window-prune 15,14 --window-prune-from 12 --window-node-limit 10000000"
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/all $E --window-order 33 --window-all-cases --window-log $T/all.log > /dev/null 2>&1
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/plain $E --window-order 33 --window-log $T/plain.log > /dev/null 2>&1
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/nest $E --window-order 33 --window-nested --window-log $T/nest.log > $T/nest.err 2>&1
kept() { awk -v k=$2 '$1 == k && /decision=kept/ {print $2}' $T/$1.log | sort; }
viol=$(awk '$4 ~ /14:[KRD]/ && $4 !~ /15:[KRD]/' $T/all.log | wc -l)
check "nesting: refuted(14) => refuted(15) on all $(wc -l < $T/all.log) all-cases lines; nested keeps = plain keeps (orders 12, 13)" \
    "0 same same" "$viol $(cmp -s <(kept plain 12) <(kept nest 12) && echo same) $(cmp -s <(kept plain 13) <(kept nest 13) && echo same)"
out=$($TO bash $VERIFY $T/nest.log --order 33 --cases 15,14 --require-d 2>&1 || true)
check "nested log (I and n codes present) verifies: 0 disagreements" "yes yes 0" \
    "$(grep -q ':I' $T/nest.log && echo yes) $(grep -q ':n' $T/nest.log && echo yes) $(tail -1 <<< "$out" | sed -n 's/.*, \([0-9]*\) disagreements/\1/p')"
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/n28 $E --window-order 28 --window-nested --window-log $T/n28.log > $T/n28.err 2>&1
gen=$(sed -n 's/^  end check, case \([0-9]*\) at order \([0-9]*\): \([0-9]*\) graphs reached, \([0-9]*\) open.*/\1:\3:\4/p' $T/n28.err | sort | tr '\n' ' ')
out=$($TO bash $VERIFY $T/n28.log --order 28 --cases 15,14 --require-d 2>&1 || true)
ver=$(sed -n 's/^end check, case \([0-9]*\) at order [0-9]*: \([0-9]*\) lines, \([0-9]*\) open/\1:\2:\3/p' <<< "$out" | sort | tr '\n' ' ')
rc=0; $TO bash $VERIFY $T/n28.log --order 28 --cases 15,14 --require-d --require-closed > /dev/null 2>&1 || rc=$?
check "end checks at order 28: generator ($gen) = verifier; some open; --require-closed fails; 0 disagreements otherwise" \
    "same yes 1 0" \
    "$([ -n "$gen" ] && [ "$gen" = "$ver" ] && echo same) $(grep -q 'open' <<< "$out" && awk '{split($0,a,":"); if (a[3] > 0) o=1} END{print o ? "yes" : "no"}' RS=' ' <<< "$gen") $rc $(tail -1 <<< "$out" | sed -n 's/.*, \([0-9]*\) disagreements/\1/p')"
r1=$(grep -n 'cases=15:n,14:[UP]' $T/nest.log | head -1 | cut -d: -f1); sed "${r1}s/cases=15:n/cases=15:I/" $T/nest.log > $T/f1.log
r2=$(grep -n 'decision=kept' $T/nest.log | grep 'cases=15:n' | head -1 | cut -d: -f1); sed "${r2}s/decision=kept/decision=pruned/" $T/nest.log > $T/f2.log
c=0; for f in f1 f2; do rc=0; $TO bash $VERIFY $T/$f.log --order 33 --cases 15,14 > /dev/null 2>&1 || rc=$?; [ $rc = 1 ] && c=$((c+1)); done
check "forged: I without a refuted smallest case; n on a pruned line -- both caught" 2 "$c"
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/low ${E/--window-node-limit 10000000/--window-node-limit 1000} --window-order 33 --window-nested --window-log $T/low.log > /dev/null 2>&1
out=$($TO bash $VERIFY $T/low.log --order 33 --cases 15,14 --node-limit 10000000 --require-d 2>&1 || true)
check "node limit 1000 (UNKNOWNs injected), re-checked at 1e7: UNKNOWNs occur, no UNKNOWN treated as a refutation, 0 disagreements" "yes 0" \
    "$(grep -q ':U' $T/low.log && echo yes) $(tail -1 <<< "$out" | sed -n 's/.*, \([0-9]*\) disagreements/\1/p')"
L28="${E/--window-node-limit 10000000/--window-node-limit 1000} --window-order 28 --window-nested"
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/l28 $L28 > $T/l28.err 2>&1
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/e28 $L28 --window-end-node-limit 10000000 > $T/e28.err 2>&1
o() { sed -n 's/^  end check, case 15 at order 12: [0-9]* graphs reached, \([0-9]*\) open.*/\1/p' $T/$1.err; }
check "--window-end-node-limit 1e7 with node limit 1000 (order 28): case-15 end checks open = the all-1e7 run's (15); 1000 alone leaves more" \
    "$(o n28) yes" "$(o e28) $([ "$(o l28)" -gt "$(o n28)" ] && echo yes)"
# (7) --window-row-order degree: search order only -- every case decided at 1e7, so the same graphs are kept; log verifies
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/deg $E --window-order 33 --window-nested --window-row-order degree --window-log $T/deg.log > /dev/null 2>&1
out=$($TO bash $VERIFY $T/deg.log --order 33 --cases 15,14 --require-d 2>&1 || true)
check "--window-row-order degree: kept graphs = the generated order's (orders 12, 13); log verifies" "same same 0" \
    "$(cmp -s <(kept nest 12) <(kept deg 12) && echo same) $(cmp -s <(kept nest 13) <(kept deg 13) && echo same) $(tail -1 <<< "$out" | sed -n 's/.*, \([0-9]*\) disagreements/\1/p')"
# (8) --window-end-deletions at order 28, node limit 1000 everywhere: UNKNOWN end checks retried on the deletions; some
#     closed (D with an aux deletion record); the record verifies with --require-d; never more open than without
L28D="$L28 --window-end-node-limit 1000 --window-end-deletions"
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/ed $L28D --window-log $T/ed.log > $T/ed.err 2>&1
OMP_NUM_THREADS=2 $TO $T/erk 6 $T/seeds.g6 $T/en $L28 --window-end-node-limit 1000 > $T/en.err 2>&1
closed=$(sed -n 's/.*retried on deletions, \([0-9]*\) closed/\1/p' $T/ed.err)
out=$($TO bash $VERIFY $T/ed.log --order 28 --cases 15,14 --node-limit 10000000 --require-d 2>&1 || true)
check "--window-end-deletions: some end checks closed by a deletion (aux records), open <= without, record verifies" "yes yes yes 0" \
    "$([ "${closed:-0}" -gt 0 ] && echo yes) $(grep -q 'decision=aux' $T/ed.log && echo yes) $([ "$(o ed)" -le "$(o en)" ] && echo yes) $(tail -1 <<< "$out" | sed -n 's/.*, \([0-9]*\) disagreements/\1/p')"
echo "window nested: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
