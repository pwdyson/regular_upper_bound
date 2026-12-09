#!/bin/bash
# window_log_from_output.sh -- the certificate record of an extend_range_k_i --window-log @out run, in the --window-log
# format "<k> <g6> kappa=... cases=... decision=..." (2026-10-17, TODO plan G fleet mode), on stdout.
#
#   window_log_from_output.sh FILE     a run's output file (local out.g6, or a coord.py run.g6 without --output-dir):
#                                      the records are the lines whose first field is >= 1000 (= 1000 + k)
#   window_log_from_output.sh WORKDIR  a fleet run directory: coord.py's per-size split wrote order k's records to
#                                      size_<1000 + k>.g6 (or .wlog) as "<g6> kappa=..." lines (or compact: "<g6> <kappa> <cases>
#                                      <p|k|a>"; scripts/window_log_expand.sh gives the long form)
#
# Streams (constant memory). Lines from re-run or speculative batches can repeat; pipe through sort -u if needed (the
# verifier accepts repeats).
set -euo pipefail
src="${1:?usage: window_log_from_output.sh FILE|WORKDIR}"
export LC_ALL=C
if [[ -d "$src" ]]; then
    shopt -s nullglob
    for f in "$src"/size_1[0-9][0-9][0-9].g6 "$src"/size_1[0-9][0-9][0-9].wlog; do
        b=$(basename "$f"); b=${b%.*}; k=$(( ${b#size_} - 1000 ))
        awk -v k=$k 'NF { print k, $0 }' "$f"
    done
else
    awk '$1 ~ /^[0-9]+$/ && $1 >= 1000 { $1 = $1 - 1000; print }' "$src"
fi
