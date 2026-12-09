#!/bin/bash
# test_make_data_md.sh (2026-12-08) -- scripts/make_data_md.py on a fixture manifest:
#  (1) every manifest row appears exactly once (by md5), families in order ge6 before eq6, by s then t;
#  (2) counts: an order counted but not in the manifest -> "not stored (counted...)" with its count; a count of 0 ->
#      "none exist"; an order between known ones with no count -> "not generated" with "--"; a family whose counts file is not in the
#      manifest gets no count rows;
#  (3) a NOTES order column puts a differently named file in that order's row (and not again below);
#  (4) where: under 50 MB -> GitHub; the bundle; a stored file with its size (--stored) and the xz size (--xz);
#  (5) refusals: a wrong header, a file outside a family directory (rc != 0).
cd "$(dirname "$0")/.." || exit 1
T=$(mktemp -d "${TMPDIR:-/tmp}/datamd_test_XXXXXX"); trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
P="python3 -I scripts/make_data_md.py"
printf 'file\tbytes_uncompressed\tlines\tmd5_uncompressed\tstored_as\tmd5_stored\n' > $T/m
printf 'eq6_3_3/eq6_3_3_n2.g6\t6\t2\taaaa0001\tsmall_files.tar.zst\t-\n' >> $T/m
printf 'ge6_3_4/ge6_3_4_n1.g6\t2\t1\taaaa0002\tsmall_files.tar.zst\t-\n' >> $T/m
printf 'ge6_3_4/ge6_3_4_n5.g6\t60000000\t9\taaaa0003\tge6_3_4/ge6_3_4_n5.g6.zst\tz\n' >> $T/m
printf 'ge6_3_4/ge6_3_4_counts.txt\t40\t4\taaaa0004\tsmall_files.tar.zst\t-\n' >> $T/m
printf 'ge6_3_4/ge6_3_4_n7_list.g6\t70\t7\taaaa0005\tsmall_files.tar.zst\t-\n' >> $T/m
printf 'ge6_2_9/ge6_2_9_witness.g6\t10\t1\taaaa0006\tsmall_files.tar.zst\t-\n' >> $T/m
printf 'ge6_3_4/ge6_3_4_n9_extra.g6\t60000000\t3\taaaa0007\tge6_3_4/ge6_3_4_n9_extra.g6.zst\tz\n' >> $T/m
mkdir -p $T/d/ge6_3_4 $T/d/ge6_2_9 $T/s/ge6_3_4 $T/x/ge6_3_4
printf 'COUNT 1 1\nCOUNT 2 2\nCOUNT 5 9\nCOUNT 8 0\n' > $T/d/ge6_3_4/ge6_3_4_counts.txt
printf 'COUNT 1 1\nCOUNT 3 5\n' > $T/d/ge6_2_9/ge6_2_9_counts.txt          # not in the manifest: ignored
head -c 1234567 /dev/zero > $T/s/ge6_3_4/ge6_3_4_n5.g6.zst; head -c 345678 /dev/zero > $T/x/ge6_3_4/ge6_3_4_n5.g6.xz
printf '# HEAD\n' > $T/h
printf '# notes\nge6_3_4/ge6_3_4_n7_list.g6\tthe complete order-7 list\t7\nge6_2_9/ge6_2_9_witness.g6\tone witness\n' > $T/n
$P $T/m $T/h $T/n --data $T/d --stored $T/s --xz $T/x > $T/o 2> $T/e; rc=$?
check "(1) rc 0; every manifest md5 exactly once" "0 7" "$rc $(grep -oE 'aaaa000[0-9]' $T/o | sort | uniq -c | awk '$1 == 1' | wc -l)"
check "(1) family order: ge6_2_9, ge6_3_4, eq6_3_3" "ge6_2_9 ge6_3_4 eq6_3_3" "$(grep -oE '^### [a-z0-9_]+' $T/o | cut -c5- | tr '\n' ' ' | sed 's/ $//')"
check "(2) counted, not in manifest: order 2 not stored with its count" 1 "$(grep -c '^| 2 | 2 | -- | -- | not stored (counted; too large to keep) |$' $T/o)"
check "(2) count 0: none exist" 1 "$(grep -c '^| 8 | 0 | -- | -- | none exist' $T/o)"
check "(2) gaps 3, 4, 6 with no count: not generated, --" 3 "$(grep -cE '^\| [346] \| -- \| -- \| -- \| not generated \|$' $T/o)"
check "(2) a family without its counts file: no count rows" 0 "$(sed -n '/### ge6_2_9/,/### ge6_3_4/p' $T/o | grep -cE 'not stored|not generated')"
check "(2) no README reference (DATA.md goes to Zenodo alone)" 0 "$(grep -c 'README' $T/o)"
check "(3) the NOTES order puts the list in row 7, once" "1 1" "$(grep -c '^| 7: `ge6_3_4_n7_list.g6`, the complete order-7 list | 7 |' $T/o) $(grep -c 'ge6_3_4_n7_list' $T/o)"
check "(4) small -> GitHub; bundle" 1 "$(grep -c '^| 1 | 1 | 2 | `aaaa0002` | GitHub; Zenodo bundle |' $T/o)"
check "(4) large: its file, size, xz size; not GitHub" 1 "$(grep -c '^| 5 | 9 | 60,000,000 | `aaaa0003` | Zenodo `ge6_3_4_n5.g6.zst` (1.2 MB); xz: 0.3 MB |' $T/o)"
check "(4) a large non-catalogue file below the orders, no xz" 1 "$(grep -c '^| `ge6_3_4_n9_extra.g6` | 3 | 60,000,000 | `aaaa0007` | Zenodo `ge6_3_4_n9_extra.g6.zst` |' $T/o)"
check "(4) totals line" 1 "$(grep -c '^In all: 7 files, 27 graphs and count lines' $T/o)"
sed '1s/lines/nlines/' $T/m > $T/m2; $P $T/m2 $T/h $T/n > /dev/null 2>&1
check "(5) wrong header refused" 1 "$?"
{ cat $T/m; printf 'loose.g6\t1\t1\tx\tsmall_files.tar.zst\t-\n'; } > $T/m3; $P $T/m3 $T/h $T/n > /dev/null 2>&1
check "(5) file outside a family refused" 1 "$?"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
