#!/bin/bash
# test_compat_slow_asan.sh (2026-11-13) -- kappa_core.h compat_slow (pool_filter --slow-compat / --check-compat) wrote g[nb .. nb+2] into
# g[KC_MAXN]: a stack overflow for B of order >= 22. Built with AddressSanitizer from SRC (default src/), on the six order-23 / 24 B of
# tests/data/pool_filter_n26/b2324_known.txt (non-neighbourhoods of known order-27 eq6_6_6 witnesses, rows at (6,6) --maxreg 6):
#  - --slow-compat runs clean under ASan (the old code: "stack-buffer-overflow", rc != 0) and gives the default path's lines;
#  - --check-compat (every fast pair against compat_slow) exits 0, no mismatch;
#  - the same for the -DKC_MAXN=26 build on the two order-25 B (b25_known.txt).
# SRC=<dir> runs it on another source copy (used to show it fails on the pre-fix code).
set -u
# (2026-11-19) ASan reserves terabytes of shadow address space and aborts (rc 134) under a ulimit -v; weekly_tests.sh sets a
# soft 4 GB one so that tests like this can lift it. The test's own inputs are small.
ulimit -Sv unlimited 2> /dev/null
cd "$(dirname "$0")/.." || exit 1
SRC=${SRC:-src}; D=tests/data/pool_filter_n26; T=$(mktemp -d "${TMPDIR:-/tmp}/compat_asan_XXXXXX"); trap 'rm -rf "$T"' EXIT
pass=0; fail=0; ok() { if [ "$2" = "$3" ]; then echo "PASS: $1"; pass=$((pass + 1)); else echo "FAIL: $1 (expected '$2', got '$3')"; fail=$((fail + 1)); fi; }
export ASAN_OPTIONS=detect_leaks=0:abort_on_error=0:exitcode=99
gcc -O1 -g -fsanitize=address -fno-omit-frame-pointer -march=x86-64-v2 -o "$T/pf" "$SRC/pool_filter.c" 2> "$T/b1.err" || { echo "FAIL: ASan build"; exit 1; }
gcc -O1 -g -fsanitize=address -fno-omit-frame-pointer -march=x86-64-v2 -DKC_MAXN=26 -o "$T/pf26" "$SRC/pool_filter.c" 2> "$T/b2.err" || { echo "FAIL: ASan n26 build"; exit 1; }
X="--compute-rows --omega 6 --alpha 6 --maxreg 6 --mu-window --triple-prop --show-nodes --node-limit 100000"
strip() { sed 's/ t=[0-9.]*$//'; }
run() {   # run BIN FIXTURE MODE OUT: every B of FIXTURE with its own window; MODE = "" / --slow-compat / --check-compat; rc of the worst run
    local b=$1 f=$2 m=$3 o=$4 rc=0 r g t lo hi name
    : > "$o"; : > "$o.err"
    while read -r g t lo hi name; do
        printf '%s\n' "$g" | "$b" --windows "$t:$lo:$hi,$t:$t:$t" $X $m 2>> "$o.err" | strip >> "$o"; r=${PIPESTATUS[1]}
        [ "$r" -gt "$rc" ] && rc=$r
    done < "$f"
    return $rc
}
run "$T/pf" $D/b2324_known.txt "" "$T/def.txt"; rc0=$?
run "$T/pf" $D/b2324_known.txt --slow-compat "$T/slow.txt"; rc1=$?
ok "orders 23 / 24, default path under ASan: rc 0, 6 lines" "0 6" "$rc0 $(grep -c . "$T/def.txt")"
ok "orders 23 / 24, --slow-compat under ASan: rc 0, no ASan report" "0 0" "$rc1 $(grep -c 'AddressSanitizer' "$T/slow.txt.err")"
ok "orders 23 / 24, --slow-compat lines = default lines" "same" "$(cmp -s "$T/def.txt" "$T/slow.txt" && echo same)"
run "$T/pf" $D/b2324_known.txt --check-compat "$T/chk.txt"; rc2=$?
ok "orders 23 / 24, --check-compat: rc 0 (no fast / slow mismatch), no ASan report" "0 0" "$rc2 $(grep -c 'AddressSanitizer' "$T/chk.txt.err")"
run "$T/pf26" $D/b25_known.txt "" "$T/def25.txt"; r3=$?
run "$T/pf26" $D/b25_known.txt --slow-compat "$T/slow25.txt"; r4=$?
ok "order 25 (KC_MAXN=26), --slow-compat: rc 0, no ASan report, lines = default" "0 0 same" \
    "$((r3 > r4 ? r3 : r4)) $(grep -c 'AddressSanitizer' "$T/slow25.txt.err") $(cmp -s "$T/def25.txt" "$T/slow25.txt" && echo same)"
echo "compat_slow ASan: $pass passed, $fail failed"; [ $fail -eq 0 ]
