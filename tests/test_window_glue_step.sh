#!/bin/bash
# Test for scripts/window_glue_step.sh (2026-10-29). Positive controls: the maximum-degree-12 splits of 20 known order-18
# ge6_5_6 witnesses (tests/data/window_glue/ctl12.g6: complements of A = N(u)), window 5:5:15 at (6,5) with the quad
# stage, glued with the 32 complemented order-5 ge6_5_5 (b5c.g6), --glue-lo 5 --glue-hi 15: every control is kept and
# gets >= 1 completion, and every completion, complemented, is a clean order-18 ge6_5_6 graph (check_clean --k 6 --omega
# 5 --alpha 6) with all degrees in [2, 12]. Also: 10 sample graphs run end to end with GLUED / DONE consistent; the
# pair count check; refusals (no pool, two windows, output base = the input).
set -u
cd "$(dirname "$0")"
T=$(mktemp -d "${TMPDIR:-/tmp}/wgs_test_XXXXXX"); trap 'rm -rf $T' EXIT
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
N=${NAUTY_DIR:-$HOME/nauty2_9_3}; D=data/window_glue
mkdir -p $T/w; cp ../scripts/window_glue_step.sh $T/w/; cp $D/b5c.g6 $T/w/
${CC:-cc} -O3 -mpopcnt -I../src -o $T/w/glue_mac ../src/glue_mac.c 2>/dev/null && ${CC:-cc} -O3 -mpopcnt -I../src -o $T/w/pool_filter ../src/pool_filter.c 2>/dev/null || { echo "FAIL: build"; exit 1; }
A="--omega 6 --alpha 5 --node-limit 1000000 --mu-window --demand-bounds --triple-prop --quad-window --window 5:5:15 --glue-pool b5c.g6 --glue-lo 5 --glue-hi 15"
cp $D/ctl12.g6 $T/c_in.g6
bash $T/w/window_glue_step.sh 6 $T/c_in.g6 $T/c $A 2> $T/c.err; rc=$?
check "controls: rc 0, DONE 20" "0 DONE 20" "$rc $(tail -1 $T/c.g6)"
check "controls: all 20 kept" "20" "$(grep -c ' rows=' $T/c.g6)"
awk '$1 == "C" {print $2}' $T/c.g6 > $T/comp.g6
check "controls: GLUED line = kept and completions" "GLUED 20 $(grep -c . $T/comp.g6)" "$(grep '^GLUED' $T/c.g6)"
check "controls: completions found" "1" "$([ $(grep -c . $T/comp.g6) -ge 20 ] && echo 1)"
check "completion lines are 'C <g6>' (2026-10-30), none 'COMPLETION'" "0 0" "$(awk '$1 == "C" && NF != 2' $T/c.g6 | grep -c .) $(grep -c '^COMPLETION' $T/c.g6)"
# --kappa-min (2026-10-30): passed to pool_filter; the 20 controls + 10 graphs the window prunes, with and without
# --kappa-min 5 (window T = 5): byte-identical output; a bad value refused
cat $T/c_in.g6 $D/a12c_10.g6 > $T/k_in.g6
bash $T/w/window_glue_step.sh 6 $T/k_in.g6 $T/k0 $A 2> /dev/null; rc0=$?
bash $T/w/window_glue_step.sh 6 $T/k_in.g6 $T/k1 $A --kappa-min 5 2> /dev/null; rc1=$?
check "--kappa-min 5: rc 0, output identical to without (30 graphs, 20 kept)" "0 0 same 20" "$rc0 $rc1 $(cmp -s $T/k0.g6 $T/k1.g6 && echo same) $(grep -c ' rows=' $T/k1.g6)"
bash $T/w/window_glue_step.sh 6 $T/k_in.g6 $T/k2 $A --kappa-min x 2> $T/k2.err; rc=$?
check "--kappa-min x refused (rc 2)" "2 1" "$rc $(grep -c 'bad --kappa-min' $T/k2.err)"
# --glue-aut-break (2026-10-31): glue_mac --aut-break; the controls with it: all 20 kept, GLUED consistent, no more
# completion lines than without, and (with labelg) the same completions up to isomorphism
bash $T/w/window_glue_step.sh 6 $T/c_in.g6 $T/ab $A --glue-aut-break 2> /dev/null; rc=$?
awk '$1 == "C" {print $2}' $T/ab.g6 > $T/abcomp.g6
check "--glue-aut-break: rc 0, all 20 kept, GLUED consistent, lines <= without" "0 20 GLUED 20 $(grep -c . $T/abcomp.g6) 1" "$rc $(grep -c ' rows=' $T/ab.g6) $(grep '^GLUED' $T/ab.g6) $([ $(grep -c . $T/abcomp.g6) -le $(grep -c . $T/comp.g6) ] && echo 1)"
if [ -x $N/labelg ]; then
    check "--glue-aut-break: the same completions up to isomorphism" "$($N/labelg -q $T/comp.g6 2>/dev/null | sort -u | md5sum)" "$($N/labelg -q $T/abcomp.g6 2>/dev/null | sort -u | md5sum)"
