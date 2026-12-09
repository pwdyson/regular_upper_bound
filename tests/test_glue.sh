#!/bin/bash
# Regression tests for gluing/src/glue.c.
# Run after any change to glue.c.
#
# Only the fast checks live here (seconds, not minutes) -- the strongest
# verification, the full exhaustive n=10 check against the known 532,229-graph
# T6(4,5,no max_k) set, takes several minutes and is not run automatically;
# re-run it by hand after any change to the regularity-check internals
# (see gluing/gluing.md "Verification" under Method 2) before trusting a
# real research run.
set -e
cd "$(dirname "$0")"

PASS=0
FAIL=0

check() {
    local desc="$1"
    local expected="$2"
    local actual="$3"
    if [ "$actual" = "$expected" ]; then
        echo "PASS: $desc"
        PASS=$((PASS+1))
    else
        echo "FAIL: $desc (expected '$expected', got '$actual')"
        FAIL=$((FAIL+1))
    fi
}

DATA=../data
SHORTG=$HOME/nauty2_9_3/shortg
NAUTY_INC=$HOME/nauty2_9_3
NAUTY_LIB=$HOME/nauty2_9_3/nauty.a

GLUE=/tmp/glue_test_$$
gcc -O3 -mpopcnt -o "$GLUE" ../src/glue.c -I"$NAUTY_INC" "$NAUTY_LIB" -lm
cleanup() { rm -f "$GLUE" /tmp/glue_test_out_$$*.g6; }
trap cleanup EXIT

# canon_count <raw.g6> -> prints the shortg-canonicalised line count
canon_count() {
    local raw="$1" pure="/tmp/glue_test_pure_$$.g6" canon="/tmp/glue_test_canon_$$.g6"
    grep -vE '^(COUNT|DONE) ' "$raw" > "$pure"
    "$SHORTG" -q < "$pure" > "$canon" 2>/dev/null
    wc -l < "$canon"
    rm -f "$pure" "$canon"
}

# false_positives <raw.g6> <known_good.g6> -> count of canonical lines in
# raw not present in known_good (must be 0 for a correct result)
false_positives() {
    local raw="$1" known="$2" pure="/tmp/glue_test_pure_$$.g6" canon="/tmp/glue_test_canon_$$.g6"
    grep -vE '^(COUNT|DONE) ' "$raw" > "$pure"
    "$SHORTG" -q < "$pure" > "$canon" 2>/dev/null
    comm -23 <(sort "$canon") <(sort "$known") | wc -l
    rm -f "$pure" "$canon"
}

# ---- Standalone mode: T6(3,5) x T6(4,4) seeds targeting T6(4,5), no max_k --
# Ground truth established when glue.c was first verified correct (see
# gluing/gluing.md, "Method 2: Gluing" -> Verification).

A5="$DATA/ge6_3_5/ge6_3_5_n2.g6"
B5="$DATA/ge6_4_4/ge6_4_4_n2.g6"
KNOWN5="$DATA/ge6_4_5/ge6_4_5_n5.g6"

OUT5="/tmp/glue_test_out_$$_n5.g6"
"$GLUE" 6 --omega 4 --alpha 5 "$A5" "$B5" "$OUT5" >/dev/null 2>&1
check "standalone n=5: canonical count" "23" "$(canon_count "$OUT5")"
check "standalone n=5: false positives" "0" "$(false_positives "$OUT5" "$KNOWN5")"

A6="$DATA/ge6_3_5/ge6_3_5_n3.g6"
B6="$DATA/ge6_4_4/ge6_4_4_n2.g6"
KNOWN6="$DATA/ge6_4_5/ge6_4_5_n6.g6"

OUT6="/tmp/glue_test_out_$$_n6.g6"
"$GLUE" 6 --omega 4 --alpha 5 "$A6" "$B6" "$OUT6" >/dev/null 2>&1
check "standalone n=6: canonical count" "80" "$(canon_count "$OUT6")"
check "standalone n=6: false positives" "0" "$(false_positives "$OUT6" "$KNOWN6")"

# ---- --b-only-pruning (Case 1 forbidden-pattern filter) -------------------
# Experimental, opt-in (default off) -- must reproduce byte-identical raw
# output to the unpruned search, not just the same canonical set, since a
# correctness bug here would most likely show up as missing graphs rather
# than extra ones. Verified separately at a=2,b=10 scale (36.6% faster,
# 4,393,170 graphs identical both ways) before this flag was trusted at all
# -- see gluing/glue_forbidden_patterns.md.

OUT6_PRUNE="/tmp/glue_test_out_$$_n6_prune.g6"
"$GLUE" 6 --omega 4 --alpha 5 --b-only-pruning "$A6" "$B6" "$OUT6_PRUNE" >/dev/null 2>&1
check "--b-only-pruning n=6: matches unpruned raw output" "" "$(diff <(grep -vE '^(COUNT|DONE) ' "$OUT6" | sort) <(grep -vE '^(COUNT|DONE) ' "$OUT6_PRUNE" | sort))"

