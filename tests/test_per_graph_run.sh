#!/bin/bash
# Test for scripts/per_graph_run.sh (2026-10-29): graphs containing '\' reach the command unchanged (the xargs bug it
# replaces is shown first), outputs come back in input order, and every refusal fires: bad g6 (with its line number),
# a repeated graph, a non-empty output dir, a failing command, a bad --jobs.
set -u
cd "$(dirname "$0")"
R=../scripts/per_graph_run.sh
T=$(mktemp -d "${TMPDIR:-/tmp}/pgr_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
printf '%s\n' 'J~vd}\{???_' 'J~zb\JHC?__' 'J~\{CA@_kE?' 'J~\{CE@__@_' 'J~]u~WN???_' > $T/in.g6
check "the bug it replaces: xargs strips the backslash" 'J~{CA@_kE?' "$(sed -n 3p $T/in.g6 | xargs -n 1 echo)"
cat > $T/echo.sh <<'EOF'
#!/bin/bash
cat "$1" > "$2"
EOF
chmod +x $T/echo.sh
out=$(bash $R --input $T/in.g6 --cmd $T/echo.sh --outdir $T/o1 --jobs 3 2>&1); rc=$?
check "runs: rc 0" "0" "$rc"
check "outputs = inputs, in input order (backslashes kept)" "$(cat $T/in.g6)" "$(cat $T/o1/all.out)"
check "summary line" "1" "$(echo "$out" | grep -c '^per_graph_run: 5 graphs, all rc 0')"
# a real command: glue_mac --list-rows (built here) echoes each g6
gcc -O3 -march=x86-64-v2 -I../src -o $T/gm ../src/glue_mac.c 2> /dev/null || { echo "FAIL: glue_mac build"; exit 1; }
cat > $T/rows.sh <<EOF
#!/bin/bash
$T/gm --omega 6 --alpha 5 --maxreg 6 --list-rows "\$1" > "\$2"
EOF
chmod +x $T/rows.sh
bash $R --input $T/in.g6 --cmd $T/rows.sh --outdir $T/o2 --jobs 2 > /dev/null 2>&1; rc=$?
check "glue_mac --list-rows per graph: rc 0, g6 unchanged" "0 $(cat $T/in.g6 | tr '\n' ' ')" "$rc $(cut -d' ' -f1 $T/o2/all.out | tr '\n' ' ')"
# refusals
sed '2s/\\//' $T/in.g6 > $T/bad.g6
err=$(bash $R --input $T/bad.g6 --cmd $T/echo.sh --outdir $T/o3 2>&1); rc=$?
check "stripped g6 refused at line 2" "1 1" "$rc $(echo "$err" | grep -c 'bad g6 at line 2: length 10 for order 11 (want 11)')"
{ cat $T/in.g6; sed -n 1p $T/in.g6; } > $T/rep.g6
err=$(bash $R --input $T/rep.g6 --cmd $T/echo.sh --outdir $T/o4 2>&1); rc=$?
check "repeated graph refused" "1 1" "$rc $(echo "$err" | grep -c 'repeated graph')"
err=$(bash $R --input $T/in.g6 --cmd $T/echo.sh --outdir $T/o1 2>&1); rc=$?
check "non-empty output dir refused" "1 1" "$rc $(echo "$err" | grep -c 'is not empty')"
cat > $T/fail3.sh <<'EOF'
#!/bin/bash
grep -q 'kE?' "$1" && exit 3; cat "$1" > "$2"
EOF
chmod +x $T/fail3.sh
err=$(bash $R --input $T/in.g6 --cmd $T/fail3.sh --outdir $T/o5 2>&1); rc=$?
check "a failing graph is reported" "1 1 3" "$rc $(echo "$err" | grep -c '1 graphs with a nonzero return code') $(cat $T/o5/3.rc)"
err=$(bash $R --input $T/in.g6 --cmd $T/echo.sh --outdir $T/o6 --jobs x 2>&1); rc=$?
check "bad --jobs refused" "1 1" "$rc $(echo "$err" | grep -c 'positive integer')"
# --order and positive controls (process items 4, 5)
err=$(bash $R --input $T/in.g6 --cmd $T/echo.sh --outdir $T/o7 --order 12 2>&1); rc=$?
check "--order mismatch refused" "1 1" "$rc $(echo "$err" | grep -c 'line 1 of .* is not of order 12')"
bash $R --input $T/in.g6 --cmd $T/echo.sh --outdir $T/o8 --order 11 > /dev/null 2>&1; check "--order match accepted" "0" "$?"
sed -n '1,2p' $T/in.g6 > $T/ctl.g6
out=$(bash $R --input $T/in.g6 --cmd $T/echo.sh --outdir $T/o9 --control $T/ctl.g6 --control-expect '^J~' 2>&1); rc=$?
check "positive control passes" "0 1" "$rc $(echo "$out" | grep -c 'control: 2 graphs, all match')"
err=$(bash $R --input $T/in.g6 --cmd $T/echo.sh --outdir $T/o10 --control $T/ctl.g6 --control-expect 'PASS' 2>&1); rc=$?
check "positive control that does not match stops the run before the input" "1 1 0" "$rc $(echo "$err" | grep -c 'positive control: graph 1 of') $(ls $T/o10 | grep -c '^[0-9]*\.rc$')"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
