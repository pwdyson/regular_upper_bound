#!/bin/bash
# scripts/check_clean_run.sh (2026-11-09): all clean -> rc 0 with RESULT / LEDGER lines (counts, md5, log and cert paths); a
# dirty graph anywhere in unsorted input -> rc 3, exactly that graph in dirty.g6, no LEDGER line; bad arguments, wrong count or
# md5, a failing control and a lying or crashing binary (mocks) -> rc 1, no LEDGER line. Fixture: tests/data/
# check_clean_run_n18_clean.g6 (13 order-18 ge6_5_6 witnesses of maximum degree 11).
set -u
cd "$(dirname "$0")"; TD=$PWD; G=$(cd .. && pwd); S=$G/scripts/check_clean_run.sh; REAL=$G/bin/check_clean; FX=$TD/data/check_clean_run_n18_clean.g6
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS + 1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL + 1)); fi; }
[ -x "$REAL" ] && [ -s "$FX" ] || { echo "FAIL: needs $REAL and $FX"; exit 1; }
T=$(mktemp -d "${TMPDIR:-/tmp}/check_clean_run_XXXXXX"); trap 'rm -rf "$T"' EXIT
K18='Q~~~~~~~~~~~~~~~~~~~~~~~~~w'
OPT=(--k 6 --omega 5 --alpha 6 --threads 2)
N=$(awk 'END { print NR }' "$FX")
ts='^\[20[0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9:]*\] '
allts() { awk -v r="$ts" '$0 !~ r { b++ } END { print b + 0 }' "$@"; }

# all clean; 80 copies so the counts need a thousands separator
for i in $(seq 80); do cat "$FX"; done > "$T/big.g6"
BIGN=$((N * 80)); M=$(md5sum < "$T/big.g6" | cut -c1-32); FMT=$(echo $BIGN | sed -E 's/^([0-9])([0-9]{3})$/\1,\2/')
bash "$S" --input "$T/big.g6" --out "$T/a" --expect $BIGN --expect-md5 $M "${OPT[@]}" > "$T/a.out" 2> "$T/a.err"; rc=$?
check "all clean: rc 0" 0 $rc
L=$(ls "$T/a"/run_*.log); C=$(ls "$T/a"/cert_*.txt)
check "RESULT line: counts and md5" 1 "$(grep -c "^RESULT: .*$FMT graphs; md5 $M; clean $FMT; dirty 0; options --k 6 --omega 5 --alpha 6; log $L; cert $C\$" "$T/a.out")"
check "LEDGER line: counts, log, md5" 1 "$(grep -cF "LEDGER: check_clean (5,6) of all: $FMT clean, 0 dirty, clean output identical to the input ($L); md5 $M" "$T/a.out")"
check "the log ends with RESULT, LEDGER, done" "RESULT: LEDGER: done" "$(tail -3 "$L" | cut -d' ' -f3 | tr '\n' ' ' | sed 's/ $//')"
check "log name carries a timestamp" 1 "$(basename "$L" | grep -cE '^run_[0-9]{8}_[0-9]{6}\.log$')"
check "every log and cert line is timestamped" 0 "$(allts "$L" "$C")"
check "the command is logged" 1 "$(grep -c 'command: cd .*check_clean_run.sh --input' "$L")"
check "the cert records binary md5 (a copy of the real one)" 1 "$(grep -c "bin/check_clean md5 $(md5sum < "$REAL" | cut -c1-32)" "$C")"
check "control passed" 1 "$(grep -c 'control (first input graph + K_18).*passed: yes' "$L")"
check "no dirty.g6" no "$([ -e "$T/a/dirty.g6" ] && echo yes || echo no)"

