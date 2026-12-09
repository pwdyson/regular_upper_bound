#!/bin/bash
# scripts/check_sorted.sh (2026-11-07): sorted / unsorted plain and .zst files, duplicates allowed, only the first field
# counts, LC_ALL=C order (not the locale's), several files with one bad, unreadable file and no-argument usage errors.
# SCRIPT=<other copy> tests another copy. A few seconds.
set -u
cd "$(dirname "$0")"
S=${SCRIPT:-../scripts/check_sorted.sh}
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/csort_XXXXXX"); trap 'rm -rf $T' EXIT
printf 'Ab?\nAb?\nI~~\nJ??\n' > $T/ok.g6                       # sorted, with a duplicate
printf 'J?? 3 4\nI~~ 1\n' > $T/bad.g6                            # out of order
printf 'I~~ zz\nI~~ aa\n' > $T/field.g6                          # sorted by the first field, not as whole lines
printf 'B\na\n' > $T/clocale.g6                                  # C order: 'B' < 'a' (a locale sort would put a first)
bash $S $T/ok.g6 > $T/o 2>&1; check "sorted file with a duplicate: rc 0, line count" "0 sorted: $T/ok.g6 (4 lines)" "$? $(cat $T/o)"
bash $S $T/bad.g6 > $T/o 2>&1; check "unsorted file: rc 1, NOT SORTED with the offending line" "1 yes" "$? $(grep -q "NOT SORTED: $T/bad.g6:.*I~~" $T/o && echo yes)"
bash $S $T/field.g6 > /dev/null 2>&1; check "only the first field counts" 0 $?
bash $S $T/clocale.g6 > /dev/null 2>&1; check "LC_ALL=C order" 0 $?
zstd -q -c $T/ok.g6 > $T/ok.g6.zst; zstd -q -c $T/bad.g6 > $T/bad.g6.zst
bash $S $T/ok.g6.zst > /dev/null 2>&1; r1=$?; bash $S $T/bad.g6.zst > /dev/null 2>&1; r2=$?
check ".zst files: sorted 0, unsorted 1" "0 1" "$r1 $r2"
bash $S $T/ok.g6 $T/bad.g6 $T/ok.g6.zst > $T/o 2>&1; check "several files, one bad: rc 1, a line per file" "1 3" "$? $(grep -c . $T/o)"
bash $S $T/none.g6 > /dev/null 2>&1; check "unreadable file: rc 2" 2 $?
bash $S > /dev/null 2>&1; check "no argument: rc 2" 2 $?
echo "check_sorted: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
