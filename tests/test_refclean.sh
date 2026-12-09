#!/bin/bash
# tests/test_refclean.sh -- bin/refclean (Fable T3 G11 reference filter): geng orders 2-9 through refclean must give the eq6_4_6 counts of
# data/eq6_4_6/eq6_4_6_counts.txt (made by rangeki, a different method); the ge families never exceed their eq counterparts' bounds
# (ge6_4_6 <= eq6_4_6, ge6_5_5 <= eq6_5_5); --write prints exactly the counted graphs; a bad family name fails. ~2 s.
set -u
cd "$(dirname "$0")/.." || exit 1
RC=bin/refclean; C=data/eq6_4_6/eq6_4_6_counts.txt
# geng: GENG, else the first of these that exists (2026-12-07: NAUTY_DIR / nauty-geng for the code release)
for g in "${GENG:-}" ../../erdos_82/nauty2_9_1/geng "${NAUTY_DIR:-$HOME/nauty2_9_3}/geng" "$(command -v nauty-geng)"; do
  [ -n "$g" ] && [ -x "$g" ] && { GENG=$g; break; }; done; GENG=${GENG:-geng}
make -s $RC || { echo "FAIL: build"; exit 1; }
[ -x $GENG ] && [ -s $C ] || { echo "FAIL: needs $GENG and $C"; exit 1; }
pass=0; fail=0; ok() { pass=$((pass + 1)); }; bad() { echo "FAIL: $*"; fail=$((fail + 1)); }
for n in 2 3 4 5 6 7 8 9; do
    out=$($GENG -q $n | $RC)
    got=$(awk '$2 == "eq6_4_6" {print $3}' <<< "$out"); want=$(awk -v n=$n '$1 == "COUNT" && $2 == n {print $3}' $C)
    [ "$got" = "$want" ] && ok || bad "order $n eq6_4_6 $got, counts file $want"
    a=$(awk '$2 == "ge6_4_6" {print $3}' <<< "$out"); b=$(awk '$2 == "eq6_4_6" {print $3}' <<< "$out")
    c=$(awk '$2 == "ge6_5_5" {print $3}' <<< "$out"); d=$(awk '$2 == "eq6_5_5" {print $3}' <<< "$out")
    [ "$a" -le "$b" ] && [ "$c" -le "$d" ] && ok || bad "order $n ge > eq ($a > $b or $c > $d)"
done
w=$($GENG -q 8 | $RC --write ge6_5_6 2> /dev/null | awk 'END {print NR}'); e=$($GENG -q 8 | $RC | awk '$2 == "ge6_5_6" {print $3}')
[ "$w" = "$e" ] && ok || bad "--write ge6_5_6 printed $w, counted $e"
$GENG -q 4 | $RC --write nosuch > /dev/null 2>&1 && bad "unknown family accepted" || ok
echo "refclean: $pass passed, $fail failed"; [ $fail -eq 0 ]
