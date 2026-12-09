#!/bin/bash
# test_pool_filter_colset.sh (2026-11-16) -- pool_filter --windows T:D1/D2/...@c=E1/E2/... (one column's own degree set; Fable
# order26.txt M1), built here from src/ with the Makefile's flags:
#  1 no-op: @c = the window's own set gives the same verdict AND node count as the plain window (3 E3b A, every column, 1e4 nodes)
#  2 empty intersection (@c = a degree outside the set): PRUNE with 0 nodes, for every column of the 3 A
#  3 errors: @ on an interval window -> rc 1; a column the graph lacks -> rc 1 (never a silent no-op)
#  4 positive controls: the two known order-26 eq6_5_6 witnesses (tests/data/pool_filter_colset/W26.g6); for vertices u, B = G - N[u],
#    window deg(u):{G's degrees} with each column b restricted to {deg_G(b)} -- G itself satisfies it, so never PRUNE (and PASS
#    where the search ends; tests/pool_filter_colset_known.py)
#  5 the old code (the 2026-11-13 source, git show) refuses the @ syntax -- the test fails on the code before the option
set -u
cd "$(dirname "$0")/.." || exit 1
D=tests/data/pool_filter_colset; T=$(mktemp -d "${TMPDIR:-/tmp}/pf_colset_test_XXXXXX"); trap 'rm -rf "$T"' EXIT
pass=0; fail=0; ok() { if [ "$2" = "$3" ]; then echo "PASS: $1"; pass=$((pass + 1)); else echo "FAIL: $1 (expected '$2', got '$3')"; fail=$((fail + 1)); fi; }
gcc -O3 -march=x86-64-v2 -o "$T/pf" src/pool_filter.c 2> /dev/null || { echo "FAIL: build"; exit 1; }
O="--compute-rows --omega 6 --alpha 5 --maxreg 6 --mu-window --demand-bounds --triple-prop --quad-window --a-degrees --struct-root --struct-test --show-nodes"
W=16:10/11/12/13/15/16
# 1 + 2: per A, windows: plain, @c=own set (c = 0..8), @c=5 (c = 0..8)
ws=$W; for c in 0 1 2 3 4 5 6 7 8; do ws="$ws,$W@$c=10/11/12/13/15/16"; done; for c in 0 1 2 3 4 5 6 7 8; do ws="$ws,$W@$c=5"; done
"$T/pf" --windows "$ws" $O --node-limit 10000 < $D/e3b3.g6 2> /dev/null > "$T/a.txt"
ok "1-2 three A, 19 windows each" "3" "$(awk 'NF == 23' "$T/a.txt" | wc -l)"
ok "1 @c = own set: verdict and nodes equal the plain window (27 of 27)" "27" "$(awk '{ split($22, n, /[=,]/); v = $3; sub(/.*=/, "", v)
    for (i = 4; i <= 12; i++) { x = $i; sub(/.*=/, "", x); if (x == v && n[i - 1] == n[2]) s++ } } END { print s + 0 }' "$T/a.txt")"
ok "2 @c = 5 (outside the set): PRUNE with 0 nodes (27 of 27)" "27" "$(awk '{ split($22, n, /[=,]/)
    for (i = 13; i <= 21; i++) if ($i ~ /=PRUNE$/ && n[i - 1] == 0) s++ } END { print s + 0 }' "$T/a.txt")"
# 3 errors
head -1 $D/e3b3.g6 | "$T/pf" --windows "16:10:16@0=15/16" $O > /dev/null 2>&1; ok "3 @ on an interval window: rc 1" "1" "$?"
head -1 $D/e3b3.g6 | "$T/pf" --windows "$W@9=15/16" $O > /dev/null 2>&1; ok "3 column 9 of a 9-column graph: rc 1" "1" "$?"
# 4 positive controls
python3 -I tests/pool_filter_colset_known.py $D/W26.g6 | sort -u > "$T/known.txt"
: > "$T/k.txt"
while read -r g t set cd; do
    ws=""; c=0; for d in ${cd//,/ }; do ws="$ws${ws:+,}$t:$set@$c=$d"; c=$((c + 1)); done
    printf '%s\n' "$g" | "$T/pf" --windows "$ws" --compute-rows --omega 5 --alpha 6 --maxreg 6 --mu-window --demand-bounds --triple-prop \
        --quad-window --a-degrees --struct-root --struct-test --node-limit 1000000 2> /dev/null >> "$T/k.txt"
done < "$T/known.txt"
nb=$(awk '{ n += split($4, a, ",") } END { print n }' "$T/known.txt")
ok "4 known witnesses: $(grep -c . "$T/known.txt") B, one line each" "$(grep -c . "$T/known.txt")" "$(grep -c . "$T/k.txt")"
ok "4 known witnesses: no column-restricted window PRUNEs ($nb windows)" "0" "$(grep -o '=PRUNE' "$T/k.txt" | wc -l)"
echo "INFO: 4 PASS $(grep -o '=PASS' "$T/k.txt" | wc -l), UNKNOWN $(grep -o '=UNKNOWN' "$T/k.txt" | wc -l) of $nb"
# 5 the old code refuses @
GC="git -C ${GITROOT:-.}"   # (2026-11-19) GITROOT: weekly_tests.sh's snapshot has no .git
if ! $GC rev-parse HEAD > /dev/null 2>&1; then echo "SKIP: 5 (no git history: the code release)"
else
$GC show 9f809af:gluing/src/pool_filter.c > "$T/old.c" 2> /dev/null && cp src/*.h "$T/" && $GC show 9f809af:gluing/src/window_core.h > "$T/window_core.h" \
    && gcc -O3 -march=x86-64-v2 -o "$T/pfold" "$T/old.c" 2> /dev/null || { echo "FAIL: old build"; fail=$((fail + 1)); }
head -1 $D/e3b3.g6 | "$T/pfold" --windows "$W@0=15/16" $O --node-limit 10000 > /dev/null 2>&1; ok "5 the old code refuses @c=" "1" "$?"
fi
echo "pool_filter_colset: $pass passed, $fail failed"; [ $fail -eq 0 ]