fi
if [ -x $N/complg ] && [ -x $N/pickg ] && [ -x ../bin/check_clean ]; then   # nauty + check_clean (absent in the macOS bundle)
    $N/complg -q < $T/comp.g6 > $T/compc.g6
    check "every completion (complemented) is clean at (5,6)" "0" "$(../bin/check_clean $T/compc.g6 --k 6 --omega 5 --alpha 6 2>&1 >/dev/null | grep -o 'dirty=[0-9]*' | tr -dc 0-9)"
    check "every completion: order 18, degrees in [2, 12]" "$(grep -c . $T/compc.g6)" "$($N/pickg -q -d2: -D0:12 $T/compc.g6 2>/dev/null | awk -v n=18 'substr($0,1,1) == sprintf("%c", 63 + n)' | grep -c .)"
else echo "SKIP: completion checks (no $N/complg, $N/pickg or ../bin/check_clean)"; fi
# --glue-parents: a parent cover of the pool gives the same completions
cp $D/ctl12.g6 $T/cin.g6
if [ -x $N/labelg ] && command -v python3 > /dev/null; then   # parent_cover.py needs python3 + labelg
    python3 -I ../scripts/parent_cover.py --ratio 1 --labelg $N/labelg $T/w/b5c.g6 $T/w/b5c.cov > /dev/null 2>&1
    check "parent cover built" "1" "$([ -s $T/w/b5c.cov ] && echo 1)"
    bash $T/w/window_glue_step.sh 6 $T/cin.g6 $T/cp $A --glue-parents b5c.cov 2> $T/cp.err; rc=$?
    check "with --glue-parents: rc 0, the same completions" "0 same" "$rc $(cmp -s <(awk '$1 == "C"' $T/c.g6 | sort) <(awk '$1 == "C"' $T/cp.g6 | sort) && echo same)"