OUT6_C12="/tmp/glue_test_out_$$_n6_c12.g6"
"$GLUE" 6 --omega 4 --alpha 5 --b-only-pruning --case2-pruning "$A6" "$B6" "$OUT6_C12" >/dev/null 2>&1
check "--b-only-pruning+--case2-pruning n=6: matches unpruned raw output" "" "$(diff <(grep -vE '^(COUNT|DONE) ' "$OUT6" | sort) <(grep -vE '^(COUNT|DONE) ' "$OUT6_C12" | sort))"

if "$GLUE" 6 --omega 4 --alpha 5 --case2-pruning "$A6" "$B6" /tmp/glue_test_should_not_exist_$$_c2.g6 >/dev/null 2>&1; then
    check "--case2-pruning without --b-only-pruning rejected" "rejected" "accepted"
else
    check "--case2-pruning without --b-only-pruning rejected" "rejected" "rejected"
fi
rm -f /tmp/glue_test_should_not_exist_$$_c2.g6

# ---- --precompute-masks (precompute Cases 1-2's surviving-mask list once
# per pair instead of re-scanning/re-filtering all 2^b raw masks at every
# A-vertex -- is_b_only_forbidden(mask,...) never depends on which A-vertex
# is being placed, so the result is identical either way; only the amount
# of redundant work differs). Same byte-identical-output bar as the other
# pruning flags.

OUT6_PRECOMP="/tmp/glue_test_out_$$_n6_precomp.g6"
"$GLUE" 6 --omega 4 --alpha 5 --b-only-pruning --precompute-masks "$A6" "$B6" "$OUT6_PRECOMP" >/dev/null 2>&1
check "--b-only-pruning+--precompute-masks n=6: matches unpruned raw output" "" "$(diff <(grep -vE '^(COUNT|DONE) ' "$OUT6" | sort) <(grep -vE '^(COUNT|DONE) ' "$OUT6_PRECOMP" | sort))"

OUT6_PRECOMP_C2="/tmp/glue_test_out_$$_n6_precomp_c2.g6"
"$GLUE" 6 --omega 4 --alpha 5 --b-only-pruning --case2-pruning --precompute-masks "$A6" "$B6" "$OUT6_PRECOMP_C2" >/dev/null 2>&1
check "--b-only-pruning+--case2-pruning+--precompute-masks n=6: matches unpruned raw output" "" "$(diff <(grep -vE '^(COUNT|DONE) ' "$OUT6" | sort) <(grep -vE '^(COUNT|DONE) ' "$OUT6_PRECOMP_C2" | sort))"

if "$GLUE" 6 --omega 4 --alpha 5 --precompute-masks "$A6" "$B6" /tmp/glue_test_should_not_exist_$$_pm.g6 >/dev/null 2>&1; then
    check "--precompute-masks without --b-only-pruning rejected" "rejected" "accepted"
else
    check "--precompute-masks without --b-only-pruning rejected" "rejected" "rejected"
fi
rm -f /tmp/glue_test_should_not_exist_$$_pm.g6

if "$GLUE" 6 --omega 4 --alpha 5 --b-only-pruning --case3-pruning --precompute-masks "$A6" "$B6" /tmp/glue_test_should_not_exist_$$_pmc3.g6 >/dev/null 2>&1; then
    check "--precompute-masks with --case3-pruning rejected" "rejected" "accepted"
else
    check "--precompute-masks with --case3-pruning rejected" "rejected" "rejected"
fi
rm -f /tmp/glue_test_should_not_exist_$$_pmc3.g6

# ---- --case3-pruning (standalone -- does NOT require --b-only-pruning, --
# its derivation is self-contained; see gluing/glue_forbidden_patterns.md.
# Empirically a small net win alone (~3.1%) but a net loss stacked on top
# of Cases 1-2 (redundant with what they already find, at higher per-node
# cost) -- not recommended in combination, but the flag itself must still
# work correctly and standalone.

OUT6_C3="/tmp/glue_test_out_$$_n6_c3.g6"
"$GLUE" 6 --omega 4 --alpha 5 --case3-pruning "$A6" "$B6" "$OUT6_C3" >/dev/null 2>&1
check "--case3-pruning (standalone) n=6: matches unpruned raw output" "" "$(diff <(grep -vE '^(COUNT|DONE) ' "$OUT6" | sort) <(grep -vE '^(COUNT|DONE) ' "$OUT6_C3" | sort))"

