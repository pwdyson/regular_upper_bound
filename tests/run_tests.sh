#!/bin/bash
# run_tests.sh (2026-10-29, process item 7) -- run gluing tests from a snapshot of the sources, so edits made while
# they run cannot change what they build (2026-10-29: twice a test run built half-edited sources).
#
# Usage: tests/run_tests.sh TEST.sh [TEST.sh ...]     (names relative to tests/, e.g. test_glue_mac.sh)
#   --keep: leave the snapshot directory (printed) for inspection.
# Snapshot (in a temporary directory): copies of gluing/src, gluing/scripts, gluing/tests, gluing/plans, gluing/Makefile,
# gluing/JOURNAL.md, gluing/LEDGER.md, gluing/TODO.md (2026-10-31: ledger_check reads its reserved ids) and the top-level scripts/ and githooks/, taken once at the start; gluing/data, gluing/bin,
# gluing/runs, the top-level machines/ and ../erdos_82 are symlinks (large or hosts files, only read). Each test runs from the snapshot's tests/; one
# timestamped result line per test (rc, seconds, its last output line), full output in the snapshot's log/.
# Exit 0 only if every test exits 0. GLUING_DIR overrides the gluing tree to snapshot (for tests of this script).
set -u
KEEP=0; [ "${1:-}" = "--keep" ] && { KEEP=1; shift; }
[ $# -gt 0 ] || { echo "usage: $0 [--keep] TEST.sh ..." >&2; exit 2; }
G=$(cd "${GLUING_DIR:-$(dirname "$0")/..}" && pwd); TOP=$(cd "$G/.." && pwd)
for t in "$@"; do [ -f "$G/tests/$t" ] || { echo "run_tests: no $G/tests/$t" >&2; exit 2; }; done
S=$(mktemp -d "${TMPDIR:-/tmp}/gluing_snapshot_XXXXXX"); [ $KEEP -eq 1 ] || trap 'rm -rf "$S"' EXIT
mkdir -p "$S/top/gluing" "$S/log"
for d in src scripts tests plans standalone; do [ -d "$G/$d" ] && cp -a "$G/$d" "$S/top/gluing/"; done   # plans/: 2026-10-31; standalone/ (window_check.c): 2026-11-12
for f in Makefile JOURNAL.md LEDGER.md TODO.md; do [ -f "$G/$f" ] && cp -a "$G/$f" "$S/top/gluing/"; done
for d in data bin runs; do [ -e "$G/$d" ] && ln -s "$G/$d" "$S/top/gluing/$d"; done
for d in scripts githooks; do [ -d "$TOP/$d" ] && cp -a "$TOP/$d" "$S/top/"; done
[ -d "$TOP/machines" ] && ln -s "$TOP/machines" "$S/top/machines"   # hosts files (read only)
[ -e "$TOP/../erdos_82" ] && ln -s "$(cd "$TOP/../erdos_82" && pwd)" "$S/erdos_82"
echo "[$(date '+%F %T')] run_tests: snapshot of $G taken in $S ($# tests)"
fail=0
for t in "$@"; do
    s=$(date +%s); ( cd "$S/top/gluing/tests" && bash "./$t" ) > "$S/log/$t.log" 2>&1; rc=$?
    [ $rc -eq 0 ] || fail=$((fail + 1))
    echo "[$(date '+%F %T')] $t rc=$rc $(( $(date +%s) - s ))s: $(grep -cE '^FAIL' "$S/log/$t.log") FAIL lines; $(grep . "$S/log/$t.log" | tail -1 | cut -c1-100)"
done
[ $KEEP -eq 1 ] && echo "[$(date '+%F %T')] run_tests: snapshot kept: $S"
echo "[$(date '+%F %T')] run_tests: $(( $# - fail )) of $# tests passed"
[ $fail -eq 0 ]
