#!/bin/bash
# pool_filter_summary.sh RUN.g6 -- summarise a pool_filter worker-mode run's merged output:
# sum the per-batch "HIST <order> <kappa>:<count> ..." lines, count the full (high-kappa or
# node-limit) lines, report the largest kappa seen. (Plain POSIX awk + sort; Debian's default awk is mawk.)
# Window passes (pool_filter_deep.sh --window-step, 2026-10-10): lines "<g6> rows=R wT:LO:HI=PASS|PRUNE|UNKNOWN ...";
# then it prints, per window in the order first seen, the PASS / UNKNOWN / PRUNE counts and kept = PASS + UNKNOWN (the
# graphs that window's split takes forward), instead of the kappa summary (which would read 0 graphs, max kappa 0).
f=${1:?usage: pool_filter_summary.sh RUN.g6}
# 2026-11-13 (review F4b): window_rows_step.sh --tally lines "ROWSTALLY <graphs> <no rows> <pruned with rows> <kept>", summed here
if grep -q '^ROWSTALLY ' "$f"; then
    awk '$1 == "ROWSTALLY" { b++; n += $2; z += $3; p += $4; k += $5 }
         END { printf "ROWSTALLY: %d batches, %d graphs: no rows %d, pruned with rows %d, kept %d\n", b, n, z, p, k }' "$f"
fi
if grep -m1 -qE ' w[0-9]+:[0-9]+:[0-9]+=' "$f" && ! grep -q '^HIST ' "$f"; then
    awk '
      /^(COUNT|DONE|ROWSTALLY) / { next }
      NF { lines++
           for (i = 2; i <= NF; i++) if ($i ~ /^w[0-9]+:[0-9]+:[0-9]+=/) {
               split($i, a, "="); w = substr(a[1], 2)
               if (!(w in seen)) { seen[w] = 1; order[++nw] = w }
               c[w, a[2]]++ } }
      END {
        printf "window pass: %d graph lines (graphs every window pruned are not listed)\n", lines
        for (j = 1; j <= nw; j++) { w = order[j]
            printf "  %s: kept %d (PASS %d, UNKNOWN %d), PRUNE %d\n", w, c[w, "PASS"] + c[w, "UNKNOWN"], c[w, "PASS"],
                   c[w, "UNKNOWN"], c[w, "PRUNE"] }
      }' "$f"
    exit 0
fi
awk '
  /^HIST / { batches++; for (i = 3; i <= NF; i++) { split($i, a, ":"); h[a[1] + 0] += a[2]; tot += a[2] } next }
  /^COUNT |^DONE |^ROWSTALLY / { next }
  NF { full++; if ($0 ~ /kappa=[0-9]+\+/) lim++ }
  END {
    printf "graphs (sum of HIST): %d in %d batch lines\n", tot, batches
    printf "full lines (kappa >= --report-min or node-limit): %d, of which node-limit: %d\n", full, lim + 0
    for (k in h) printf "KAPPA %d %d\n", k, h[k]
  }' "$f" > "$f.summary.tmp"
grep -v '^KAPPA ' "$f.summary.tmp"
grep '^KAPPA ' "$f.summary.tmp" | sort -k2,2n | awk '{printf "  kappa %d: %d\n", $2, $3; mx = $2} END {printf "max kappa: %d\n", mx}'
rm -f "$f.summary.tmp"
