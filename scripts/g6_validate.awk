# g6_validate.awk (2026-10-29): check the first field of every line is a valid g6 string; prints the first bad line as
# "<line>: <reason>" and stops, prints nothing if all are valid. Order 1-62 (order character 64-125), length
# 1 + ceil(n(n-1)/12), every character 63-126. Used by per_graph_run.sh and fleet_window_launch.sh.
# Usage: awk -f g6_validate.awk FILE
BEGIN { for (c = 63; c <= 126; c++) ord[sprintf("%c", c)] = c }
{ g = $1; c1 = substr(g, 1, 1)
  if (!(c1 in ord)) { print NR ": order character"; exit }
  n = ord[c1] - 63
  if (n < 1 || n > 62) { print NR ": order character"; exit }
  want = 1 + int((n * (n - 1) / 2 + 5) / 6)
  if (length(g) != want) { print NR ": length " length(g) " for order " n " (want " want ")"; exit }
  for (k = 2; k <= length(g); k++) if (!(substr(g, k, 1) in ord)) { print NR ": character outside 63-126"; exit } }
