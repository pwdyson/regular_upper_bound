#!/bin/bash
# test_pc_sides_step.sh (2026-12-04) -- scripts/pc_sides_step.sh (T3-PC2's fleet step):
#  (1) 16 real sides of known (6,6) witnesses (tests/data/pc_sides/sides.txt, from the T3-PC2 timing slice) with the real
#      pool_filter and the T29 pass options: one line per side in input order, all PP, PCSUM / DONE;
#  (2) the same sides with every window made impossible (interval 1:1, degree set 1/2): every side X (PRUNE) or NOROW --
#      the step reports refutations, it does not hide them;
#  (3) a stub pool_filter that prints no line for one marked side (and PRUNE for another): the group falls back to one
#      line at a time and that side is NOROW, the other X, the rest PP, order kept;
#  (4) a malformed line, a failing pool_filter, a missing --node-limit: refused (rc != 0, no DONE line);
#  (5) --pf-bin auto picks a binary that exists.
set -u
G=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d "${TMPDIR:-/tmp}/test_pc_sides.XXXXXX"); trap 'rm -rf "$T"' EXIT
pass=0 failn=0; ok() { echo "ok: $*"; pass=$((pass + 1)); }; no() { echo "FAIL: $*"; failn=$((failn + 1)); }
F=$G/tests/data/pc_sides/sides.txt; n=$(grep -c . $F)
make -C $G -s bin/pool_filter > /dev/null || { echo "build failed"; exit 1; }
mkdir $T/r $T/s; cp $G/scripts/pc_sides_step.sh $T/r/; cp $G/bin/pool_filter $T/r/; cp $G/scripts/pc_sides_step.sh $T/s/
OPT="--omega 6 --alpha 6 --maxreg 6 --node-limit 1000000 --mu-window --demand-bounds --triple-prop --struct-root-fast"
# (1)
mkdir $T/w1; cp $F $T/w1/b.txt
bash $T/r/pc_sides_step.sh 6 $T/w1/b.txt $T/w1/o $OPT > $T/e1 2>&1; r=$?
if [ $r = 0 ] && [ "$(tail -1 $T/w1/o.g6)" = "DONE $n" ] && grep -q "^PCSUM sides=$n pp=$n unk=0 prune=0 norow=0$" $T/w1/o.g6 \
   && [ "$(grep -vE '^(PCSUM|DONE) ' $T/w1/o.g6 | awk '{print $1, $2, $3}')" = "$(awk '{print $1, $2, $6}' $F)" ]; then
  ok "(1) $n real sides: all PP, input order, PCSUM, DONE"; else no "(1) rc $r: $(tail -2 $T/w1/o.g6 2> /dev/null) $(head -2 $T/e1)"; fi
# (2)
mkdir $T/w2; awk '{print $1, $2, 1, 1, "1/2", $6}' $F > $T/w2/b.txt
bash $T/r/pc_sides_step.sh 6 $T/w2/b.txt $T/w2/o $OPT > $T/e2 2>&1; r=$?
bad=$(grep -vE '^(PCSUM|DONE) ' $T/w2/o.g6 2> /dev/null | awk '$4 != "NOROW" && $4 !~ /X/' | grep -c .)
[ $r = 0 ] && [ "$bad" = 0 ] && [ "$(grep -vcE '^(PCSUM|DONE) ' $T/w2/o.g6)" = $n ] \
  && ok "(2) impossible windows: every side X or NOROW ($(grep PCSUM $T/w2/o.g6))" || no "(2) rc $r, $bad sides not refuted"
# (3) stub: the side whose X is the 3rd fixture line prints nothing; the 5th prints PRUNE in window 2
x3=$(sed -n 3p $F | awk '{print $6}'); x5=$(sed -n 5p $F | awk '{print $6}')
printf '%s\n' "$x3" > $T/s/x3; printf '%s\n' "$x5" > $T/s/x5   # g6 via files, never inlined (backquotes)
cat > $T/s/pool_filter << 'EOF'
#!/bin/bash
D=$(dirname "$0"); IFS= read -r x3 < $D/x3; IFS= read -r x5 < $D/x5
w=""; while [ $# -gt 0 ]; do [ "$1" = --windows ] && w=$2; shift; done; a=${w%%,*}; b=${w#*,}
while IFS= read -r g; do
  [ "$g" = "$x3" ] && continue
  if [ "$g" = "$x5" ]; then echo "$g masks=1 w$a=PASS w$b=PRUNE t=0"; else echo "$g masks=1 w$a=PASS w$b=PASS t=0"; fi
done
EOF
chmod +x $T/s/pool_filter; mkdir $T/w3; awk '{$1 = "B"; print}' $F | sort -s -k1,5 > $T/w3/b.txt   # B: X printed as input
bash $T/s/pc_sides_step.sh 6 $T/w3/b.txt $T/w3/o $OPT > $T/e3 2>&1; r=$?
v3=$(G6="$x3" awk '$3 == ENVIRON["G6"] {print $4}' $T/w3/o.g6); v5=$(G6="$x5" awk '$3 == ENVIRON["G6"] {print $4}' $T/w3/o.g6)
[ $r = 0 ] && [ "$v3" = NOROW ] && [ "$v5" = PX ] && grep -q "pp=$((n - 2)) unk=0 prune=1 norow=1" $T/w3/o.g6 \
   && [ "$(grep -vE '^(PCSUM|DONE) ' $T/w3/o.g6 | awk '{print $3}')" = "$(awk '{print $6}' $T/w3/b.txt)" ] \
  && ok "(3) stub: no-row side NOROW, PRUNE side PX, order kept" || no "(3) rc $r: v3=$v3 v5=$v5 $(grep PCSUM $T/w3/o.g6 2> /dev/null) $(head -3 $T/e3)"
# (4)
mkdir $T/w4; { head -2 $F; echo "B 3 x 4 5/6 GAILj{"; } > $T/w4/b.txt
bash $T/r/pc_sides_step.sh 6 $T/w4/b.txt $T/w4/o $OPT > /dev/null 2>&1; r1=$?
printf '#!/bin/bash\nexit 3\n' > $T/s/pool_filter; head -2 $F > $T/w4/c.txt
bash $T/s/pc_sides_step.sh 6 $T/w4/c.txt $T/w4/p $OPT > /dev/null 2>&1; r2=$?
bash $T/r/pc_sides_step.sh 6 $T/w4/c.txt $T/w4/q --omega 6 --alpha 6 --maxreg 6 > /dev/null 2>&1; r3=$?
[ $r1 != 0 ] && [ $r2 != 0 ] && [ $r3 != 0 ] && [ ! -e $T/w4/o.g6 ] && [ ! -e $T/w4/p.g6 ] && [ ! -e $T/w4/q.g6 ] \
  && ok "(4) malformed line / failing pool_filter / missing --node-limit refused (rc $r1 $r2 $r3, no output)" || no "(4) rc $r1 $r2 $r3"
# (5)
mkdir $T/w5; head -2 $F > $T/w5/b.txt
bash $T/r/pc_sides_step.sh 6 $T/w5/b.txt $T/w5/o $OPT --pf-bin auto > $T/e5 2>&1; r=$?
[ $r = 0 ] && [ "$(tail -1 $T/w5/o.g6)" = "DONE 2" ] && ok "(5) --pf-bin auto falls back to pool_filter" || no "(5) rc $r $(head -1 $T/e5)"
echo "test_pc_sides_step: $pass passed, $failn failed"; [ $failn = 0 ]
