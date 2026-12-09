#!/bin/bash
# scripts/record_command.sh (2026-11-08): the recorded command reruns with the same arguments (spaces, quotes,
# backslashes, $, g6 characters, an empty argument), from the same directory; command_<ts>.log lines are timestamped;
# resume.sh is written once, kept on a later call, with a warning when that call's command differs.
# And each launcher (pool_filter_deep.sh, glue_deep.sh, extend_range_k_i_deep.sh) sources it after creating the work dir.
set -u
cd "$(dirname "$0")"; S=$(cd ../scripts && pwd)
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS + 1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL + 1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/record_cmd_XXXXXX"); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/wd dir" "$T/cwd"
cat > "$T/show.sh" <<'EOF'
#!/bin/bash
# prints its cwd and each argument on its own line, NUL-safe enough for the test
pwd; for a in "$@"; do printf '<%s>\n' "$a"; done
EOF
ARGS=(--pf-args "--omega 6 --alpha 5 --window 6:6:15" --input 'a b/c.g6' "it's" 'back\slash' '$HOME' 'Q?`~^_' '' '--x="y z"')
( cd "$T/cwd" && source "$S/record_command.sh" && record_command "$T/wd dir" "$T/show.sh" "${ARGS[@]}" ) > "$T/rc1.out" 2>&1
check "record_command: rc 0, says where" 1 "$(grep -c 'command recorded: ' "$T/rc1.out")"
check "one command_<ts>.log with one timestamped line" "1 1" "$(ls "$T/wd dir"/command_*.log | wc -l) $(grep -c '^\[20[0-9-]* [0-9:]*\] cd ' "$T/wd dir"/command_*.log)"
want=$( cd "$T/cwd" && bash "$T/show.sh" "${ARGS[@]}" )
got=$( cd / && bash "$T/wd dir/resume.sh" )
check "resume.sh reruns in the same cwd with the same arguments" "$want" "$got"
sleep 1   # a new second: a second command_<ts>.log
( cd "$T/cwd" && source "$S/record_command.sh" && record_command "$T/wd dir" "$T/show.sh" "${ARGS[@]}" ) > "$T/rc2.out" 2>&1
check "same command again: no warning, a second log" "0 2" "$(grep -c WARNING "$T/rc2.out") $(ls "$T/wd dir"/command_*.log | wc -l)"
before=$(md5sum < "$T/wd dir/resume.sh")
( cd "$T/cwd" && source "$S/record_command.sh" && record_command "$T/wd dir" "$T/show.sh" --other ) > "$T/rc3.out" 2>&1
check "a different command: warning, resume.sh kept" "1 $before" "$(grep -c 'WARNING: .*holds a different command' "$T/rc3.out") $(md5sum < "$T/wd dir/resume.sh")"
mkdir -p "$T/none"
( cd "$T/cwd" && source "$S/record_command.sh" && record_command "$T/none" "$T/show.sh" ) > /dev/null 2>&1
check "no arguments: resume.sh reruns with none" "$T/cwd" "$(bash "$T/none/resume.sh")"
for f in pool_filter_deep.sh glue_deep.sh extend_range_k_i_deep.sh; do
    [ -f "$S/$f" ] || { echo "SKIP: $f (the fleet launchers are not in the code release)"; continue; }
    check "$f: saves ORIG_ARGS before parsing, records after mkdir -p \$WORKDIR" "1 1" \
        "$(grep -c '^ORIG_ARGS=("$@")' "$S/$f") $(grep -A1 '^mkdir -p "$WORKDIR"$' "$S/$f" | grep -c 'record_command "$WORKDIR" "$0"')"
done
echo; echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
