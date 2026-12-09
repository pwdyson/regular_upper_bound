#!/bin/bash
# tests/test_geng656_slice.sh (2026-11-24) -- scripts/geng656_slice.sh, the coord.py / worker.py "binary" that counts geng656
# slices. Real part (with the geng656 of runs/ge656_n13_count_slice_20261106_021013, or GENG656=<path>; skipped if absent):
# order 8 in 4 slices -> the slice counts sum to 9,587 = the stored order-8 ge6_5_6 list, record / COUNT / DONE lines in the
# documented form, extra fleet args ignored, blank lines skipped, a last line without newline counted. Failure part (stub
# geng656 next to a copy of the script): bad token, residue >= mod, missing geng656, geng656 error, no ">Z" summary, bad
# --g656-mod -- each must end the script by SIGKILL (rc 137) so worker.py never reports a failed slice as a count.
# SCRIPT=<other copy> tests another copy. A few seconds.
set -u
cd "$(dirname "$0")"
S=${SCRIPT:-../scripts/geng656_slice.sh}
G=${GENG656:-../runs/ge656_n13_count_slice_20261106_021013/geng656}; [ -x "$G" ] || G=../bin/geng656   # (2026-12-07) make geng656
N8=../data/ge6_5_6/ge6_5_6_n8.g6
PASS=0; FAIL=0; SKIP=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/g656s_XXXXXX"); trap 'rm -rf $T' EXIT
# --- real geng656
if [ -x "$G" ] && [ -r "$N8" ]; then
  mkdir $T/real; cp "$S" $T/real/geng656_slice.sh; cp "$G" $T/real/geng656
  printf 'Sa\nSb\n\nSc\nSd' > $T/in4                                   # residues 0..3, a blank line, no final newline
  bash $T/real/geng656_slice.sh 6 $T/in4 $T/out --g656-order 8 --g656-mod 4 --omega 6 --alpha 5 > /dev/null 2>&1
  check "real: rc 0" 0 $?
  check "real: 4 record lines, order 8 -> 1008" 4 "$(awk '$1 == 1008' $T/out.g6 | wc -l)"
  check "real: tokens and residues" "Sa 0 Sb 1 Sc 2 Sd 3" "$(awk '$1 == 1008 {printf "%s%s %s", (NR > 1 ? " " : ""), $2, $3}' $T/out.g6)"
  want=$(grep -c . $N8)
  check "real: slice counts sum to the order-8 list ($want)" "$want" "$(awk '$1 == 1008 {s += $4} END {print s}' $T/out.g6)"
  check "real: COUNT line = that sum" "COUNT 8 $want" "$(grep '^COUNT ' $T/out.g6)"
  check "real: DONE 4 last" "DONE 4" "$(tail -1 $T/out.g6)"
  check "real: slice 1 = geng656 -u 8 1/4" "$("$G" -u 8 1/4 2>&1 | awk '$1 == ">Z" {print $2}')" "$(awk '$1 == 1008 && $3 == 1 {print $4}' $T/out.g6)"
else
  echo "SKIP: real geng656 part (no $G or $N8)"; SKIP=$((SKIP+1))
fi
# --- failures, with stubs
mk() { rm -rf $T/s; mkdir $T/s; cp "$S" $T/s/geng656_slice.sh; [ -n "$1" ] && { printf '%s\n' '#!/bin/bash' "$1" > $T/s/geng656; chmod +x $T/s/geng656; }; }
OKSTUB='echo ">Z 7 graphs generated in 0.01 sec" >&2'
run() { bash $T/s/geng656_slice.sh 6 $T/sin $T/sout "$@" > /dev/null 2> $T/serr; echo $?; }
mk "$OKSTUB"; printf 'Sb\nSc\n' > $T/sin
check "stub: good input rc 0, COUNT 14" "0 COUNT 13 14" "$(run) $(grep '^COUNT' $T/sout.g6)"
printf 'S12\n' > $T/sin;  check "digit token -> SIGKILL" 137 "$(run)"
printf 'Sx\n' > $T/sin;   check "bad letter token -> SIGKILL" 137 "$(run)"
printf 'Sbc\n' > $T/sin;  check "residue 12 >= mod 10 -> SIGKILL" 137 "$(run --g656-mod 10)"
printf 'Sb\n' > $T/sin;   check "--g656-mod 0 -> SIGKILL" 137 "$(run --g656-mod 0)"
mk "";                    check "no geng656 next to the script -> SIGKILL" 137 "$(run)"
mk 'echo boom >&2; exit 3'; check "geng656 error -> SIGKILL" 137 "$(run)"
mk 'echo ">A something else" >&2'; check "no >Z summary -> SIGKILL" 137 "$(run)"
mk 'echo ">Z many graphs generated in 0.01 sec" >&2'; check "non-numeric count -> SIGKILL" 137 "$(run)"
mk "$OKSTUB"; printf 'Sb\nS12\n' > $T/sin
check "a bad token after a good one: SIGKILL, no COUNT line written" "137 0" "$(run) $(grep -c '^COUNT' $T/sout.g6)"
echo "passed $PASS, failed $FAIL, skipped $SKIP"
[ $FAIL = 0 ]
