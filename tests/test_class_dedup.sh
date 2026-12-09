#!/bin/bash
# scripts/class_dedup.sh (2026-11-09), through the script with the real nauty tools. Fixture tests/data/check_clean_run_n18_clean.g6: 13
# order-18 witnesses (minimum >= 2, maximum 11). Relabelled copies and repeats -> the 13 canonical graphs; direct and complement
# frames; new / known / controls counted; done.ok only when every check passes: a graph outside the class, a known or control graph
# not found, a wrong count, a run.g6 mismatch, a non-canonical or unsorted known list, bad arguments.
set -u
cd "$(dirname "$0")"; G=$(cd .. && pwd); S=$G/scripts/class_dedup.sh; FX=$PWD/data/check_clean_run_n18_clean.g6
export LC_ALL=C; NB=/usr/bin
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS + 1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL + 1)); fi; }
[ -s "$FX" ] && [ -x $NB/nauty-labelg ] || { echo "FAIL: needs $FX and nauty"; exit 1; }
T=$(mktemp -d "${TMPDIR:-/tmp}/class_dedup_XXXXXX"); trap 'rm -rf "$T"' EXIT
K18='Q~~~~~~~~~~~~~~~~~~~~~~~~~w'
cat > "$T/rev.py" <<'EOF'
import sys
# reverse the vertex order of each g6 line
for line in sys.stdin:
    s = line.strip(); n = ord(s[0]) - 63
    bits = "".join(format(ord(c) - 63, "06b") for c in s[1:])
    a = {}; k = 0
    for j in range(1, n):
        for i in range(j):
            a[(i, j)] = bits[k]; k += 1
    out = "".join(a[(n - 1 - j, n - 1 - i)] for j in range(1, n) for i in range(j))
    out += "0" * ((6 - len(out) % 6) % 6)
    print(chr(n + 63) + "".join(chr(int(out[i:i + 6], 2) + 63) for i in range(0, len(out), 6)))
EOF
$NB/nauty-labelg -q < "$FX" 2> /dev/null | sort > "$T/canon.g6"
N=$(awk 'END { print NR }' "$T/canon.g6")
python3 -I "$T/rev.py" < "$T/canon.g6" > "$T/rev.g6"
check "fixture: the relabelled graphs differ from the canonical ones" 1 "$(cmp -s "$T/rev.g6" "$T/canon.g6" && echo 0 || echo 1)"
check "fixture: relabelling keeps the graphs" "$(cat "$T/canon.g6")" "$($NB/nauty-labelg -q < "$T/rev.g6" 2> /dev/null | sort)"
cat "$T/rev.g6" "$T/canon.g6" "$T/rev.g6" > "$T/comp.g6"; M=$((N * 3))
{ head -5 "$T/canon.g6"; echo "$K18" | $NB/nauty-labelg -q 2> /dev/null; } | sort > "$T/known.g6"
mkdir "$T/ctl"; sed -n 7p "$T/rev.g6" > "$T/ctl/a.g6"; echo "$K18" > "$T/ctl/out_of_class.g6"
echo "$K18" > "$T/ctl/x_complete.g6"
{ sed 's/$/ extra/' "$T/ctl/a.g6"; } > "$T/ctl/b.txt.g6"
C=(--min-degree 2: --max-degree 11 --min-free-gb 0)
ts='^\[20[0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9:]*\] '
sf() { bash "$S" "$@" > "$T/r.out" 2> "$T/r.err"; echo "$?"; }

# the main case
rc=$(sf --input "$T/comp.g6" --out "$T/a" --known "$T/known.g6" --expect-lines $M "${C[@]}" --controls "$T/ctl/*.g6" --jobs 3)
check "main: rc 0" 0 "$rc"
check "main: wit.g6 = the canonical fixture" "$(cat "$T/canon.g6")" "$(cat "$T/a/wit.g6")"
check "main: new = wit minus the known" "$(tail -n +6 "$T/canon.g6")" "$(cat "$T/a/new.g6")"
check "main: known.g6 = class members only" "$(head -5 "$T/canon.g6")" "$(cat "$T/a/known.g6")"
check "main: one control (the _complete file and K18 skipped)" 1 "$(awk 'END { print NR }' "$T/a/controls.g6")"
md() { md5sum < "$1" | cut -c1-32; }
check "main: done.ok" "$N $(md "$T/a/wit.g6") $((N - 5)) $(md "$T/a/new.g6")" "$(cat "$T/a/done.ok")"
L=$(ls "$T/a"/run_*.log); CE=$(ls "$T/a"/cert_*.txt)
check "main: RESULT line" 1 "$(grep -cE "^RESULT: wit .*wit.g6 \($N, md5 [0-9a-f]{32}\); new $((N - 5)) \(md5 [0-9a-f]{32}\); known in the class 5; controls 1; outside the class 0; missing known 0, controls 0; log .*; cert .*" "$T/r.out")"
check "main: log name timestamped" 1 "$(basename "$L" | grep -cE '^run_[0-9]{8}_[0-9]{6}\.log$')"
check "main: every log and cert line timestamped" 0 "$(awk -v r="$ts" '$0 !~ r { b++ } END { print b + 0 }' "$L" "$CE")"
check "main: command logged" 1 "$(grep -c 'command: cd .*class_dedup.sh --input' "$L")"
check "main: no scratch files left" "" "$(ls "$T/a" | grep -E '^w_|known_head|comm.err')"

