#!/bin/bash
# test_canon_chain.sh (2026-12-05, D14c) -- bin/canon_parent_filter + scripts/canon_chain_step.sh on the eq6_4_6 catalogue
# (tests/data/canon_chain: orders 7, 8, 9 of data/eq6_4_6, 624 / 5,229 / 64,532 graphs, md5 in the dir's MANIFEST):
#  (1) 7 -> 9 in one batch: c8 = 5,229, c9 = 64,532, and the order-9 output = the catalogue (labelg, sorted, md5);
#  (2) the same in 3 batches (contiguous slices): counts add up to the catalogue's, the order-9 union = the catalogue,
#      no class in two batches;
#  (3) mutant --mutant-no-orbit (exact vertex, not its orbit): wrong counts; (4) mutant --mutant-no-dedup: wrong counts;
#  (5) refusals: mixed orders, --to not above the parents' order, a missing tool, a failing check_clean (no DONE line);
#  (6) canon_parent_filter alone: a malformed line exits 1; an empty input gives in=0;
#  (7) the fleet builds (extend_graphs_sse42, check_clean_sse42) give (1)'s counts and set.
# Builds bin/canon_parent_filter (make) if missing; extend_graphs_avx2 (or _sse42) from ../bin, check_clean from bin/.
set -u
G=$(cd "$(dirname "$0")/.." && pwd); R=$(cd "$G/.." && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/test_canon_chain.XXXXXX"); trap 'rm -rf "$T"' EXIT
pass=0 failn=0; ok() { echo "ok: $*"; pass=$((pass + 1)); }; no() { echo "FAIL: $*"; failn=$((failn + 1)); }
export LC_ALL=C
L=${LABELG:-$R/../erdos_82/nauty2_9_1/labelg}; [ -x "$L" ] || L=$(command -v labelg)
D=$G/tests/data/canon_chain
(cd "$D" && md5sum -c --quiet MANIFEST) || { echo "FAIL: fixture md5"; exit 1; }
[ -x $G/bin/canon_parent_filter ] || (cd $G && make bin/canon_parent_filter > /dev/null) || { echo "FAIL: build"; exit 1; }
EGB=extend_graphs_avx2; grep -qw avx2 /proc/cpuinfo || EGB=extend_graphs_sse42
EGD=$R/bin; [ -x $EGD/$EGB ] || EGD=$G/bin   # (2026-12-07) the code release builds extend_graphs_* into its own bin/ (make extend_graphs)
mkd() { mkdir -p "$1"; cp $EGD/$EGB $G/bin/check_clean $G/bin/canon_parent_filter $G/scripts/canon_chain_step.sh "$1/"; }
mkd $T/b
canon() { cat "$@" | grep -v '^CHAINSUM\|^DONE' | "$L" -q 2> /dev/null | sort; }
want9=$("$L" -q < $D/eq6_4_6_n9.g6 2> /dev/null | sort | md5sum | cut -c1-32)
# (1)
bash $T/b/canon_chain_step.sh 6 $D/eq6_4_6_n7.g6 $T/o1 --to 9 --omega 4 --alpha 6 2> $T/e1; r=$?
s1=$(grep '^CHAINSUM' $T/o1.g6 2> /dev/null)
[ $r = 0 ] && [ "$s1" = "CHAINSUM from=7 to=9 parents=624 c8=5229 c9=64532" ] && grep -qx 'DONE 624' $T/o1.g6 \
  && [ "$(canon $T/o1.g6 | md5sum | cut -c1-32)" = "$want9" ] && ok "(1) 7 -> 9: c8 5,229, c9 64,532, order 9 = the catalogue" \
  || no "(1) rc $r: $s1 $(head -2 $T/e1)"
# (2)
split -n l/3 -d $D/eq6_4_6_n7.g6 $T/p_
c8=0 c9=0 okb=1
for f in $T/p_0*; do bash $T/b/canon_chain_step.sh 6 $f $f.o --to 9 --omega 4 --alpha 6 2> /dev/null || okb=0
  s=$(grep '^CHAINSUM' $f.o.g6); c8=$((c8 + $(echo "$s" | grep -o 'c8=[0-9]*' | cut -d= -f2))); c9=$((c9 + $(echo "$s" | grep -o 'c9=[0-9]*' | cut -d= -f2))); done
u=$(canon $T/p_0*.o.g6 | md5sum | cut -c1-32); nd=$(canon $T/p_0*.o.g6 | uniq -d | wc -l)
[ $okb = 1 ] && [ $c8 = 5229 ] && [ $c9 = 64532 ] && [ "$u" = "$want9" ] && [ $nd = 0 ] \
  && ok "(2) 3 batches: counts add up, union = the catalogue, no class twice" || no "(2) okb $okb c8 $c8 c9 $c9 dup $nd"
# (3), (4)
for m in no-orbit no-dedup; do
  bash $T/b/canon_chain_step.sh 6 $D/eq6_4_6_n7.g6 $T/m_$m --to 9 --omega 4 --alpha 6 --mutant-$m > /dev/null 2>&1
  s=$(grep '^CHAINSUM' $T/m_$m.g6 2> /dev/null)
  [ -n "$s" ] && [ "$s" != "$s1" ] && ok "(3/4) mutant $m caught: $s" || no "(3/4) mutant $m not caught: '$s'"; done
# (5)
cat $D/eq6_4_6_n7.g6 <(head -3 $D/eq6_4_6_n8.g6) > $T/mixed.g6
bash $T/b/canon_chain_step.sh 6 $T/mixed.g6 $T/o5a --to 9 --omega 4 --alpha 6 > /dev/null 2>&1; r1=$?
bash $T/b/canon_chain_step.sh 6 $D/eq6_4_6_n7.g6 $T/o5b --to 7 --omega 4 --alpha 6 > /dev/null 2>&1; r2=$?
mkd $T/c; rm $T/c/canon_parent_filter
bash $T/c/canon_chain_step.sh 6 $D/eq6_4_6_n7.g6 $T/o5c --to 9 --omega 4 --alpha 6 > /dev/null 2>&1; r3=$?
mkd $T/d; printf '#!/bin/bash\necho "check_clean: total=0"\nexit 3\n' > $T/d/check_clean; chmod +x $T/d/check_clean
bash $T/d/canon_chain_step.sh 6 $D/eq6_4_6_n7.g6 $T/o5d --to 9 --omega 4 --alpha 6 > /dev/null 2>&1; r4=$?
[ $r1 = 1 ] && [ $r2 = 1 ] && [ $r3 = 1 ] && [ $r4 = 1 ] && [ ! -e $T/o5a.g6 ] && [ ! -e $T/o5d.g6 ] \
  && ok "(5) mixed orders / --to too low / missing tool / failing check_clean refused, no output" || no "(5) rc $r1 $r2 $r3 $r4"
# (7) the fleet builds: extend_graphs_sse42 + check_clean_sse42 (picked over check_clean when deployed) give (1)'s result
mkd $T/f; cp $EGD/extend_graphs_sse42 $G/bin/check_clean_sse42 $T/f/ 2> /dev/null; rm -f $T/f/check_clean
bash $T/f/canon_chain_step.sh 6 $D/eq6_4_6_n7.g6 $T/o7 --to 9 --omega 4 --alpha 6 --eg-bin extend_graphs_sse42 2> $T/e7; r=$?
[ $r = 0 ] && [ "$(grep '^CHAINSUM' $T/o7.g6)" = "$s1" ] && [ "$(canon $T/o7.g6 | md5sum | cut -c1-32)" = "$want9" ] \
  && ok "(7) fleet builds (extend_graphs_sse42, check_clean_sse42): same counts and order-9 set" || no "(7) rc $r: $(head -2 $T/e7)"
# (6)
echo 'G?`@!' | $G/bin/canon_parent_filter > /dev/null 2>&1; r1=$?
: | $G/bin/canon_parent_filter 2> $T/e6 > /dev/null; r2=$?
[ $r1 = 1 ] && [ $r2 = 0 ] && grep -q 'in=0 accepted=0' $T/e6 && ok "(6) filter: malformed line exits 1, empty input in=0" || no "(6) rc $r1 $r2"
echo "test_canon_chain: $pass passed, $failn failed"
[ $failn = 0 ]