OUT6_C123="/tmp/glue_test_out_$$_n6_c123.g6"
"$GLUE" 6 --omega 4 --alpha 5 --b-only-pruning --case2-pruning --case3-pruning "$A6" "$B6" "$OUT6_C123" >/dev/null 2>&1
check "--b-only-pruning+--case2-pruning+--case3-pruning n=6: matches unpruned raw output" "" "$(diff <(grep -vE '^(COUNT|DONE) ' "$OUT6" | sort) <(grep -vE '^(COUNT|DONE) ' "$OUT6_C123" | sort))"

# ---- Worker-compatible CLI: --a-pool / --b-pool, both directions ----------
# Must reproduce the exact standalone n=5 result -- confirms the CLI dispatch
# (positional vs flag-based) didn't change behaviour.

OUT_APOOL="/tmp/glue_test_out_$$_apool"
"$GLUE" 6 "$B5" "$OUT_APOOL" --omega 4 --alpha 5 --a-pool "$A5" >/dev/null 2>&1
check "worker mode --a-pool: canonical count" "23" "$(canon_count "${OUT_APOOL}.g6")"
check "worker mode --a-pool: false positives" "0" "$(false_positives "${OUT_APOOL}.g6" "$KNOWN5")"

OUT_BPOOL="/tmp/glue_test_out_$$_bpool"
"$GLUE" 6 "$A5" "$OUT_BPOOL" --omega 4 --alpha 5 --b-pool "$B5" >/dev/null 2>&1
check "worker mode --b-pool: canonical count" "23" "$(canon_count "${OUT_BPOOL}.g6")"
check "worker mode --b-pool: false positives" "0" "$(false_positives "${OUT_BPOOL}.g6" "$KNOWN5")"

# ---- --complement-a / --complement-b (omega==alpha targets only) ----------
# T6(5,4) is exactly the complement of T6(4,5), so complementing a
# T6(4,5) file in place of a real T6(5,4) file must reproduce the same
# result as loading true T6(5,4) files directly (built here on the fly
# via nauty's complg, mirroring how ge6_5_4/ was originally generated --
# see gluing.md). Uses a != b (sizes 2 and 3) to exercise the case that
# was broken when this was one-pool-mode (see glue.c commit history).

COMPLG=$HOME/nauty2_9_3/complg
A_A="$DATA/ge6_4_5/ge6_4_5_n2.g6"   # T6(4,5), size 2 (A-role)
B_A="$DATA/ge6_4_5/ge6_4_5_n3.g6"   # T6(4,5), size 3 (B-role before complementing)
B_TRUE="/tmp/glue_test_out_$$_b_true.g6"   # true T6(5,4), size 3
"$COMPLG" -q < "$B_A" > "$B_TRUE" 2>/dev/null

OUT_TWOFILE="/tmp/glue_test_out_$$_twofile.g6"
"$GLUE" 6 --omega 5 --alpha 5 "$A_A" "$B_TRUE" "$OUT_TWOFILE" >/dev/null 2>&1

OUT_COMPB="/tmp/glue_test_out_$$_compb.g6"
"$GLUE" 6 --omega 5 --alpha 5 "$A_A" "$B_A" --complement-b "$OUT_COMPB" >/dev/null 2>&1
check "--complement-b matches two-file mode" "" "$(diff "$OUT_TWOFILE" "$OUT_COMPB")"

A_TRUE="/tmp/glue_test_out_$$_a_true.g6"   # true T6(5,4), size 2
"$COMPLG" -q < "$A_A" > "$A_TRUE" 2>/dev/null
OUT_COMPA="/tmp/glue_test_out_$$_compa.g6"
"$GLUE" 6 --omega 5 --alpha 5 "$A_TRUE" "$B_TRUE" --complement-a "$OUT_COMPA" >/dev/null 2>&1
check "--complement-a matches two-file mode" "" "$(diff "$OUT_TWOFILE" "$OUT_COMPA")"

# ---- Error handling: both --a-pool and --b-pool given must be rejected -----

if "$GLUE" 6 "$B5" /tmp/glue_test_should_not_exist_$$ --omega 4 --alpha 5 \
        --a-pool "$A5" --b-pool "$B5" >/dev/null 2>&1; then
    check "both --a-pool and --b-pool rejected" "rejected" "accepted"
else
    check "both --a-pool and --b-pool rejected" "rejected" "rejected"
fi
rm -f /tmp/glue_test_should_not_exist_$$.g6

