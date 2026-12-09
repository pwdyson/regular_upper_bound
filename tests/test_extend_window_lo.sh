#!/bin/bash
# test_extend_window_lo.sh (2026-11-23) -- extend_range_k_i --window-lo LO (E12 (d): degrees in [k, 19] at N = 25).
# Fixtures: tests/data/seeds/eq6_5_5_n10_s3402_first20.g6 (the first 20 of the M2 sample's spread order-10 eq6_5_5 seeds,
# runs/m2_e3b_bside_20261116_141847/in/s1000.g6); tests/data/window_lo/b12_of_h25reg.g6 (B = H - N[x] of the known 12-regular
# order-25 eq6_5_6 H, one class: a real B for case 12 with every degree 12).
#  1 no regression: rangekid11 without --window-lo = rangekid10 (output and window stats), case 11 at N = 25
#  2 equivalence: --window-L 22 --window-lo 5 = --window-L 20 (both: final lower bound 5, hi 19)
#  3 monotone: --window-lo 11 keeps a subset of what no --window-lo keeps, and prunes more at order 11
#  4 positive control: the real B, case 12, --window-lo 12 (tight: all its degrees are 12) is not refuted, as a seed and when
#    regrown from its one-vertex deletions (--skip-canonical-parent)
#  5 guards: refused with --window-nested / --window-extremal / --window-case-table-save, LO above hi, without --window-prune
set -u -o pipefail; export LC_ALL=C
G=$(cd "$(dirname "$0")/.." && pwd); RK=${RK:-$G/bin/rangekid11_avx2}; R10=${R10:-$G/bin/rangekid10_avx2}
LG=${LABELG:-$G/../../erdos_82/nauty2_9_1/labelg}
S20=$G/tests/data/seeds/eq6_5_5_n10_s3402_first20.g6; B12=$G/tests/data/window_lo/b12_of_h25reg.g6
[ -x "$RK" ] || { echo "SKIP: no $RK (make bin/rangekid11_avx2)"; exit 0; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; cd "$T" || exit 1; ulimit -v 2000000
fail=0; ok() { echo "ok: $1"; }; bad() { echo "FAIL: $1"; fail=1; }
W="--prune-depth0 --kappa-cap 12 --kappa-prune-from 11 --window-order 25 --window-hi 19 --window-prune-from 11"
W="$W --window-node-limit 100000 --window-end-node-limit 1000000 --window-row-order degree --window-struct-root-fast --window-triple --no-masks"
C="--omega 5 --alpha 5 --max-k 6 --skip-base-check --threads 1 --max-deg 13 --max-nondeg 15"
run11() { local o=$1 b=$2; shift 2; $b 6 $S20 $o --to 13 --save-from 11 $C $W --kappa-min 11 --window-prune 11 "$@" > $o.err 2>&1; }
stats() { grep -E '^ +size 1[0-3]: [0-9]+, [0-9]+, [0-9]+$' $1.err; }
# 1
if [ -x "$R10" ]; then
  run11 n10 $R10 --window-L 20; run11 n11 $RK --window-L 20
  cmp -s n10.g6 n11.g6 && [ "$(stats n10)" = "$(stats n11)" ] && [ -n "$(stats n11)" ] && ok "1 no --window-lo: rangekid11 = rangekid10" \
    || bad "1 rangekid11 differs from rangekid10 without --window-lo"
else echo "skip 1: no $R10"; run11 n11 $RK --window-L 20; fi
# 2
run11 eq $RK --window-L 22 --window-lo 5
cmp -s eq.g6 n11.g6 && [ "$(stats eq)" = "$(stats n11)" ] && grep -q 'lo 5,' eq.err && ok "2 L 22 + lo 5 = L 20 (outputs and window stats)" \
  || bad "2 L 22 + lo 5 differs from L 20"
# 3
run11 lo11 $RK --window-L 20 --window-lo 11
grep -E '^1[1-3] ' lo11.g6 | sort > a.txt; grep -E '^1[1-3] ' n11.g6 | sort > b.txt
p0=$(stats n11 | awk '$2 == "11:" {gsub(",", ""); print $4}'); p1=$(stats lo11 | awk '$2 == "11:" {gsub(",", ""); print $4}')
[ -z "$(comm -23 a.txt b.txt)" ] && [ "${p1:-0}" -gt "${p0:-0}" ] && ok "3 lo 11: kept subset ($(grep -c . a.txt) of $(grep -c . b.txt)), pruned at 11: $p1 > $p0" \
  || bad "3 lo 11 not monotone (kept $(grep -c . a.txt) vs $(grep -c . b.txt); pruned $p1 vs $p0)"
# 4 positive control (case 12, B order 12 = final order 25 - 1 - 12)
P="--prune-depth0 --kappa-min 12 --kappa-cap 12 --kappa-prune-from 11 --window-prune 12 --window-order 25 --window-L 20 --window-lo 12"
P="$P --window-prune-from 11 --window-node-limit 1000000 --window-end-node-limit 10000000 --window-triple --no-masks"
$RK 6 $B12 seed --to 12 --save-from 12 --omega 5 --alpha 5 --max-k 6 --skip-base-check --threads 1 $P --window-seeds > seed.err 2>&1
grep -qE 'size 12: 1, 0, [01]$' seed.err && ok "4a the real B as a seed: not refuted under case 12, lo 12" \
  || bad "4a the real B refuted: $(grep -E 'size 12:' seed.err | tr '\n' ' ')"
python3 -I - $B12 > dels.g6 <<'EOF'
import sys
s = open(sys.argv[1]).read().split()[0]; n = ord(s[0]) - 63; b = []
for c in s[1:]: b += [((ord(c) - 63) >> (5 - i)) & 1 for i in range(6)]
A = [[0] * n for _ in range(n)]; k = 0
for j in range(1, n):
    for i in range(j): A[i][j] = A[j][i] = b[k]; k += 1
for x in range(n):
    V = [y for y in range(n) if y != x]; m = n - 1
    bits = [A[V[i]][V[j]] for j in range(1, m) for i in range(j)]; bits += [0] * (-len(bits) % 6)
    print(chr(m + 63) + ''.join(chr(63 + int(''.join(map(str, bits[i:i + 6])), 2)) for i in range(0, len(bits), 6)))
EOF
$LG -q < dels.g6 | sort -u > dels_u.g6
$RK 6 dels_u.g6 grow --to 12 --save-from 12 --omega 5 --alpha 5 --max-k 6 --skip-base-check --threads 1 $P --skip-canonical-parent > grow.err 2>&1
want=$($LG -q < $B12); got=$(awk '$1 == 12 {print $2}' grow.g6 | $LG -q | sort -u)
printf '%s\n' "$got" | grep -qxF "$want" && ok "4b regrown from its $(grep -c . dels_u.g6) deletion classes: the real B kept at order 12" \
  || bad "4b the real B not among the order-12 outputs"
# 5 guards
g() { $RK 6 $S20 x --to 11 $C $W --kappa-min 11 --window-prune 11 --window-L 20 "$@" > g.err 2>&1; [ $? != 0 ]; }
g --window-lo 11 --window-nested && grep -q 'window-lo: refused' g.err && ok "5 refused with --window-nested" || bad "5 nested"
$RK 6 $S20 tl --to 11 $C $W --kappa-min 11 --window-prune 11 --window-L 20 --window-log tl.log > tl.err 2>&1; awk '$1 == 11' tl.log > t11.log
[ -s t11.log ] || bad "5 no case table built"
g --window-case-table t11.log --window-case-table-family L=20 && bad "5 control: the table without --window-lo was refused ($(tail -1 g.err))" \
  || ok "5 control: the same table loads without --window-lo"
g --window-lo 11 --window-case-table t11.log --window-case-table-family L=20 && grep -q 'window-lo: refused' g.err \
  && ok "5 refused with --window-case-table" || bad "5 table: $(tail -1 g.err)"
g --window-lo 20 && grep -q 'above the window' g.err && ok "5 LO above hi refused" || bad "5 LO > hi"
$RK 6 $S20 x --to 11 $C --window-lo 5 > g.err 2>&1; [ $? != 0 ] && grep -q 'needs --window-prune' g.err && ok "5 needs --window-prune" || bad "5 no prune"
$RK 6 $S20 x --to 11 $C $W --kappa-min 11 --window-prune 11 --window-extremal --window-lo 5 > g.err 2>&1
[ $? != 0 ] && grep -q 'window-lo: refused\|window-extremal: refused' g.err && ok "5 refused with --window-extremal" || bad "5 extremal"
[ $fail = 0 ] && echo "PASS test_extend_window_lo" || { echo "FAIL test_extend_window_lo"; exit 1; }
