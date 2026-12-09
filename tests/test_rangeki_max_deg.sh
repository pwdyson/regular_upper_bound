#!/bin/bash
# test_rangeki_max_deg.sh (2026-11-23) -- extend_range_k_i --max-deg D --max-nondeg E (the E12 (d) B-side filters: degrees in
# [8 - k, 13] inside B = --max-deg 13 --max-nondeg 15 at every order). The class is hereditary, so canonical augmentation with
# the caps must give exactly the uncapped output filtered by the caps afterwards. From K1 at (5,5) --max-k 6 (eq), all of
# orders 7-9, several (D, E); plus every capped output graph obeys the caps. Binary: $RK (default bin/rangekid10_avx2).
set -u -o pipefail; export LC_ALL=C
G=$(cd "$(dirname "$0")/.." && pwd); RK=${RK:-$G/bin/rangekid10_avx2}
# labelg: LABELG, else the first that exists (2026-12-07: NAUTY_DIR / nauty-labelg for the code release)
for l in "${LABELG:-}" "$G/../../erdos_82/nauty2_9_1/labelg" "${NAUTY_DIR:-$HOME/nauty2_9_3}/labelg" "$(command -v nauty-labelg)"; do
  [ -n "$l" ] && [ -x "$l" ] && { LG=$l; break; }; done; LG=${LG:-labelg}
[ -x "$RK" ] || { echo "SKIP: no $RK"; exit 0; }
[ -x "$LG" ] || { echo "FAIL: no labelg at $LG"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT; cd "$T" || exit 1
fail=0; ok() { echo "ok: $1"; }; bad() { echo "FAIL: $1"; fail=1; }
printf '@\n' > k1.g6
cat > capfilter.py <<'EOF'
import sys
D, E = int(sys.argv[1]), int(sys.argv[2])
for line in sys.stdin:
    t = line.split()
    if len(t) != 2 or not t[0].isdigit(): continue
    s = t[1]; n = ord(s[0]) - 63; bits = []
    for c in s[1:]: bits += [((ord(c) - 63) >> (5 - i)) & 1 for i in range(6)]
    deg = [0] * n; k = 0
    for j in range(1, n):
        for i in range(j):
            if bits[k]: deg[i] += 1; deg[j] += 1
            k += 1
    if max(deg) <= D and max(n - 1 - d for d in deg) <= E: print(s)
EOF
ulimit -v 2000000
$RK 6 k1.g6 plain --to 9 --save-from 7 --omega 5 --alpha 5 --max-k 6 --threads 1 > plain.err 2>&1 || { echo "FAIL: plain run"; exit 1; }
for DE in "5 5" "4 6" "6 3" "3 3"; do
  set -- $DE; D=$1; E=$2
  $RK 6 k1.g6 cap_${D}_$E --to 9 --save-from 7 --omega 5 --alpha 5 --max-k 6 --threads 1 --max-deg $D --max-nondeg $E \
      > cap.err 2>&1 || { bad "capped run D $D E $E rc != 0"; continue; }
  for n in 7 8 9; do
    awk -v n=$n '$1 == n' plain.g6 | python3 -I capfilter.py $D $E | $LG -q 2>/dev/null | sort > want.txt
    awk -v n=$n '$1 == n {print $2}' cap_${D}_$E.g6 | $LG -q 2>/dev/null | sort > got.txt
    awk -v n=$n '$1 == n' cap_${D}_$E.g6 | python3 -I capfilter.py $D $E | wc -l > obey.txt
    w=$(grep -c . want.txt); g=$(grep -c . got.txt)
    if cmp -s want.txt got.txt && [ "$(cat obey.txt)" = "$g" ] && [ "$(sort -u got.txt | grep -c .)" = "$g" ]; then
      ok "D $D E $E order $n: $g graphs = uncapped filtered, no duplicates, all obey the caps"
    else bad "D $D E $E order $n: capped $g vs filtered $w (obey $(cat obey.txt))"; fi
  done
done
[ "$(awk '$1 == 9' plain.g6 | grep -c .)" -gt 100000 ] && ok "uncapped order 9 non-trivial ($(awk '$1 == 9' plain.g6 | grep -c .))" || bad "uncapped run too small"
$RK 6 k1.g6 x --to 8 --omega 5 --alpha 5 --max-k 6 --max-deg 5 > x.err 2>&1; [ $? != 0 ] && grep -q 'together' x.err \
    && ok "--max-deg without --max-nondeg refused" || bad "--max-deg alone not refused"
[ $fail = 0 ] && echo "PASS test_rangeki_max_deg" || { echo "FAIL test_rangeki_max_deg"; exit 1; }