# ---- --depth0-masks: same completions as the unpruned run; needs --precompute-masks ----
OUT6_D0="/tmp/glue_test_out_$$_6_d0.g6"
"$GLUE" 6 --omega 4 --alpha 5 "$A6" "$B6" "$OUT6_D0" --b-only-pruning --case2-pruning --precompute-masks --depth0-masks >/dev/null 2>&1
check "--depth0-masks n=6: matches unpruned raw output" "" "$(diff <(grep -vE '^(COUNT|DONE) ' "$OUT6" | sort) <(grep -vE '^(COUNT|DONE) ' "$OUT6_D0" | sort))"
if "$GLUE" 6 --omega 4 --alpha 5 "$A6" "$B6" /tmp/glue_test_out_$$_6_d0x.g6 --b-only-pruning --depth0-masks >/dev/null 2>&1; then
    check "--depth0-masks without --precompute-masks rejected" "rejected" "accepted"
else
    check "--depth0-masks without --precompute-masks rejected" "rejected" "rejected"
fi

# ---- --depth0-list: per-graph mask lines equal the completions grouped by
# depth0_pairs (A role auto-mirrored, B role not); needs a K1 pool ----
d0_group() {   # completions of order p+2 -> "<g6> <mask> ..." masks ascending, sorted
    ../bin/depth0_pairs "$1" < "$2" | LC_ALL=C sort -k1,1 -k2,2n \
        | awk '$1 != g { if (g != "") print line; g = $1; line = $0; next } { line = line " " $2 } END { if (g != "") print line }' \
        | LC_ALL=C sort
}
K1="$DATA/K1/K1.g6"
for role in a b; do
    if [ $role = a ]; then POOL="$DATA/ge6_4_6/ge6_4_6_n8.g6"; set -- "$POOL" "$K1"
    else                   POOL="$DATA/ge6_5_5/ge6_5_5_n8.g6"; set -- "$K1" "$POOL"; fi
    D0C="/tmp/glue_test_out_$$_d0c_$role.g6"; D0L="/tmp/glue_test_out_$$_d0l_$role.g6"
    "$GLUE" 6 --omega 5 --alpha 6 "$1" "$2" "$D0C" --b-only-pruning --case2-pruning --precompute-masks >/dev/null 2>&1
    "$GLUE" 6 --omega 5 --alpha 6 "$1" "$2" "$D0L" --b-only-pruning --case2-pruning --precompute-masks --depth0-list >/dev/null 2>&1
    check "--depth0-list ($role role, n=8): equals grouped completions" "" \
        "$(diff <(d0_group 8 "$D0C") <(grep -vE '^(COUNT|DONE) ' "$D0L" | LC_ALL=C sort))"
    check "--depth0-list ($role role, n=8): COUNT unchanged" "$(grep '^COUNT' "$D0C")" "$(grep '^COUNT' "$D0L")"
done
if "$GLUE" 6 --omega 4 --alpha 5 "$A6" "$B6" /tmp/glue_test_out_$$_d0lx.g6 --depth0-list >/dev/null 2>&1; then
    check "--depth0-list without a K1 pool rejected" "rejected" "accepted"
else
    check "--depth0-list without a K1 pool rejected" "rejected" "rejected"
fi

# ---- Dead-up-front is still fatal after an earlier graph's pass is cached --
# u-union-A / u-union-B passes are cached per graph; a failing graph must
# still stop the run (exit 3) even when it follows a cached pass. Target
# omega=5 alpha=6. Bad A = K5 (u makes K6, 5-regular on 6); bad B = empty
# on 5 (u adds a 6th isolated vertex, 0-regular on 6). Each follows a good
# graph (empty5 / C5) that pairs with the same partner first.

DUF_A_GOODBAD="/tmp/glue_test_out_$$_duf_a.g6";  printf 'D??\nD~{\n' > "$DUF_A_GOODBAD"
DUF_B1="/tmp/glue_test_out_$$_duf_b1.g6";         printf '@\n@\n'     > "$DUF_B1"
DUF_A1="/tmp/glue_test_out_$$_duf_a1.g6";         printf '@\n@\n'     > "$DUF_A1"
DUF_B_GOODBAD="/tmp/glue_test_out_$$_duf_b.g6";  printf 'Dhc\nD??\n' > "$DUF_B_GOODBAD"
DUF_OUT="/tmp/glue_test_out_$$_duf_out.g6"
for pruning in "" "--b-only-pruning --case2-pruning --precompute-masks"; do
    tag=${pruning:+ (production pruning flags)}
    rc=0; "$GLUE" 6 --omega 5 --alpha 6 --no-auto-mirror "$DUF_A_GOODBAD" "$DUF_B1" "$DUF_OUT" $pruning >/dev/null 2>&1 || rc=$?
    check "bad A after cached good A is fatal$tag" "3" "$rc"
    rc=0; "$GLUE" 6 --omega 5 --alpha 6 --no-auto-mirror "$DUF_A1" "$DUF_B_GOODBAD" "$DUF_OUT" $pruning >/dev/null 2>&1 || rc=$?
    check "bad B after cached good B is fatal$tag" "3" "$rc"
done

echo ""
echo "Results: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
