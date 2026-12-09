#!/bin/bash
# bin/g6_degree_filter and scripts/extend_degree_filtered.sh (2026-10-16).
# (1) The filter against an independent Python degree count on real catalogue samples (orders 8-11, several windows),
#     with --skip-field on extend_range_k_i-style lines, and non-graph lines (COUNT/DONE/STATS, wrong length) skipped.
# (2) The streaming script against the plain route (extend to a file, then filter) on 300 order-10 ge6_5_6 parents:
#     identical kept sets, counts consistent, several parts, and a refusal of an existing output directory; the same with
#     small sequential chunks (--chunk); and a too-small memory cap (--mem-mb) fails the run promptly (no hang, no pass).
# SRC_FILTER=<other g6_degree_filter.c> or SCRIPT=<other extend_degree_filtered.sh> tests another copy (mutants). About a minute.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
DATA=../data; T=$(mktemp -d "${TMPDIR:-/tmp}/g6df_test_XXXXXX"); trap 'rm -rf $T' EXIT
gcc -O3 -march=x86-64-v2 -o $T/flt "${SRC_FILTER:-../src/g6_degree_filter.c}"
pyfilter() { python3 -c "
import sys
lo,hi,skip=int(sys.argv[1]),int(sys.argv[2]),sys.argv[3]=='1'
for l in sys.stdin:
    f=l.split()
    if skip: f=f[1:]
    if not f: continue
    s=f[0]; n=ord(s[0])-63
    if n<1 or n>62 or len(s)!=1+(n*(n-1)//2+5)//6: continue
    bits=[]
    for c in s[1:]: bits+=[((ord(c)-63)>>k)&1 for k in range(5,-1,-1)]
    d=[0]*n; t=0
    for j in range(1,n):
        for i in range(j):
            if bits[t]: d[i]+=1; d[j]+=1
            t+=1
    if lo<=min(d) and max(d)<=hi: print(s)
" "$@"; }
for o in 8 9 10; do awk -v k=$((o*o*37)) 'NR % k == 1' $DATA/ge6_5_6/ge6_5_6_n$o.g6 | head -3000 > $T/s$o.g6; done
cp data/catalogue_samples/ge6_5_6_n11_every4477_head3000.g6 $T/s11.g6   # the same rule at order 11 (k = 11*11*37 = 4477)
ok=0; tot=0
for o in 8 9 10 11; do for w in "0 $((o-1))" "2 6" "3 $((o-1))" "4 7" "5 5"; do tot=$((tot+1))
    a=$($T/flt $w < $T/s$o.g6 2>/dev/null | md5sum); b=$(pyfilter $w 0 < $T/s$o.g6 | md5sum); [ "$a" = "$b" ] && ok=$((ok+1)); done; done
check "filter = Python degree count (orders 8-11 x 5 windows, 3,000 graphs each)" "$tot/$tot" "$ok/$tot"
check "not vacuous: some windows keep some graphs and drop others" "yes" "$(k=$($T/flt 3 10 < $T/s11.g6 2>/dev/null | wc -l); [ $k -gt 0 ] && [ $k -lt $(wc -l < $T/s11.g6) ] && echo yes)"
# --skip-field and non-graph lines
{ echo "COUNT 11 5"; awk '{print "11", $1, "kappa=3"}' $T/s11.g6; echo "STATS 11 kappa 3 7"; echo "11 J??"; echo "DONE 3000"; } > $T/ext.txt
check "--skip-field on '11 <g6> ...' lines = plain filter; COUNT/STATS/DONE and a wrong-length token skipped" \
    "$($T/flt 3 10 < $T/s11.g6 2>/dev/null | md5sum) 3000" \
    "$($T/flt 3 10 --skip-field < $T/ext.txt 2>/dev/null | md5sum) $($T/flt 3 10 --skip-field < $T/ext.txt 2>&1 >/dev/null | sed -n 's/.*lines \([0-9]*\) .*/\1/p')"
# --gap GLO GHI (2026-11-04): against Python (min/max window and the gap), an empty gap = no gap, a bad option refused
pygap() { python3 -c "
import sys
lo,hi,glo,ghi=map(int,sys.argv[1:5])
for l in sys.stdin:
    s=l.split()[0]; n=ord(s[0])-63; bits=[]
    for c in s[1:]: bits+=[((ord(c)-63)>>k)&1 for k in range(5,-1,-1)]
    d=[0]*n; t=0
    for j in range(1,n):
        for i in range(j):
            if bits[t]: d[i]+=1; d[j]+=1
            t+=1
    if all(lo<=x<=hi and not glo<=x<=ghi for x in d): print(s)
" "$@"; }
ok=0; tot=0
for o in 10 11; do for w in "0 $((o-1)) 4 $((o-6))" "0 $((o-1)) 5 $((o-7))" "2 $((o-1)) 4 4" "0 $((o-1)) 3 6"; do tot=$((tot+1))
    a=$($T/flt ${w% * *} --gap ${w#* * } < $T/s$o.g6 2>/dev/null | md5sum); b=$(pygap $w < $T/s$o.g6 | md5sum); [ "$a" = "$b" ] && ok=$((ok+1)); done; done
check "--gap = Python (orders 10, 11 x 4 windows/gaps)" "$tot/$tot" "$ok/$tot"
check "--gap not vacuous: 4 4 on order 10 drops some, keeps some" "yes" "$(k=$($T/flt 0 9 --gap 4 4 < $T/s10.g6 2>/dev/null | wc -l); [ $k -gt 0 ] && [ $k -lt $(wc -l < $T/s10.g6) ] && echo yes)"
check "--gap with GLO > GHI (empty) = no gap; --gap after --skip-field works" \
    "$($T/flt 3 10 < $T/s11.g6 2>/dev/null | md5sum) $($T/flt 0 10 --gap 4 5 < $T/s11.g6 2>/dev/null | md5sum)" \
    "$($T/flt 3 10 --gap 5 4 < $T/s11.g6 2>/dev/null | md5sum) $($T/flt 0 10 --skip-field --gap 4 5 < $T/ext.txt 2>/dev/null | md5sum)"
rc=0; $T/flt 0 10 --gapx 4 5 < $T/s11.g6 > /dev/null 2>&1 || rc=$?; rc2=0; $T/flt 0 10 --gap 4 < $T/s11.g6 > /dev/null 2>&1 || rc2=$?
check "unknown option / --gap missing a value: usage, rc 2" "2 2" "$rc $rc2"
check "stderr reports lines and kept" "lines 3000 kept $($T/flt 3 10 < $T/s11.g6 2>/dev/null | wc -l)" "$($T/flt 3 10 < $T/s11.g6 2>&1 >/dev/null | sed 's/.*: //')"
# (2) the streaming script vs the plain route: 300 order-10 ge6_5_6 parents with min degree >= 3 -> order 11, min degree >= 4
if [ -z "${SRC_FILTER:-}" ]; then
    export EXTEND_BIN=$(cd .. && pwd)/bin/extend_range_k_i_omp
    awk 'NR % 7000 == 3' $DATA/ge6_5_6/ge6_5_6_n10.g6 | cut -d' ' -f1 | $T/flt 3 9 2>/dev/null | head -300 > $T/par.g6
    np=$(wc -l < $T/par.g6)
    OMP_NUM_THREADS=1 ../bin/extend_range_k_i_omp 6 $T/par.g6 $T/plain --omega 5 --alpha 6 --to 11 --save-from 11 --skip-base-check --no-masks > $T/plain.err 2>&1
    $T/flt 4 10 --skip-field < $T/plain.g6 2>/dev/null | sort > $T/plain_kept.txt
    out=$(FILTER_BIN=$T/flt bash ${SCRIPT:-../scripts/extend_degree_filtered.sh} --input $T/par.g6 --to 11 --omega 5 --alpha 6 --min-degree 4 --parts 3 --out $T/stream); rc=$?
    check "script: exit 0, 3 parts, kept set = plain extend-then-filter ($np parents)" "0 3 same" \
        "$rc $(ls $T/stream/part_?.g6 | wc -l) $(cmp -s <(cat $T/stream/part_?.g6 | sort) $T/plain_kept.txt && echo same)"
    check "script: not vacuous, and its totals = the plain route's (extended, kept)" \
        "yes extended $(grep -o 'size 11: [0-9]*' $T/plain.err | cut -d' ' -f3) kept $(wc -l < $T/plain_kept.txt)" \
        "$([ $(wc -l < $T/plain_kept.txt) -gt 0 ] && echo yes) $out"
    check "script: timestamped log lines; no fifo data left on disk beyond the kept graphs" "yes yes" \
        "$(grep -qE '^\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]{8}\] total' $T/stream/run_*.log && echo yes) $([ ! -s $T/stream/fifo_0.g6 ] && echo yes)"
    $T/flt 0 10 --skip-field --gap 4 5 < $T/plain.g6 2>/dev/null | sort > $T/plain_gap.txt
    out=$(FILTER_BIN=$T/flt bash ${SCRIPT:-../scripts/extend_degree_filtered.sh} --input $T/par.g6 --to 11 --omega 5 --alpha 6 --min-degree 0 --gap 4 5 --parts 2 --out $T/stream_gap); rc=$?
    check "script --gap 4 5: exit 0, kept set = plain extend-then-filter --gap, not vacuous, gap in the log" "0 same yes yes" \
        "$rc $(cmp -s <(cat $T/stream_gap/part_?.g6 | sort) $T/plain_gap.txt && echo same) $([ -s $T/plain_gap.txt ] && [ $(wc -l < $T/plain_gap.txt) -lt $(grep -c . $T/plain.g6) ] && echo yes) $(grep -q -- '--gap 4 5' $T/stream_gap/run_*.log && echo yes)"
    rc=0; bash ${SCRIPT:-../scripts/extend_degree_filtered.sh} --input $T/par.g6 --to 11 --omega 5 --alpha 6 --min-degree 4 --out $T/stream > /dev/null 2>&1 || rc=$?
    check "script refuses an existing output directory" 1 "$rc"
    out=$(FILTER_BIN=$T/flt timeout 300 bash ${SCRIPT:-../scripts/extend_degree_filtered.sh} --input $T/par.g6 --to 11 --omega 5 --alpha 6 --min-degree 4 --parts 2 --chunk 17 --out $T/chunked); rc=$?
    nch=$(( $(np2=$(( (np + 1) / 2 )); echo $(( (np2 + 16) / 17 ))) + $(np2=$(( np / 2 )); echo $(( (np2 + 16) / 17 ))) ))
    check "script --chunk 17, 2 parts: exit 0, kept set and totals = plain route, $nch chunks run in all" "0 same extended $(grep -o 'size 11: [0-9]*' $T/plain.err | cut -d' ' -f3) kept $(wc -l < $T/plain_kept.txt) $nch" \
        "$rc $(cmp -s <(cat $T/chunked/part_?.g6 | sort) $T/plain_kept.txt && echo same) $(grep -o 'extended [0-9]* kept [0-9]*' <<< "$out") $(cat $T/chunked/part_?.counts | awk '{s+=$NF} END{print s}')"
    rc=0; out=$(FILTER_BIN=$T/flt timeout 120 bash ${SCRIPT:-../scripts/extend_degree_filtered.sh} --input $T/par.g6 --to 11 --omega 5 --alpha 6 --min-degree 4 --mem-mb 3 --out $T/capped 2>/dev/null) || rc=$?
    check "script --mem-mb 3: fails (rc 1, ERROR), does not hang (rc 124 = timeout)" "1 ERROR" "$rc $(grep -o ERROR <<< "$out")"
fi
echo "g6_degree_filter: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