else echo "SKIP: --glue-parents checks (no python3 or $N/labelg)"; fi
bash $T/w/window_glue_step.sh 6 $T/cin.g6 $T/cq $A --glue-parents none.cov 2> $T/cq.err; rc=$?
check "missing parents file refused" "2 1" "$rc $(grep -c 'no parents file' $T/cq.err)"
cp $D/a12c_10.g6 $T/s_in.g6
bash $T/w/window_glue_step.sh 6 $T/s_in.g6 $T/s $A 2> $T/s.err; rc=$?
check "10 samples: rc 0, DONE 10" "0 DONE 10" "$rc $(tail -1 $T/s.g6)"
check "10 samples: GLUED counts the kept lines" "$(grep -c ' rows=' $T/s.g6)" "$(awk '$1 == "GLUED" {print $2}' $T/s.g6)"
bash $T/w/window_glue_step.sh 6 $T/c.g6 $T/x --omega 6 --alpha 5 --window 5:5:15 --glue-pool none.g6 --glue-lo 5 --glue-hi 15 2> $T/x.err; rc=$?
check "missing glue pool refused" "2 1" "$rc $(grep -c 'no glue pool' $T/x.err)"
bash $T/w/window_glue_step.sh 6 $T/c.g6 $T/y --omega 6 --alpha 5 --window 5:5:15 --window 5:5:14 --glue-pool b5c.g6 --glue-lo 5 --glue-hi 15 2> $T/y.err; rc=$?
check "two windows refused" "2 1" "$rc $(grep -c 'exactly one --window' $T/y.err)"
# output base = the input name (2026-10-29: the --glue-parents check once overwrote its own input this way)
cp $D/ctl12.g6 $T/same.g6; h=$(cksum < $T/same.g6)
bash $T/w/window_glue_step.sh 6 $T/same.g6 $T/same $A 2> $T/same.err; rc=$?
check "output = input refused, input unchanged" "2 1 $h" "$rc $(grep -c 'is the input file' $T/same.err) $(cksum < $T/same.g6)"
# BSD wc (macOS) pads its count with spaces: DONE / GLUED must still be "DONE n" (2026-10-29)
mkdir -p $T/bsd; printf '#!/bin/bash\nprintf "%%8d\\n" "$(/usr/bin/wc "$@" | awk \x27{print $1}\x27)"\n' > $T/bsd/wc; chmod +x $T/bsd/wc
check "fake BSD wc pads" "       3" "$(printf 'a\nb\nc\n' | PATH=$T/bsd:$PATH wc -l)"
cp $D/a12c_10.g6 $T/bsd_in.g6
PATH=$T/bsd:$PATH bash $T/w/window_glue_step.sh 6 $T/bsd_in.g6 $T/bsd_o $A 2> $T/bsd.err; rc=$?
check "with a padding wc: rc 0, \"DONE 10\", GLUED unpadded" "0 DONE 10 1" "$rc $(tail -1 $T/bsd_o.g6) $(grep -cE '^GLUED [0-9]+ [0-9]+$' $T/bsd_o.g6)"
# bash 3.2 (macOS /bin/bash) with set -u: an empty "${a[@]}" is an unbound-variable error; only ${a[@]+"${a[@]}"} (2026-10-29)
check "no bare \"\${a[@]}\" expansions (bash 3.2 + set -u)" "0" "$(grep -cE '(^|[^+])"\$\{[a-z]+\[@\]\}"' $T/w/window_glue_step.sh)"
# --show-nodes passed to pool_filter: kept lines carry " nodes=N" (2026-10-30)
cp $D/a12c_10.g6 $T/sn_in.g6
bash $T/w/window_glue_step.sh 6 $T/sn_in.g6 $T/sn $A --show-nodes 2> $T/sn.err; rc=$?
check "--show-nodes: rc 0, every kept line has nodes=, same kept graphs and completions" "0 1 same" "$rc $([ $(grep -c ' rows=' $T/sn.g6) -eq $(grep -cE ' rows=.* nodes=[0-9]+' $T/sn.g6) ] && echo 1) $(cmp -s <(grep -v '^DONE' $T/s.g6 | awk '{print $1, $2}') <(grep -v '^DONE' $T/sn.g6 | awk '{print $1, $2}') && echo same)"
# --window-log: <out_base>.win = a pool_filter line per graph (verdict, nodes=, t=), NODE_LIMIT, GLUE_T (2026-10-30)
cp $D/a12c_10.g6 $T/wl_in.g6
bash $T/w/window_glue_step.sh 6 $T/wl_in.g6 $T/wl $A --window-log 2> $T/wl.err; rc=$?
check "--window-log: rc 0, 10 graph lines with verdict, nodes= and t=" "0 10" "$rc $(grep -cE '^[^ ]+ masks=[0-9]+ w5:5:15=(PASS|PRUNE|UNKNOWN) nodes=[0-9]+ t=[0-9.]+$' $T/wl.win)"
check "--window-log: NODE_LIMIT and GLUE_T lines (glued = GLUED)" "NODE_LIMIT 1000000 $(awk '$1 == "GLUED" {print $2}' $T/wl.g6)" "$(grep '^NODE_LIMIT' $T/wl.win) $(awk '$1 == "GLUE_T" && $2 ~ /^[0-9]+$/ {print $3}' $T/wl.win)"
check "--window-log: non-PRUNE graphs in .win = kept lines; same output as without" "same same" "$(cmp -s <(grep -E '=(PASS|UNKNOWN) ' $T/wl.win | awk '{print $1}') <(grep ' rows=' $T/wl.g6 | awk '{print $1}') && echo same) $(cmp -s <(grep -v '^DONE' $T/s.g6 | awk '{print $1, $2}') <(grep -v '^DONE' $T/wl.g6 | awk '{print $1, $2}') && echo same)"
echo "$PASS passed, $FAIL failed"; [ $FAIL -eq 0 ]
