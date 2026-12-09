#!/bin/bash
# test_pool_filter_n26.sh (2026-11-13) -- bin/pool_filter_n26 (pool_filter.c built with -DKC_MAXN=26; kappa_core.h) against the default
# build (KC_MAXN 24), both built here from src/ with the Makefile's flags:
#  - orders <= 24: identical lines (timing stripped): the d14 control B (order 12, degree-set windows, 1e6: the reference machine's exact expected lines,
#    node counts included) and six order-23 / 24 non-neighbourhoods of known order-27 eq6_6_6 witnesses (degree-2 / 3 vertices; their
#    own window T:LO:HI must PASS, T:T:T PRUNE);
#  - order 25: the default build refuses it (the test that fails on the old code); n26 accepts it and the two known order-25 B
#    (degree-1 vertices of known order-27 witnesses) PASS their own windows -- positive controls past the old limit;
#  - order 26: co-W2 (B for "W2 as A" at 26 picks, window 26:26:26): rc 0 and no line (no row: co-W2 + u has no clean one-vertex
#    extension -- rangeki gives 0 too, and u + co-W2 is a known order-27 witness that does not extend to 28, closure 2026-10-22);
#  - order 27: refused by n26.
set -u
cd "$(dirname "$0")/.." || exit 1
D=tests/data/pool_filter_n26; T=$(mktemp -d "${TMPDIR:-/tmp}/pf_n26_test_XXXXXX"); trap 'rm -rf "$T"' EXIT
pass=0; fail=0; ok() { if [ "$2" = "$3" ]; then echo "PASS: $1"; pass=$((pass + 1)); else echo "FAIL: $1 (expected '$2', got '$3')"; fail=$((fail + 1)); fi; }
gcc -O3 -march=x86-64-v2 -Wall -o "$T/pf24" src/pool_filter.c 2> /dev/null || { echo "FAIL: build pf24"; exit 1; }
gcc -O3 -march=x86-64-v2 -Wall -DKC_MAXN=26 -o "$T/pf26" src/pool_filter.c 2> /dev/null || { echo "FAIL: build pf26"; exit 1; }
X="--compute-rows --maxreg 6 --mu-window --demand-bounds --triple-prop --quad-window --a-degrees --struct-root --struct-test --show-nodes"
strip() { sed 's/ t=[0-9.]*$//'; }
# order 12: the d14 controls, exact lines from both builds
for b in pf24 pf26; do
    "$T/$b" --windows 14:10/13/14/15,14:10/14/15 --omega 5 --alpha 6 $X --node-limit 1000000 < $D/ctl_d14.g6 2> /dev/null | strip > "$T/ctl_$b.txt"
done
ok "order 12, degree-set windows: default build = the recorded lines" "same" "$(cmp -s "$T/ctl_pf24.txt" $D/ctl_d14_expected.txt && echo same)"
ok "order 12, degree-set windows: n26 = the recorded lines" "same" "$(cmp -s "$T/ctl_pf26.txt" $D/ctl_d14_expected.txt && echo same)"
# orders 23 / 24: identical lines, known windows PASS, tight windows PRUNE
: > "$T/k24.txt"; : > "$T/k26.txt"
while read -r g t lo hi name; do
    for b in pf24 pf26; do printf '%s\n' "$g" | "$T/$b" --windows "$t:$lo:$hi,$t:$t:$t" --omega 6 --alpha 6 $X --node-limit 100000 2> /dev/null | strip >> "$T/k${b#pf}.txt"; done
done < $D/b2324_known.txt
ok "orders 23 / 24: both builds give identical lines" "same" "$(cmp -s "$T/k24.txt" "$T/k26.txt" && echo same)"
ok "orders 23 / 24: 6 lines, each known window PASS and tight window PRUNE" "6 6" \
    "$(grep -c . "$T/k26.txt") $(grep -cE ' w[0-9]+:[0-9]+:[0-9]+=PASS w([0-9]+):\1:\1=PRUNE ' "$T/k26.txt")"
# order 25: refused by the default build, PASS in n26
r=0; while read -r g t lo hi name; do printf '%s\n' "$g" | "$T/pf24" --windows "$t:$lo:$hi" --omega 6 --alpha 6 $X > /dev/null 2>&1 && r=$((r + 1)); done < $D/b25_known.txt
ok "order 25: the default build refuses both B" "0" "$r"
: > "$T/n25.txt"; while read -r g t lo hi name; do printf '%s\n' "$g" | "$T/pf26" --windows "$t:$lo:$hi,$t:$t:$t" --omega 6 --alpha 6 $X --node-limit 100000 2> /dev/null | strip >> "$T/n25.txt"; done < $D/b25_known.txt
ok "order 25 (n26): both known B PASS their own window, PRUNE the tight one" "2 2" \
    "$(grep -c . "$T/n25.txt") $(grep -cE ' w[0-9]+:[0-9]+:[0-9]+=PASS w([0-9]+):\1:\1=PRUNE ' "$T/n25.txt")"
# order 26: co-W2, no row
out=$("$T/pf26" --windows 26:26:26 --omega 6 --alpha 6 $X --node-limit 100000 < $D/coW2.g6 2> /dev/null); rc=$?
ok "order 26 (n26): co-W2 accepted (rc 0), no line (no row)" "0 0" "$rc $(printf '%s' "$out" | grep -c .)"
ok "order 26: the default build refuses co-W2" "1" "$("$T/pf24" --windows 26:26:26 --omega 6 --alpha 6 $X < $D/coW2.g6 > /dev/null 2>&1; echo $?)"
# order 27: refused by n26
ok "order 27: n26 refuses it" "1" "$("$T/pf26" --windows 1:0:26 --omega 6 --alpha 6 $X < $D/u_coW2_n27.g6 > /dev/null 2>&1; echo $?)"
echo "pool_filter_n26: $pass passed, $fail failed"; [ $fail -eq 0 ]
