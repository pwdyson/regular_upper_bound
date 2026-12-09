#!/bin/bash
# T29-V2 on the fleet (2026-11-26): scripts/vwl_step.sh (worker step), scripts/vwl_central.sh (coordinator side) and
# pool_filter_deep.sh --verify-log. Fixture tests/data/vwl/t29_q00_slice.log: 67 lines of the t29 q00 pass record
# (runs/t29_q00_fleet_20261116_210209, order field put back): 30 order-11, 20 order-12, 3 open case-16 end checks (14U16U),
# 4 D lines (14U16D, end deletions: no deletion line in the record), 10 order-13. Checks:
# (1) the step on the fixture in 3 batches: each batch writes VWLSUM + "DONE <n>", the VWLSUM lines sum to 67, and every
#     DISAGREE line of the direct run (verify_window_log.sh on the whole fixture, same options) is in the batches' output;
# (2) vwl_central.sh: totals OK, the 4 D lines confirmed by the direct deletion re-check, the 3 open end checks listed,
#     0 disagreements left (exit 0);
# (3) mutants: an R turned into P on one line -> a DISAGREE that vwl_central.sh keeps (exit 1); a missing labelg -> the step
#     exits non-zero with no output file (worker.py reassigns the batch); a wrong --total -> vwl_central.sh FAIL;
#     the step refuses a batch whose verifier summary would not count its lines (verify_window_log.sh replaced by a stub);
# (4) pool_filter_deep.sh --verify-log --dry-run names the step and its tools; --verify-log without --order is refused.
set -u
cd "$(dirname "$0")"
PASS=0; FAIL=0
check() { if [ "$3" = "$2" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
G=$(cd .. && pwd); FX=$G/tests/data/vwl/t29_q00_slice.log
T=$(mktemp -d "${TMPDIR:-/tmp}/vwl_step_XXXXXX"); trap 'rm -rf "$T"' EXIT
V=(--order 29 --cases 14,16 --L 18 --node-limit 10000000 --triple --struct-root-fast --mu-cap 14 --omega 6 --alpha 5 --require-d --require-closed)
DEP=$T/dep; mkdir -p $DEP   # a host's run directory: the step and its tools side by side
cp $G/scripts/vwl_step.sh $G/scripts/verify_window_log.sh $G/scripts/window_log_expand.sh $G/scripts/g6_deletions.py $DEP/
cp $G/bin/glue_mac $G/bin/pool_filter $DEP/
check "fixture: 67 lines" 67 "$(grep -c . $FX)"

# direct run on the whole fixture
bash $G/scripts/verify_window_log.sh $FX "${V[@]}" > $T/direct.out 2>&1
grep '^DISAGREE ' $T/direct.out | sort > $T/direct.dis
# (1) the step in 3 batches
mkdir -p $T/w; split -n l/3 -d -a 1 $FX $T/w/b
: > $T/run.g6; ok=0
for b in $T/w/b?; do
    bash $DEP/vwl_step.sh 6 $b $b.out "${V[@]}" 2> $b.err && [[ -s $b.out.g6 ]] && ok=$((ok + 1))
    grep -v '^DONE ' $b.out.g6 >> $T/run.g6
    [[ "$(tail -1 $b.out.g6)" == "DONE $(grep -c . $b)" ]] || echo "batch $b: last line $(tail -1 $b.out.g6)"
done
check "step: 3 batches, each exit 0 with an output file" 3 $ok
check "step: each output ends DONE <batch lines>" 3 "$(for b in $T/w/b?; do [[ "$(tail -1 $b.out.g6)" == "DONE $(grep -c . $b)" ]] && echo y; done | grep -c y)"
check "step: VWLSUM lines sum to 67" 67 "$(awk '$1 == "VWLSUM" {split($2, a, "="); s += a[2]} END {print s}' $T/run.g6)"
grep '^DISAGREE ' $T/run.g6 | sort > $T/step.dis
check "step: every DISAGREE line of the direct run is in the batches' output" 0 "$(comm -23 $T/direct.dis $T/step.dis | wc -l)"
check "direct run: the 3 open end checks and 4 unconfirmed D lines are its DISAGREE lines" "3 4 7" \
    "$(grep -c 'end check: case 16 open' $T/direct.dis) $(grep -c 'case 16 D: no one-vertex deletion' $T/direct.dis) $(wc -l < $T/direct.dis)"

# (2) central
bash $G/scripts/vwl_central.sh $T/run.g6 $FX $T/c1 --total 67 --rerun-node-limit 100000000 --nested -- "${V[@]}" > $T/c1.out 2>&1
check "central: exit 0, 0 disagreements left" "0 0" "$? $(wc -l < $T/c1/disagree_final.txt)"
check "central: 4 D lines re-checked, all confirmed" 1 "$(grep -c '^(c) D lines re-checked directly: 4, not confirmed 0$' $T/c1/summary.txt)"
check "central: the 3 open end checks listed (case 16, order 12)" "3 3" \
    "$(wc -l < $T/c1/open_endchecks.txt) $(awk '$2 == 12 && $3 == 16' $T/c1/open_endchecks.txt | wc -l)"
check "central: open list = the direct run's open graphs" 0 \
    "$(comm -3 <(grep 'end check' $T/direct.dis | awk '{print $2}' | sort) <(awk '{print $1}' $T/c1/open_endchecks.txt | sort) | wc -l)"

# (3) mutants
ln=$(awk '$1 == 11 && $4 ~ /^14R/ {print NR; exit}' $FX)
awk -v n=$ln 'NR == n {sub(/^14R/, "14P", $4)} {print}' $FX > $T/mut.log
check "mutant fixture: one line changed" 1 "$(diff $FX $T/mut.log | grep -c '^>')"
bash $DEP/vwl_step.sh 6 $T/mut.log $T/mut.out "${V[@]}" 2> /dev/null
check "mutant R->P: the step reports 'logged P, pool_filter PRUNE'" 1 "$(grep -c 'case 14: logged P, pool_filter PRUNE' $T/mut.out.g6)"
grep -v '^DONE ' $T/mut.out.g6 > $T/mrun.g6
bash $G/scripts/vwl_central.sh $T/mrun.g6 $T/mut.log $T/c2 --total 67 --rerun-node-limit 100000000 --nested -- "${V[@]}" > /dev/null 2>&1
check "mutant R->P: central exits 1 and keeps that disagreement" "1 1" "$? $(grep -c 'logged P, pool_filter PRUNE' $T/c2/disagree_final.txt)"
LABELG_BIN=$T/no_such_tool bash $DEP/vwl_step.sh 6 $T/w/b0 $T/nolg "${V[@]}" 2> $T/nolg.err
check "missing labelg: the step exits non-zero, no output file" "1 0" "$? $(ls $T/nolg.g6 2>/dev/null | wc -l)"
for d in nauty2_9_3 nauty2_9_1 Documents/erdos_82/nauty2_9_1; do   # each host install place, PATH skipped
    h=$T/h_${d//\//_}; mkdir -p $h/$d; ln -s "$(command -v labelg || command -v nauty-labelg)" $h/$d/labelg
    HOME=$h VWL_SKIP_PATH_LABELG=1 bash $DEP/vwl_step.sh 6 $T/w/b0 $h.out "${V[@]}" 2> /dev/null
    check "labelg found in ~/$d" "0 DONE $(grep -c . $T/w/b0)" "$? $(tail -1 $h.out.g6 2>/dev/null)"
done
mkdir -p $T/h_none; HOME=$T/h_none VWL_SKIP_PATH_LABELG=1 bash $DEP/vwl_step.sh 6 $T/w/b0 $T/h_none.out "${V[@]}" 2> /dev/null
check "no labelg in any place: the step exits 1, no output" "1 0" "$? $(ls $T/h_none.out.g6 2>/dev/null | wc -l)"
bash $G/scripts/vwl_central.sh $T/run.g6 $FX $T/c3 --total 66 --rerun-node-limit 100000000 -- "${V[@]}" > /dev/null 2>&1
check "wrong --total: central exits 1 with FAIL" "1 1" "$? $(grep -c '^FAIL: the batches verified 67 lines, the record has 66' $T/c3/summary.txt)"
mkdir -p $T/dep2; cp $DEP/* $T/dep2/
printf '#!/bin/bash\necho "verified 5 lines, 10 case checks, 0 disagreements"\n' > $T/dep2/verify_window_log.sh
bash $T/dep2/vwl_step.sh 6 $T/w/b0 $T/stub "${V[@]}" 2> $T/stub.err
check "verifier counting the wrong number of lines: the step refuses (exit 1, no output)" "1 0" "$? $(ls $T/stub.g6 2>/dev/null | wc -l)"

# (4) pool_filter_deep.sh --verify-log (the fleet launcher: not in the code release, 2026-12-07)
if [ ! -f $G/scripts/pool_filter_deep.sh ]; then echo "SKIP: (4) pool_filter_deep.sh not present"; echo "Results: $PASS passed, $FAIL failed"; [ "$FAIL" = 0 ]; exit; fi
printf 'hostA 2 x\n' > $T/hosts.txt
out=$(bash $G/scripts/pool_filter_deep.sh --input $FX --total 67 --k 6 --coord 127.0.0.1 --hosts $T/hosts.txt --workdir $T/runs/v1 \
    --port 7795 --verify-log --pf-args "${V[*]}" --dry-run 2>&1)
check "pool_filter_deep --verify-log --dry-run: deploys the step and its tools" "1 1 1 1" \
    "$(grep -c 'vwl_step.sh' <<< "$out" | awk '{print ($1 > 0)}') $(grep -c 'verify_window_log.sh' <<< "$out" | awk '{print ($1 > 0)}') $(grep -c 'window_log_expand.sh' <<< "$out" | awk '{print ($1 > 0)}') $(grep -c 'g6_deletions.py' <<< "$out" | awk '{print ($1 > 0)}')"
check "pool_filter_deep --verify-log --dry-run: workers run the step with the options" 1 \
    "$(grep -c -- "--binary v1/vwl_step.sh --extra \"--order 29 --cases 14,16" <<< "$out")"
bash $G/scripts/pool_filter_deep.sh --input $FX --total 67 --k 6 --coord 127.0.0.1 --hosts $T/hosts.txt --workdir $T/runs/v2 \
    --port 7795 --verify-log --pf-args "--cases 14,16" --dry-run > $T/noorder.out 2>&1
check "pool_filter_deep --verify-log without --order: refused" "1 1" "$? $(grep -c 'needs --order and --cases' $T/noorder.out)"

echo "Results: $PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
