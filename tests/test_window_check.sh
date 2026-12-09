#!/bin/bash
# standalone/window_check.c (2026-11-06): the independent re-implementation against production (bin/glue_mac rows,
# bin/pool_filter verdicts) on stored fixtures (tests/data/window_check/: complemented order-10 ge6_5_6 B at (6,6);
# order-11 eq6_5_5 B at (5,6) --maxreg 6; complemented order-11 eq6_4_6 A at (6,5) --maxreg 6, incl. a PASS graph):
# (1) rows identical to glue_mac --list-rows; (2) window verdicts: wherever both decide, the same (never PASS against
# PRUNE), most decided, both PASS and PRUNE present -- plain windows vs pool_filter, --triples vs --triple-window;
# (3) the column-driven search vs --simple; (4) usage errors. SRC=<other window_check.c> tests another copy (mutants).
# ~3 minutes.
set -u
cd "$(dirname "$0")"
SRC=${SRC:-../standalone/window_check.c}; F=data/window_check; GM=../bin/glue_mac; PF=../bin/pool_filter
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d "${TMPDIR:-/tmp}/wcheck_XXXXXX"); trap 'rm -rf $T' EXIT
cc -O2 -o $T/wc $SRC || { echo "FAIL: build"; exit 1; }
for f in $GM $PF $F/ge66_b10c.g6 $F/eq55_b11.g6 $F/eq46_a11c.g6; do [ -s $f ] || { echo "FAIL: missing $f"; exit 1; }; done
# (1) rows
for spec in "ge66_b10c 6 6 0" "eq55_b11 5 6 6" "eq46_a11c 6 5 6"; do set -- $spec
  mr=""; [ $4 -gt 0 ] && mr="--maxreg $4"
  $T/wc --omega $2 --alpha $3 $mr --list-rows < $F/$1.g6 2>/dev/null > $T/r1
  $GM --omega $2 --alpha $3 $mr --list-rows $F/$1.g6 2>/dev/null > $T/r2
  check "rows = glue_mac's ($1, $(grep -c . $T/r2) graphs with rows)" same "$(cmp -s $T/r1 $T/r2 && echo same)"
done
# (2) verdicts: "agree conflicts decided" over a fixture slice
cmpv() {   # file omega alpha maxreg window first-n wc-extra pf-extra -> "agree conflicts both-decided total"
  local mr=""; [ $4 -gt 0 ] && mr="--maxreg $4"
  head -$6 $F/$1.g6 > $T/in.g6
  $T/wc --omega $2 --alpha $3 $mr --windows $5 --node-limit 1000000 $7 < $T/in.g6 2>/dev/null | awk '{print $1, $3}' | sort > $T/v1
  $GM --omega $2 --alpha $3 $mr --list-rows $T/in.g6 2>/dev/null | $PF --windows $5 --omega $2 --alpha $3 $mr --node-limit 1000000 $8 2>/dev/null \
    | awk '{for(i=2;i<=NF;i++) if ($i ~ /^w/) {print $1, $i; break}}' | sort > $T/v2
  join $T/v1 $T/v2 > $T/j
  awk '{a=$2; b=$3; sub(/.*=/,"",a); sub(/.*=/,"",b); if (a!="UNKNOWN" && b!="UNKNOWN") {d++; if (a==b) g++; else c++} if (a=="PASS"&&b=="PASS") p++; if (a=="PRUNE"&&b=="PRUNE") q++; n++}
       END {printf "%d %d %d %d %d %d", g, c+0, d, n, p+0, q+0}' $T/j
}
tp=0; tq=0
for spec in "ge66_b10c 6 6 0 9:0:9 20 - -" "ge66_b10c 6 6 0 9:0:9 4 --triples --triple-window" "eq55_b11 5 6 6 15:10:15 30 - -" \
            "eq55_b11 5 6 6 15:10:15 12 --triples --triple-window" "eq46_a11c 6 5 6 15:11:16 30 - -" "eq46_a11c 6 5 6 15:11:16 30 --triples --triple-window"; do
  set -- $spec; w=$7; p=$8; [ "$w" = - ] && w=""; [ "$p" = - ] && p=""
  read g c d n pp qq <<< "$(cmpv $1 $2 $3 $4 $5 $6 "$w" "$p")"
  tp=$((tp + pp)); tq=$((tq + qq))
  check "verdicts $1 $5 ${w:-plain}: no conflict, >= 80% of $n decided by both" "0 yes" "$c $([ $((d * 5)) -ge $((n * 4)) ] && echo yes)"
done
check "not vacuous: PASS and PRUNE agreements both present" "yes yes" "$([ $tp -gt 0 ] && echo yes) $([ $tq -gt 0 ] && echo yes)"
# (3) column-driven search = --simple where both decide
$T/wc --omega 6 --alpha 5 --maxreg 6 --windows 15:11:16 --node-limit 1000000 < $F/eq46_a11c.g6 2>/dev/null | awk '{print $1, $3}' > $T/s1
$T/wc --omega 6 --alpha 5 --maxreg 6 --windows 15:11:16 --node-limit 10000000 --simple < $F/eq46_a11c.g6 2>/dev/null | awk '{print $1, $3}' > $T/s2
check "default search = --simple (decided pairs agree, >= 1 PASS among them)" "0 yes" \
  "$(paste $T/s1 $T/s2 | awk '$2 !~ /UNKNOWN/ && $4 !~ /UNKNOWN/ && $2 != $4' | grep -c .) $(paste $T/s1 $T/s2 | awk '$2 ~ /PASS/ && $4 ~ /PASS/' | grep -q . && echo yes)"
# (4) usage
$T/wc --omega 6 < $F/eq46_a11c.g6 > /dev/null 2>&1; check "missing --alpha / --windows: rc 2" 2 $?
$T/wc --omega 6 --alpha 5 --windows 15:11 < $F/eq46_a11c.g6 > /dev/null 2>&1; check "bad window: rc 2" 2 $?
echo "window_check: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