# complement frame
$NB/nauty-complg -q < "$T/rev.g6" > "$T/compl.g6"
rc=$(sf --input "$T/compl.g6" --out "$T/b" --known "$T/known.g6" --expect-lines $N "${C[@]}" --complement)
check "complement: rc 0 and the same list" "0 $(cat "$T/canon.g6")" "$rc $(cat "$T/b/wit.g6")"
rc=$(sf --input "$T/compl.g6" --out "$T/b2" --known "$T/known.g6" --expect-lines $N "${C[@]}")
check "complement frame without --complement: fails, no done.ok" "1 no" "$rc $([ -e "$T/b2/done.ok" ] && echo yes || echo no)"

# run.g6 check
{ echo "K abc w5:5:10=PASS"; sed 's/^/C /' "$T/rev.g6"; echo "GLUED 1 2"; } > "$T/run.g6"
rc=$(sf --input "$T/rev.g6" --out "$T/c" --known "$T/known.g6" --expect-lines $N "${C[@]}" --run-g6 "$T/run.g6")
check "run.g6 matches: rc 0" 0 "$rc"
sed '2d' "$T/run.g6" > "$T/run2.g6"
check "run.g6 differs: rc 1" 1 "$(sf --input "$T/rev.g6" --out "$T/c2" --known "$T/known.g6" --expect-lines $N "${C[@]}" --run-g6 "$T/run2.g6")"

# checks that must fail, with no done.ok
fails() { local name=$1 dir=$2; shift 2; rc=$(sf "$@" --out "$T/$dir"); check "$name: rc 1, no done.ok" "1 no" "$rc $([ -e "$T/$dir/done.ok" ] && echo yes || echo no)"; }
fails "graph outside the class" d1 --input "$T/rev.g6" --known "$T/known.g6" --expect-lines $N --min-degree 2: --max-degree 10 --min-free-gb 0
head -n $((N - 1)) "$T/rev.g6" > "$T/short.g6"
$NB/nauty-labelg -q < "$T/rev.g6" 2> /dev/null | sort > "$T/k_all.g6"
fails "a known graph not found" d2 --input "$T/short.g6" --known "$T/k_all.g6" --expect-lines $((N - 1)) "${C[@]}"
mkdir "$T/ctl2"; cat "$T/rev.g6" > "$T/ctl2/a.g6"
fails "a control graph not found" d3 --input "$T/short.g6" --known "$T/known.g6" --expect-lines $((N - 1)) "${C[@]}" --controls "$T/ctl2/*.g6"
fails "wrong --expect-lines" d4 --input "$T/rev.g6" --known "$T/known.g6" --expect-lines $((N + 1)) "${C[@]}"
python3 -I "$T/rev.py" < "$T/known.g6" | sort > "$T/noncanon.g6"
fails "non-canonical known list" d5 --input "$T/rev.g6" --known "$T/noncanon.g6" --expect-lines $N "${C[@]}"
sort -r "$T/canon.g6" > "$T/unsorted.g6"
fails "unsorted known list" d6 --input "$T/rev.g6" --known "$T/unsorted.g6" --expect-lines $N "${C[@]}"
check "the unsorted list's stop names the cause" 1 "$(grep -c 'not sorted' "$T"/d6/run_*.log)"
{ cat "$T/rev.g6"; echo 'not a graph'; } > "$T/corrupt.g6"
fails "corrupt input line" d7 --input "$T/corrupt.g6" --known "$T/known.g6" --expect-lines $((N + 1)) "${C[@]}"
check "the corrupt line reached the labelling stage" 1 "$(ls "$T"/d7/run_*.log | wc -l)"
check "the corrupt line is a STOP, not a silent drop" 1 "$(grep -c 'STOP' "$T"/d7/run_*.log)"

# bad arguments
check "unknown option" 1 "$(sf --input "$T/rev.g6" --out "$T/e1" --known "$T/known.g6" --expect-lines $N "${C[@]}" --bogus)"
check "bad --min-degree" 1 "$(sf --input "$T/rev.g6" --out "$T/e2" --known "$T/known.g6" --expect-lines $N --min-degree x --max-degree 11)"
check "--expect-lines required" 1 "$(sf --input "$T/rev.g6" --out "$T/e3" --known "$T/known.g6" "${C[@]}")"
check "missing input, no out dir" "1 no" "$(sf --input "$T/none" --out "$T/e4" --known "$T/known.g6" --expect-lines 1 "${C[@]}") $([ -e "$T/e4" ] && echo yes || echo no)"
check "non-empty --out refused" 1 "$(sf --input "$T/rev.g6" --out "$T/a" --known "$T/known.g6" --expect-lines $N "${C[@]}")"
echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
