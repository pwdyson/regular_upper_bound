#!/bin/bash
# Regression tests for the min-degree candidate filter in gluing/src/extend_range_k_i.c
# (on by default with the canonical-parent check; --no-min-degree-filter turns it off).
# The filter must never change the output: every check runs the same input with the filter on (default) and off and
# requires identical output.  Run after any change to extend_range_k_i.c's candidate generation, its canonical-parent
# check, or the nauty build/version it links (the filter relies on nauty putting a minimum-degree vertex first).
#
# Only the fast checks (about a minute) live here.  The strongest check -- the complete n=8 -> n=10 universe (all 9,587
# clean 8-vertex ge6_5_6 graphs, 4,245,197 at n=10), identical byte for byte with the filter on and off -- takes about 90 s
# of CPU on one thread; run it by hand with:  FULL=1 bash gluing/tests/test_min_degree_filter.sh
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

DATA=../data
NAUTY_INC=$HOME/nauty2_9_3
NAUTY_LIB=$HOME/nauty2_9_3/nauty.a
BIN=/tmp/rk_mindeg_test_$$
T=/tmp/rk_mindeg_out_$$
cleanup() { rm -f "$BIN" $T*; }
trap cleanup EXIT

SRC=${SRC:-../src/extend_range_k_i.c}   # SRC=<other copy> lets the test be pointed at a modified source
gcc -O3 -mpopcnt -o "$BIN" "$SRC" -I../src -I"$NAUTY_INC" "$NAUTY_LIB" -lm

# run_sorted <input> <omega> <alpha> <to> <save_from> <tag> [extra flags...]: sorted output lines -> $T.<tag>.sorted
run_sorted() {
    local input="$1" omega="$2" alpha="$3" to="$4" save="$5" tag="$6"; shift 6
    local TIMEFORMAT='%U'
    { time "$BIN" 6 "$input" "$T.$tag" --omega "$omega" --alpha "$alpha" --to "$to" --save-from "$save" --threads 1 "$@" 2> "$T.$tag.err" > /dev/null; } 2> "$T.$tag.time"
    grep -vE '^(COUNT|DONE) ' "$T.$tag.g6" | sort > "$T.$tag.sorted"
}
same() { cmp -s "$T.$1.sorted" "$T.$2.sorted" && echo same || echo DIFFERENT; }
nlines() { wc -l < "$T.$1.sorted" | tr -d ' '; }

# 1. complete n=8 -> n=9 universe: all 9,587 clean 8-vertex graphs; must give the known 165,591 graphs at n=9, identical either way
run_sorted $DATA/ge6_5_6/ge6_5_6_n8.g6 5 6 9 9 full_on
run_sorted $DATA/ge6_5_6/ge6_5_6_n8.g6 5 6 9 9 full_off --no-min-degree-filter
check "n=8 -> n=9 complete universe: 165,591 graphs (filter on)" 165591 "$(nlines full_on)"
check "n=8 -> n=9 complete universe: filter on == filter off" same "$(same full_on full_off)"

# 2. a spread sample of real seeds (every 25,000th line of the n=10 seed file, about 170 seeds of all densities), class (5,6), to n=12
awk 'NR % 25000 == 1' $DATA/ge6_5_6/ge6_5_6_n10.g6 > $T.sample.g6
run_sorted $T.sample.g6 5 6 12 11 s56_on
run_sorted $T.sample.g6 5 6 12 11 s56_off --no-min-degree-filter
check "seed sample, class (5,6), to n=12: filter on == off" same "$(same s56_on s56_off)"
check "seed sample, class (5,6), to n=12: produced output" yes "$([ "$(nlines s56_on)" -gt 1000 ] && echo yes || echo no)"

# 3. a different class: (5,5) on ge6_5_5 seeds (omega == alpha)
awk 'NR % 40000 == 1' $DATA/ge6_5_5/ge6_5_5_n10.g6 > $T.sample55.g6
run_sorted $T.sample55.g6 5 5 12 11 s55_on
run_sorted $T.sample55.g6 5 5 12 11 s55_off --no-min-degree-filter
check "seed sample, class (5,5), to n=12: filter on == off" same "$(same s55_on s55_off)"

# 4. the filter really is off with --skip-canonical-parent (there, every parent emits its own copy of a graph, so the filter
#    would change which copies appear): same input, output identical with and without the flag, and the log says so
head -n 5 $DATA/ge6_5_6/ge6_5_6_n10.g6 > $T.few.g6
run_sorted $T.few.g6 5 6 11 11 skip_a --skip-canonical-parent
run_sorted $T.few.g6 5 6 11 11 skip_b --skip-canonical-parent --no-min-degree-filter
check "--skip-canonical-parent: output unaffected by --no-min-degree-filter" same "$(same skip_a skip_b)"
check "--skip-canonical-parent: log says the filter is off" yes "$(grep -q 'min-degree candidate filter: off (--skip-canonical-parent)' $T.skip_a.err && echo yes || echo no)"
check "--no-min-degree-filter: log says the filter is off" yes "$(grep -q 'min-degree candidate filter: off (--no-min-degree-filter)' $T.full_off.err && echo yes || echo no)"
check "default: no 'filter: off' message" no "$(grep -q 'min-degree candidate filter: off' $T.full_on.err && echo yes || echo no)"

# 5. the filter must actually be doing something (otherwise checks 1-3 would pass vacuously): it uses clearly less CPU
#    (measured 3-5x less; the check only demands 1.5x, in user CPU seconds so that a busy machine does not upset it)
check "filter on uses at least 1.5x less CPU than off (seed sample, class (5,6))" yes \
    "$(awk -v a="$(cat $T.s56_on.time)" -v b="$(cat $T.s56_off.time)" 'BEGIN{print (a * 1.5 <= b) ? "yes" : "no (on " a " s, off " b " s)"}')"

# 6. the complete n=8 -> n=10 universe (by hand: FULL=1)
if [ -n "$FULL" ]; then
    run_sorted $DATA/ge6_5_6/ge6_5_6_n8.g6 5 6 10 9 n10_on
    run_sorted $DATA/ge6_5_6/ge6_5_6_n8.g6 5 6 10 9 n10_off --no-min-degree-filter
    check "FULL: n=8 -> n=10 complete universe: 165,591 + 4,245,197 graphs" 4410788 "$(nlines n10_on)"
    check "FULL: n=8 -> n=10 complete universe: filter on == off" same "$(same n10_on n10_off)"
fi

echo; echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