# dirty graphs in the middle of unsorted input (no omega / alpha in the label test below)
{ sed -n 5p "$FX"; sed -n 2p "$FX"; echo "$K18"; sed -n 9p "$FX"; echo "$K18"; sed -n 1p "$FX"; } > "$T/mix.g6"
bash "$S" --input "$T/mix.g6" --out "$T/b" --expect 6 "${OPT[@]}" > "$T/b.out" 2> "$T/b.err"; rc=$?
check "dirty graph: rc 3" 3 $rc
check "dirty.g6 is exactly the two K18" "$K18 $K18" "$(tr '\n' ' ' < "$T/b/dirty.g6" | sed 's/ $//')"
check "RESULT counts clean 4, dirty 2" 1 "$(grep -c '6 graphs; md5 .*; clean 4; dirty 2;' "$T/b.out")"
check "no LEDGER line when dirty" 0 "$(grep -c LEDGER "$T/b.out")"
check "second-pass temp removed" no "$([ -e "$T/b/clean_pass2.g6" ] && echo yes || echo no)"

# refusals
sf() { bash "$S" "$@" > "$T/r.out" 2> "$T/r.err"; echo "$? $(grep -c LEDGER "$T/r.out")"; }
check "wrong --expect: rc 1" "1 0" "$(sf --input "$FX" --out "$T/c1" --expect $((N + 1)) "${OPT[@]}")"
check "wrong --expect-md5: rc 1" "1 0" "$(sf --input "$FX" --out "$T/c2" --expect $N --expect-md5 00000000000000000000000000000000 "${OPT[@]}")"
check "missing input: rc 1" "1 0" "$(sf --input "$T/none.g6" --out "$T/c3" --expect 1 "${OPT[@]}")"
check "missing input creates no out dir" no "$([ -e "$T/c3" ] && echo yes || echo no)"
check "--expect required" "1 0" "$(sf --input "$FX" --out "$T/c4" "${OPT[@]}")"
check "non-numeric --expect" "1 0" "$(sf --input "$FX" --out "$T/c5" --expect 1x "${OPT[@]}")"
check "unknown option" "1 0" "$(sf --input "$FX" --out "$T/c6" --expect $N --bogus 1)"
check "order below --k: rc 1" "1 0" "$(sf --input "$FX" --out "$T/c7" --expect $N --k 19 --threads 1)"
mkdir "$T/c8"; touch "$T/c8/x"
check "non-empty --out refused" "1 0" "$(sf --input "$FX" --out "$T/c8" --expect $N "${OPT[@]}")"
mkdir "$T/c9"; echo 1 > "$T/c9/jobs.txt"
check "--out with only jobs.txt accepted" "0 1" "$(sf --input "$FX" --out "$T/c9" --expect $N --k 6 --omega 5 --alpha 6)"
check "jobs.txt sets the threads" 1 "$(grep -c 'threads 1$' "$T"/c9/run_*.log)"
echo "$K18" > "$T/k.g6"
check "first graph dirty: control stops, rc 1" "1 0" "$(sf --input "$T/k.g6" --out "$T/c10" --expect 1 "${OPT[@]}")"

# mocks: real on the control, then misbehave (or, for nocheck, misbehave on the control too)
mock() { printf '#!/bin/bash\ncase "$1" in *control.g6) %s ;; esac\n%s\n' "$2" "$3" > "$T/$1"; chmod +x "$T/$1"; }
R="exec $REAL \"\$@\""
mock nocheck 'cat "$1"; echo "check_clean: total=2 clean=2 (100.0%) dirty=0 (0.0%)" >&2; exit 0' 'exit 0'
mock crash "$R" 'exit 5'
mock trunc "$R" 'n=$(awk "END { print NR }" "$1"); head -n $((n - 1)) "$1"; echo "check_clean: total=$n clean=$n (100.0%) dirty=0 (0.0%)" >&2; exit 0'
mock badsum "$R" 'cat "$1"; echo "check_clean: total=1 clean=1 (100.0%) dirty=0 (0.0%)" >&2; exit 0'
for m in nocheck crash trunc badsum; do
  check "mock $m: stopped, rc 1, no LEDGER" "1 0" "$(sf --input "$FX" --out "$T/m_$m" --expect $N --bin "$T/$m" "${OPT[@]}")"
done
check "mock nocheck: stopped at the control" 1 "$(grep -c 'STOP: control failed' "$T"/m_nocheck/run_*.log)"
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
