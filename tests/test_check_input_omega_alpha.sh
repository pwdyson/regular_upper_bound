#!/bin/bash
# test_check_input_omega_alpha.sh (2026-11-23) -- scripts/check_input_omega_alpha.py: K_w / I_a preflight on run inputs.
# Fixtures built here from known graphs (no data files): K5, its complement (I5), C5 (neither), a large file of C5 lines with
# one K5 line near the end (sampled by byte offset, must be found when the sample covers it), bad g6, usage errors.
set -u -o pipefail; export LC_ALL=C
G=$(cd "$(dirname "$0")/.." && pwd); S=$G/scripts/check_input_omega_alpha.py
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fail=0; ok() { echo "ok: $1"; }; bad() { echo "FAIL: $1"; fail=1; }
run() { python3 -I "$S" "$@" > $T/out 2>&1; echo $?; }
# D~{ = K5, D?? = 5 isolated vertices (I5), Dhc = C5
printf 'D~{\n' > $T/k5.g6; printf 'D??\n' > $T/i5.g6; printf 'Dhc\n' > $T/c5.g6
[ "$(run $T/c5.g6 5 5)" = 0 ] && grep -q 'K5 in 0, I5 in 0' $T/out && ok "C5 passes omega 5 alpha 5" || bad "C5 $(cat $T/out)"
[ "$(run $T/k5.g6 5 6)" = 1 ] && grep -q 'K5 in 1' $T/out && ok "K5 refused by omega 5" || bad "K5 $(cat $T/out)"
[ "$(run $T/k5.g6 6 6)" = 0 ] && ok "K5 allowed by omega 6" || bad "K5 omega 6 $(cat $T/out)"
[ "$(run $T/i5.g6 6 5)" = 1 ] && grep -q 'I5 in 1' $T/out && ok "I5 refused by alpha 5" || bad "I5 $(cat $T/out)"
[ "$(run $T/i5.g6 6 6)" = 0 ] && ok "I5 allowed by alpha 6" || bad "I5 alpha 6 $(cat $T/out)"
# tagged lines (window-log style) and COUNT / DONE lines are read by their first token / skipped
printf 'Dhc rows=3 x\nCOUNT 5 1\nDONE 1\n' > $T/tag.g6
[ "$(run $T/tag.g6 5 5)" = 0 ] && grep -q 'checked 1 of 1' $T/out && ok "tagged lines" || bad "tagged $(cat $T/out)"
# large file (> 1 MiB, sampled): every 10th line a K5 -> found; all C5 -> passes; 'sample' mode reported
awk 'BEGIN{for (i = 1; i <= 300000; i++) print (i % 10 == 0 ? "D~{" : "Dhc")}' > $T/big.g6
[ "$(run $T/big.g6 5 5)" = 1 ] && grep -q '(sample)' $T/out && ok "sampled large file finds K5 lines" || bad "big $(cat $T/out)"
awk 'BEGIN{for (i = 1; i <= 300000; i++) print "Dhc"}' > $T/bigc.g6
[ "$(run $T/bigc.g6 5 5 --sample 500)" = 0 ] && grep -q 'checked 500 of ~300000' $T/out && ok "sampled clean file, count" \
    || bad "bigc $(cat $T/out)"
# order-9 real case: complement of C5 + 4 isolated = K4 join ... use complg-free fixture: H?????? (9 isolated) has I6
printf 'H??????\n' > $T/e9.g6
[ "$(run $T/e9.g6 6 6)" = 1 ] && ok "empty order-9 graph refused (I6)" || bad "e9 $(cat $T/out)"
printf 'D~\n' > $T/short.g6
[ "$(run $T/short.g6 5 5)" = 2 ] && ok "short g6 -> rc 2" || bad "short $(cat $T/out)"
[ "$(run $T/c5.g6 5)" = 2 ] && ok "usage -> rc 2" || bad "usage $(cat $T/out)"
[ "$(run $T/none.g6 5 5)" = 2 ] && ok "missing file -> rc 2" || bad "missing $(cat $T/out)"
# wired into scripts/extend_degree_filtered.sh: a K5 input under --omega 5 is refused before any extension (stub binaries)
EXTEND_BIN=/bin/true FILTER_BIN=/bin/true bash $G/scripts/extend_degree_filtered.sh --input $T/k5.g6 --to 6 --omega 5 \
    --alpha 6 --min-degree 0 --out $T/edf > $T/out 2>&1; r=$?
[ $r = 1 ] && grep -q 'input fails --omega 5 --alpha 6' $T/out && [ ! -e $T/edf ] && ok "extend_degree_filtered refuses K5 input" \
    || bad "extend_degree_filtered rc $r $(cat $T/out)"
[ $fail = 0 ] && echo "PASS test_check_input_omega_alpha" || { echo "FAIL test_check_input_omega_alpha"; exit 1; }
