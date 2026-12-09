#!/bin/bash
# window_log_expand.sh [--keep-stages] FILE... (2026-10-24): window-log records in the long format on stdout.
# Reads both formats (streams, constant memory):
#   long     "<k> <g6> kappa=<v> cases=<d>:<c>,<d>:<c>,... decision=<pruned|kept|aux>"    (passed through)
#   compact  "<k> <g6> <v> <d><c><d><c>... <p|k|a>"                                      (extend_range_k_i --window-log-compact)
# The compact format's window-test stage letters B (empty column range), C (capacity pre-filter), S (root structure check),
# R (search) and E (search at the end-check node limit) become R, the long format's single window-refutation letter, unless
# --keep-stages. Other lines (blank, comments) are dropped. No FILE: stdin.
set -euo pipefail
export LC_ALL=C
KEEP=0
if [[ "${1:-}" == "--keep-stages" ]]; then KEEP=1; shift; fi
awk -v keep=$KEEP '
NF < 4 { next }
$3 ~ /^kappa=/ { print; next }
NF == 5 && $4 ~ /^([0-9]+[^0-9])+$/ && $5 ~ /^[pka]$/ {
    s = $4; out = ""
    while (s != "") { match(s, /^[0-9]+/); d = substr(s, 1, RLENGTH); c = substr(s, RLENGTH + 1, 1); s = substr(s, RLENGTH + 2)
        if (!keep && c ~ /^[BCSE]$/) c = "R"
        out = out (out == "" ? "" : ",") d ":" c }
    dec = $5 == "p" ? "pruned" : $5 == "k" ? "kept" : "aux"
    print $1, $2, "kappa=" $3, "cases=" out, "decision=" dec; next }
{ print "window_log_expand: bad line: " $0 > "/dev/stderr"; bad = 1 }
END { exit bad }' "$@"
