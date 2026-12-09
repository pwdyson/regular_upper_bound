#!/bin/bash
# verify_window_log.sh --cases with a subset of a record's cases (2026-10-22): codes of cases not asked for are skipped
# (not counted, not checked), and a line's kept/pruned decision is checked only when all its cases are asked for (it
# depends on all of them). Fixture: the 5 T <= 33 record-sample lines (order 13, cases 19:D,18:n,17:U, kept) whose case-19
# D the sample verification could not confirm, plus the 11 aux lines (19:R, deletions retried by --window-end-deletions)
# of the full record that confirm them.
# (1) --cases 19 --require-d: 0 disagreements, 5 D confirmed, 16 decisions not checked (the old code: 5 "kept but every
#     applicable case is K/R/D/I"); (2) all three cases: 0 disagreements; (3) without the aux lines the 5 D are not
#     confirmed (5 disagreements), so the D check still runs for the case asked for. VWL=<other verifier> tests another copy.
set -e
cd "$(dirname "$0")"
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/vwl_cases_XXXXXX"); trap 'rm -rf $T' EXIT
V=${VWL:-../scripts/verify_window_log.sh}
cat > $T/log <<'EOF'
13 L_?R?WWHw^a~M~ kappa=20+ cases=19:D,18:n,17:U decision=kept
13 LCGA_WcBXNj^\~ kappa=20+ cases=19:D,18:n,17:U decision=kept
13 LA?M@GgBYdf~N~ kappa=20+ cases=19:D,18:n,17:U decision=kept
13 L?EAaOcExnd~Z~ kappa=19 cases=19:D,18:n,17:U decision=kept
13 L?P_cEOJ_fdnV~ kappa=21+ cases=19:D,18:n,17:U decision=kept
12 K_O_h_NJw~f^ kappa=20+ cases=19:R,18:.,17:. decision=aux
12 K_O_h_NJw~f^ kappa=20+ cases=19:R,18:.,17:. decision=aux
12 KDO?YGNMzNm~ kappa=21+ cases=19:R,18:.,17:. decision=aux
12 K_O_h_NJw~f^ kappa=20+ cases=19:R,18:.,17:. decision=aux
12 KCCbAGzFx^j~ kappa=20+ cases=19:R,18:.,17:. decision=aux
12 K_O_h_NJw~f^ kappa=20+ cases=19:R,18:.,17:. decision=aux
12 K_O_h_NJw~f^ kappa=20+ cases=19:R,18:.,17:. decision=aux
12 K?CmACpFX~f~ kappa=20+ cases=19:R,18:.,17:. decision=aux
12 K?CmACpFX~f~ kappa=20+ cases=19:R,18:.,17:. decision=aux
12 KCCbAGzFx^j~ kappa=20+ cases=19:R,18:.,17:. decision=aux
12 K?PPCCbFW|l~ kappa=21+ cases=19:R,18:.,17:. decision=aux
EOF
run() { bash $V "$@" --order 33 --triple --node-limit 1000000 --require-d 2>&1 || true; }
o=$(run $T/log --cases 19)
check "(1) --cases 19: 0 disagreements" "1" "$(grep -c 'verified 16 lines, 16 case checks, 0 disagreements' <<< "$o")"
check "(1) --cases 19: 5 D confirmed" "1" "$(grep -c 'D cases: 5 confirmed' <<< "$o")"
check "(1) --cases 19: 16 decisions not checked" "1" "$(grep -c 'decisions not checked (line has cases outside --cases): 16' <<< "$o")"
o=$(run $T/log --cases 19,18,17)
check "(2) all cases: 0 disagreements" "1" "$(grep -c ' 0 disagreements' <<< "$o")"
grep -v 'decision=aux' $T/log > $T/noaux
o=$(run $T/noaux --cases 19)
check "(3) without the aux lines: the 5 D unconfirmed" "5" "$(grep -c 'case 19 D: no one-vertex deletion' <<< "$o")"
echo "verify window log cases: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
