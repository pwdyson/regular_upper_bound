#!/bin/bash
# test_vbv_checks.sh (2026-11-19) -- scripts/vbv_checks.sh + src/vbvdel.c on a fixture search dir: levels 21-25 of the positive
# control search runs/eq27_d15_vbv_20261112_174300/ctl (B = the non-neighbourhood of vertex 23 of order-25 witness 2; level 25 =
# that witness), tests/data/vbv/ctl_top/, and the 8 order-25 witnesses (tests/data/vbv/wit/):
#  (1) vbvdel del = scripts/g6_deletions.py's deletions of the vertices not adjacent to vertex 0; vbvdel caps keeps / drops;
#  (2) the real levels: V3 PASS for k = 22..25, V5 PASS for k = 22..25, V2 PASS at n = 25 (the witness found), rc 0, manifest;
#  (3) mutant: one graph removed from level 22 (a deletion of a level-23 graph): V3 k = 23 FAIL, rc 1;
#  (4) mutant: the order-25 witness removed from level 25: V2 n = 25 FAIL;
#  (5) the same dir with caps from level 22 (smoke: runs, rc 0).
# Needs the search's binaries (HYB, RF; default the run dir's bin/) and bin/rangeki_avx2; skipped (rc 0, SKIP line) without them.
cd "$(dirname "$0")/.." || exit 1
G=$PWD; F=$G/tests/data/vbv
# HYB / RF: the run's binaries if present, else this tree's builds (make bin/rangeki_hybrid_avx2 bin/rootfilter; 2026-12-07)
RB=$G/runs/eq27_d15_vbv_20261112_174300/bin; [ -x $RB/rangeki_hybrid_avx2 ] || RB=$G/bin
export HYB=${HYB:-$RB/rangeki_hybrid_avx2} RF=${RF:-$RB/rootfilter}
export PLAIN=${PLAIN:-$G/bin/rangeki_avx2} LABELG=${LABELG:-/usr/bin/nauty-labelg} COMPLG=${COMPLG:-/usr/bin/nauty-complg} WIT=$F/wit
for x in "$HYB" "$RF" "$PLAIN" "$LABELG" "$COMPLG"; do [ -x "$x" ] || { echo "SKIP: $x missing"; exit 0; }; done
T=$(mktemp -d "${TMPDIR:-/tmp}/vbv_test_XXXXXX"); trap 'rm -rf "$T"' EXIT
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
cc -O2 -o $T/vbvdel src/vbvdel.c || { echo "FAIL: build"; exit 1; }; export VBVDEL=$T/vbvdel
ulimit -v 4000000 2> /dev/null
# (1)
head -5 $F/ctl_top/lev22.g6 > $T/l5.g6
check "(1) vbvdel del = g6_deletions.py of the vertices >= 12 (here = the non-neighbours of 0)" "same 50" \
  "$(cmp -s <($T/vbvdel del < $T/l5.g6 | sort) <(python3 -I scripts/g6_deletions.py < $T/l5.g6 | awk '$3 >= 12 {print $1}' | sort) && echo same) $($T/vbvdel del < $T/l5.g6 | wc -l)"
check "(1) vbvdel caps: 30 30 keeps all, 1 1 none; a bad line exits 2" "5 0 2" \
  "$($T/vbvdel caps 30 30 < $T/l5.g6 | wc -l) $($T/vbvdel caps 1 1 < $T/l5.g6 | wc -l) $(echo '~~bad' | $T/vbvdel del > /dev/null 2>&1; echo $?)"
# (2)
cp -r $F/ctl_top $T/s; bash scripts/vbv_checks.sh $T/o $T/s > /dev/null 2>&1; rc=$?; L=$(ls $T/o/vbv_checks_*.log)
check "(2) real levels: rc 0, no FAIL line, summary 0" "0 0 1" "$rc $(grep -c '\] FAIL ' $L) $(grep -c 'done: 0 FAIL lines' $L)"
check "(2) V3 PASS for k = 22..25" "22 23 24 25" "$(grep -o 'PASS s V3 k=[0-9]*' $L | sed 's/.*k=//' | paste -sd' ')"
check "(2) V5 PASS for k = 22..25" "22 23 24 25" "$(grep -o 'PASS s V5 k=[0-9]*' $L | sed 's/.*k=//' | paste -sd' ')"
check "(2) V2: the order-25 witness rooted and found in lev25" "1" "$(grep -c 'PASS s V2 n=25: [1-9][0-9]* rooted witnesses, not in lev25: 0' $L)"
check "(2) manifest: 5 levels, same labelling, every log line timestamped" "5 5 0" \
  "$(grep -c . $T/o/s/manifest.txt) $(grep -c 'labelling same' $T/o/s/manifest.txt) $(grep -vc '^\[20[0-9-]* [0-9:]*\] ' $L)"
# (3)
cp -r $F/ctl_top $T/m3; x=$($T/vbvdel del < $F/ctl_top/lev23.g6 | $LABELG -q -fa 2> /dev/null | sort -u | head -1)
grep -vxF -- "$x" $F/ctl_top/lev22.g6 > $T/m3/lev22.g6
bash scripts/vbv_checks.sh $T/o3 $T/m3 > /dev/null 2>&1; rc=$?; L3=$(ls $T/o3/vbv_checks_*.log)
check "(3) a graph removed from lev22: V3 k=23 FAIL (1 missing), rc 1" "1 1" "$rc $(grep -c 'FAIL m3 V3 k=23: .* not in lev22: 1;' $L3)"
# (4)
cp -r $F/ctl_top $T/m4; : > $T/m4/lev25.g6
bash scripts/vbv_checks.sh $T/o4 $T/m4 > /dev/null 2>&1; rc=$?; L4=$(ls $T/o4/vbv_checks_*.log)
check "(4) lev25 emptied: V2 n=25 FAIL, rc 1" "1 1" "$rc $(grep -c 'FAIL m4 V2 n=25' $L4)"
# (5)
bash scripts/vbv_checks.sh $T/o5 $T/s:22 > /dev/null 2>&1; rc=$?; L5=$(ls $T/o5/vbv_checks_*.log)
check "(5) caps from 22: rc 0, V5 runs with caps" "0 1" "$rc $(grep -c 'V5 k=22: .* (caps)' $L5)"
# (6) per-search state: e (only an empty lev21) then s6 (no lev21): s6's lowest level 22 has no V3 (old code: e's N21 leaked,
#     s6 V3 k=22 FAIL against e's empty lev21 -- the macOS host's b4 / lev12 false FAIL, 2026-11-19)
mkdir $T/e; cp $F/ctl_top/coB.g6 $T/e/; : > $T/e/lev21.g6; cp -r $F/ctl_top $T/s6; rm $T/s6/lev21.g6
bash scripts/vbv_checks.sh $T/o6 $T/e $T/s6 > /dev/null 2>&1; L6=$(ls $T/o6/vbv_checks_*.log)
check "(6) no state leaks between searches: s6 0 FAIL, no V3 k=22" "0 0" "$(grep -c '\] FAIL s6 ' $L6) $(grep -c 's6 V3 k=22' $L6)"
echo "vbv_checks: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
