#!/bin/bash
# extend_range_k_i --window-case-table-save / --window-case-table-bin (2026-10-22): the case table written once as a binary
# snapshot and mapped read-only by later runs. Table: every distinct order-10 deletion of 20 spread complemented
# ge6_5_6_n11 seeds, given case codes (every third 17:R, the rest 17:U -- codes only steer the lookups here), written in
# random labellings so the load canonicalises them.
# (1) the snapshot is written (size = header + 12 bytes per slot) and nothing else is run;
# (2) the seeds run with the text table and with the snapshot give identical output (graphs and record lines) and the
#     same lookup counts, and the snapshot run reports "(mapped)"; a snapshot passed to --window-case-table is mapped too;
# (3) a truncated snapshot, a text file given as a snapshot, and a text table plus a snapshot are refused.
# SRC=<other extend_range_k_i.c> tests another copy. About 1 minute.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}; NB=${NAUTY_BUILD:-$HOME/builds_nauty2_9_3/skylake_threads}; DATA=../data
T=$(mktemp -d "${TMPDIR:-/tmp}/wct_bin_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -I$NB -I../src -o $T/erk "${SRC:-../src/extend_range_k_i.c}" $NB/nauty.a -lm 2>/dev/null
ulimit -v 4000000
cat data/seeds/ge6_5_6_n11_nr6730000_4321.g6 | cut -d' ' -f1 | head -20 | $N/complg -q > $T/seeds.g6   # fixture = awk 'NR % 6730000 == 4321' of the unsorted ge6_5_6_n11 (2026-11-07)
python3 -I ../scripts/g6_deletions.py --g6-only < $T/seeds.g6 | $N/labelg -q 2>/dev/null | sort -u > $T/del10.g6
python3 -I - $T/del10.g6 > $T/table.log <<'P'
import sys, random
random.seed(7)
def dec(s):
    n=ord(s[0])-63; bits=[]
    for ch in s[1:]: v=ord(ch)-63; bits+=[(v>>(5-i))&1 for i in range(6)]
    e=set(); k=0
    for j in range(1,n):
        for i in range(j):
            if bits[k]: e.add((i,j))
            k+=1
    return n,e
def enc(n,e):
    bits=[1 if (min(i,j),max(i,j)) in e else 0 for j in range(1,n) for i in range(j)]
    while len(bits)%6: bits.append(0)
    return chr(n+63)+''.join(chr(63+int(''.join(map(str,bits[i:i+6])),2)) for i in range(0,len(bits),6))
for idx,l in enumerate(open(sys.argv[1])):
    n,e=dec(l.strip()); p=list(range(n)); random.shuffle(p)
    g=enc(n,{(min(p[i],p[j]),max(p[i],p[j])) for i,j in e})
    print(10, g, 'cases=17:' + ('R' if idx % 3 == 0 else 'U'))
P
O="--omega 6 --alpha 5 --to 12 --save-from 11 --skip-base-check --prune-depth0 --kappa-min-at 11:14,12:14 --kappa-prune-from 11 --kappa-colour-clique --kappa-cap 20 --no-masks --window-prune 17 --window-order 33 --window-node-limit 300 --window-prune-from 11 --window-seeds --window-log @out"
O="$O --window-case-table-family L=20"   # 2026-11-17 S5b: the text table's family (saved into the WTBIN02 header)
$T/erk 6 /dev/null $T/none $O --window-case-table $T/table.log --window-case-table-save $T/table.bin > $T/save.err 2>&1
sz=$(stat -c%s $T/table.bin); cap=$(grep -oE '[0-9]+ slots' $T/save.err | cut -d' ' -f1)
check "(1) snapshot written (WTBIN02 since 2026-11-17: 40-byte header with the family), size = 40 + 12 x slots" "$((40 + 12 * cap))" "$sz"
check "(1) nothing else run (no output file)" "no" "$([ -e $T/none.g6 ] && echo yes || echo no)"
OMP_NUM_THREADS=2 $T/erk 6 $T/seeds.g6 $T/txt $O --window-case-table $T/table.log > $T/txt.err 2>&1
OMP_NUM_THREADS=2 $T/erk 6 $T/seeds.g6 $T/bin $O --window-case-table-bin $T/table.bin > $T/bin.err 2>&1
check "(2) identical output" "$(sort $T/txt.g6 | md5sum)" "$(sort $T/bin.g6 | md5sum)"
check "(2) output not trivial (records and kept graphs)" "yes" "$([ $(wc -l < $T/txt.g6) -gt 20 ] && echo yes || echo no)"
check "(2) same lookup counts" "$(grep -o 'deletion lookups found.*' $T/txt.err)" "$(grep -o 'deletion lookups found.*' $T/bin.err)"
check "(2) lookups found some graphs" "yes" "$(n=$(grep -oE '[0-9]+ deletion lookups found' $T/bin.err | cut -d' ' -f1); [ "${n:-0}" -gt 0 ] && echo yes || echo no)"
check "(2) the snapshot run maps it" "1" "$(grep -c 'from .*table.bin (mapped; family L=20 hi=0)' $T/bin.err)"
OMP_NUM_THREADS=2 $T/erk 6 $T/seeds.g6 $T/bin2 $O --window-case-table $T/table.bin > $T/bin2.err 2>&1
check "(2) a snapshot given to --window-case-table is mapped, same output" "1 $(sort $T/txt.g6 | md5sum)" "$(grep -c '(mapped;' $T/bin2.err) $(sort $T/bin2.g6 | md5sum)"
head -c 1000 $T/table.bin > $T/trunc.bin
r=$($T/erk 6 $T/seeds.g6 $T/x $O --window-case-table-bin $T/trunc.bin 2>&1 || true)
check "(3) truncated snapshot refused" "1" "$(grep -c 'not a case-table snapshot' <<< "$r")"
r=$($T/erk 6 $T/seeds.g6 $T/x $O --window-case-table-bin $T/table.log 2>&1 || true)
check "(3) text file as snapshot refused" "1" "$(grep -c 'not a case-table snapshot' <<< "$r")"
r=$($T/erk 6 $T/seeds.g6 $T/x $O --window-case-table $T/table.log --window-case-table-bin $T/table.bin 2>&1 || true)
check "(3) text table plus snapshot refused" "1" "$(grep -c 'only one case table' <<< "$r")"
echo "window case table bin: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
