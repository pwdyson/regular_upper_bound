#!/bin/bash
# test_t29_ladder.sh (2026-11-19) -- scripts/t29_ladder.sh on 4 of q01's open case-16 end checks (tests/data/t29_ladder/open.txt,
# from runs/t29_q00_post_20261117_084102/open16.txt): verdicts as the single-process ladder and runs/t29_q01_p4_20261119_140522
# found them (K?PcXUAKGjiN, K?CXI_bO{Rpv PRUNE at a; K?E@I`GEXNtv PASS at a, PRUNE at b; KR?G?KIAwN`| PASS at a and b, PRUNE
# at c), P lines first, the route count from step c only, resume skips done chunks, a workdir split from another input is
# refused, a failing pool_filter leaves the chunk not done (rc 1), jobs.txt overrides JOBS, every log line timestamped.
# ~1-2 CPU min (real glue_mac / pool_filter).
cd "$(dirname "$0")" || exit 1; export LC_ALL=C
G=$(cd .. && pwd); S=$G/scripts/t29_ladder.sh; IN=$G/tests/data/t29_ladder/open.txt
export PF=${PF:-$G/bin/pool_filter} NI=""
PASS=0; FAIL=0
check() { if [ "$2" = "$3" ]; then echo "PASS: $1"; PASS=$((PASS+1)); else echo "FAIL: $1 (expected '$2', got '$3')"; FAIL=$((FAIL+1)); fi; }
T=$(mktemp -d /tmp/t29_ladder_test_XXXXXX); [ -n "${KEEP:-}" ] && echo "keeping $T" || trap 'rm -rf "$T"' EXIT
verd() { awk '{for (i = 2; i <= NF; i++) if ($i ~ /^w[0-9]/) { split($i, a, "="); print $1 "=" a[2] }}' "$1" | sort | paste -sd' '; }

CHUNK=1 bash $S $IN $T/w 2 > $T/o1 2>&1; rc=$?
check "rc 0, 4 chunks done" "0 4" "$rc $(ls $T/w/c_*/.done | wc -l)"
check "P lines first (chunks 0, 1)" "K?E@I\`GEXNtv KR?G?KIAwN\`|" "$(cat $T/w/c_0000/in.g6 $T/w/c_0001/in.g6 | paste -sd' ')"
check "step a verdicts" "K?CXI_bO{Rpv=PRUNE K?E@I\`GEXNtv=PASS K?PcXUAKGjiN=PRUNE KR?G?KIAwN\`|=PASS" "$(verd $T/w/a.out)"
check "step b verdicts" "K?E@I\`GEXNtv=PRUNE KR?G?KIAwN\`|=PASS" "$(verd $T/w/b.out)"
check "step c verdicts" "KR?G?KIAwN\`|=PRUNE" "$(verd $T/w/c.out)"
check "nothing left, no PASS under step c's options" "0 0" "$(wc -l < $T/w/left_d.g6) $(wc -l < $T/w/pass_c.g6)"
L=$(ls $T/w/ladder_*.log | head -1)
check "summary line: 4 open -> 0 left, route count 0" "yes" "$(grep -q 'ladder: 4 open -> 0 left (left_d.g6); PASS under step c.s options: 0 ' $L && echo yes)"
check "every log line timestamped" "0" "$(grep -vc '^\[20[0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9:]*\] ' $L)"
check "log records the command and md5s" "yes" "$(grep -q 'command: .*input md5 [0-9a-f]\{32\}.*pool_filter md5 [0-9a-f]\{32\}' $L && echo yes)"

m0=$(stat -c %Y $T/w/c_0000/a.out); sleep 1
echo 1 > $T/w/jobs.txt
CHUNK=1 bash $S $IN $T/w 2 > /dev/null 2>&1; rc=$?
L2=$(ls -t $T/w/ladder_*.log | head -1)
check "resume: rc 0, nothing recomputed, jobs.txt overrides JOBS" "0 $m0 yes yes" \
  "$rc $(stat -c %Y $T/w/c_0000/a.out) $(grep -q 'chunks: 4; done before this start: 4' $L2 && echo yes) $(grep -q 'JOBS 1,' $L2 && echo yes)"

head -2 $IN > $T/other.txt
bash $S $T/other.txt $T/w 2 > /dev/null 2>&1; check "workdir split from another input refused" "1" "$?"

PF=/bin/false CHUNK=2 bash $S $IN $T/wf 2 > /dev/null 2>&1; rc=$?
check "failing pool_filter: rc 1, no chunk done" "1 0" "$rc $(ls $T/wf/c_*/.done 2> /dev/null | wc -l)"
bash $S $T/missing.txt $T/wm 2 > /dev/null 2>&1; check "missing input: rc 1" "1" "$?"

# PREA: step-a lines taken as given. A planted PRUNE line for KR?G?KIAwN`| (really PASS at a, b) must close it at a; the
# other three graphs are tested at a as usual (so K?E@I`GEXNtv still reaches b).
grep -F 'KR?G?KIAwN`|' $T/w/a.out | sed 's/=PASS/=PRUNE/' > $T/prea.txt
PREA=$T/prea.txt CHUNK=1 bash $S $IN $T/wp 2 > /dev/null 2>&1; rc=$?
check "PREA: rc 0, planted line used, the rest tested" "0|K?CXI_bO{Rpv=PRUNE K?E@I\`GEXNtv=PASS K?PcXUAKGjiN=PRUNE KR?G?KIAwN\`|=PRUNE|K?E@I\`GEXNtv=PRUNE|" \
  "$rc|$(verd $T/wp/a.out)|$(verd $T/wp/b.out)|$(verd $T/wp/c.out)"
check "PREA: logged with md5" "yes" "$(grep -q 'PREA .*: 1 step-a lines taken as given (md5 [0-9a-f]\{32\})' $(ls $T/wp/ladder_*.log) && echo yes)"
PREA=$T/none.txt bash $S $IN $T/wq 2 > /dev/null 2>&1; check "PREA missing: rc 1" "1" "$?"

# summary.txt = this run's final line. A planted log whose name sorts last (as the stopped v1 ladder's did in t28 T2) must not
# be what callers see; a failed run leaves its FAIL line, not an old summary.
check "summary.txt after the refused run above (other input): its FAIL line" "yes" "$(grep -q '^\[.*\] FAIL: .* split from another input' $T/w/summary.txt && echo yes)"
echo "[2099-01-01 00:00:00] ladder: 4 open -> 99 left (planted)" > $T/w/ladder_20991231_235959.log
CHUNK=1 bash $S $IN $T/w 2 > /dev/null 2>&1
check "summary.txt: not the planted log that sorts last" "1 0" "$(grep -c '4 open -> 0 left' $T/w/summary.txt) $(grep -c planted $T/w/summary.txt)"
rm $T/w/ladder_20991231_235959.log
PF=$T/no_such_pf CHUNK=1 bash $S $IN $T/w 2 > /dev/null 2>&1
check "summary.txt after a failed rerun: its FAIL line only" "1 0" "$(grep -c 'FAIL' $T/w/summary.txt) $(grep -c 'ladder:' $T/w/summary.txt)"

# --- pooled deletions (version 2), with stub glue_mac / pool_filter (real deletion tests take minutes even at 1e4 nodes).
# tests/data/t29_ladder/pool.g6: the 4 graphs above, a relabelled copy of K?E@I`GEXNtv (nauty-ranlabg -S7), and t25's step-c
# survivor K?S`I?^MQMrw; 72 deletions, 57 distinct canonical (the copy shares all 12 of its original's). Stub verdicts (by
# canonical g6, window, node limit): graph 1 has a deletion without rows (closed at d1); graph 2 a deletion PRUNE at ND1;
# graph 3 (and so its copy) and graph 6 their smallest canonical deletion PRUNE at ND2; graph 4 PASS at a-c, deletions all
# UNKNOWN except one PASS at ND1 (final: not retested in d2) -> left_d = pass_c = graph 4. Rounds of 1 deletion: most-open-
# parents first, so 1 + 9 + 1 tested in d2, 44 skipped.
P=$G/tests/data/t29_ladder/pool.g6; LGR=/usr/bin/nauty-labelg
mapfile -t PG < $P
python3 -I $G/scripts/g6_deletions.py < $P > $T/pd.txt; awk '{print $1}' $T/pd.txt | $LGR -q 2> /dev/null | paste -d' ' $T/pd.txt - > $T/pdc.txt
dmin() { awk -v l=$1 '$2 == l {print $4}' $T/pdc.txt | sort | head -1; }
dany() { awk -v l=$1 '$2 == l {print $4}' $T/pdc.txt | sort | tail -1; }
{ echo "$(dmin 2) 16:10:17 111 PRUNE"; echo "$(dmin 3) 16:10:17 222 PRUNE"; echo "$(dmin 6) 16:10:17 222 PRUNE"; echo "$(dany 4) 16:10:17 111 PASS"
  for nl in 333; do echo "${PG[3]} 16:11:17 $nl PASS"; done; } > $T/vt.txt
dany 1 > $T/norows.txt
cat > $T/gm.sh << 'EOF'
#!/bin/bash
f=${@: -1}; awk 'FILENAME == ARGV[1] { n[$1] = 1; next } !($1 in n)' "$NOROWS" "$f"
EOF
cat > $T/pf.sh << 'EOF'
#!/bin/bash
w=; nl=; while [ $# -gt 0 ]; do case $1 in --windows) w=$2; shift;; --node-limit) nl=$2; shift;; esac; shift; done
echo "$w $nl" >> "$PFLOG"
awk -v w="$w" -v nl="$nl" 'FILENAME == ARGV[1] { if ($2 == w && $3 == nl) v[$1] = $4; next }
     { print $1, "masks=1", "w" w "=" (($1 in v) ? v[$1] : "UNKNOWN"), "t=0" }' "$VT" -
EOF
printf '#!/bin/sh\nexec cat\n' > $T/cat.sh; chmod +x $T/gm.sh $T/pf.sh $T/cat.sh
export NOROWS=$T/norows.txt VT=$T/vt.txt PFLOG=$T/pf.log
pool() { env PF=$T/pf.sh GM=$T/gm.sh NLA=333 ND1=111 ND2=222 DCHUNK=1 "$@"; }
pool DROUND=1 bash $S $P $T/p 1 > /dev/null 2>&1; rc=$?
L=$(ls $T/p/ladder_*.log | head -1)
check "pool: rc 0, left_d = pass_c = graph 4" "0 ${PG[3]} ${PG[3]}" "$rc $(cat $T/p/left_d.g6) $(cat $T/p/pass_c.g6)"
check "pool: 6 left after c, 72 deletions, 57 distinct" "yes" "$(grep -q 'd: 6 graphs left after c; 72 deletions, 57 distinct' $L && echo yes)"
check "pool: d1 left 55 of 57 (1 PASS); d2 tested 11 in 11 rounds, 44 skipped" "yes" "$(grep -q 'd: d1 left 55 of 57 (1 PASS, final); d2 tested 11 in 11 rounds, 44 skipped' $L && echo yes)"
check "pool: node limits a-c 333, d1 111, d2 222" "3 333|57 111|11 222" "$(awk '{print $2}' $PFLOG | uniq -c | awk '{print $1, $2}' | paste -sd'|')"
check "pool: del.txt maps 72 (parent, deletion, canonical)" "72 6" "$(wc -l < $T/p/del/del.txt) $(awk '{print $1}' $T/p/del/del.txt | sort -u | wc -l)"
check "pool: every log line timestamped" "0" "$(grep -vc '^\[20[0-9][0-9]-[0-9][0-9]-[0-9][0-9] [0-9:]*\] ' $L)"
: > $PFLOG; rm $T/p/del/d2_r0005/c_0000/.done $T/p/del/d2_r0005/c_0000/d.out
pool DROUND=1 bash $S $P $T/p 1 > /dev/null 2>&1; rc=$?
L2=$(ls -t $T/p/ladder_*.log | head -1)
check "pool resume: rc 0, only the undone d2 chunk rerun, same result" "0 1 ${PG[3]} yes" \
  "$rc $(wc -l < $PFLOG) $(cat $T/p/left_d.g6) $(grep -q 'd2 tested 11 in 11 rounds' $L2 && echo yes)"
check "pool resume: per-round log lines as the first run (open counts from rounds <= k only)" "$(grep 'd2 round' $L | cut -c23-)" "$(grep 'd2 round' $L2 | cut -c23-)"
pool DROUND=1000 bash $S $P $T/q 1 > /dev/null 2>&1; rc=$?
check "pool, one d2 round: same left_d; 32 tested (graphs 3, 4, 6: 12 + 9 + 11), 23 skipped (22 of graphs closed at d1, 1 PASS)" "0 ${PG[3]} yes" "$rc $(cat $T/q/left_d.g6) $(grep -q 'd2 tested 32 in 1 rounds, 23 skipped' $(ls $T/q/ladder_*.log) && echo yes)"
pool bash $S $P $T/r 1 > /dev/null 2>&1; rc=$?; Lr=$(ls $T/r/ladder_*.log)
check "pool defaults, 1 job: DCHUNK2 1, DROUND 1 -> as rounds of 1 (11 tested, 44 skipped)" "0 ${PG[3]} yes yes" \
  "$rc $(cat $T/r/left_d.g6) $(grep -q 'DCHUNK2 1, DROUND 1;' $Lr && echo yes) $(grep -q 'd2 tested 11 in 11 rounds, 44 skipped' $Lr && echo yes)"
pool LG=$T/cat.sh bash $S $P $T/m 1 > /dev/null 2>&1
check "mutant: labelg replaced by cat -> no canonical sharing (distinct > 57)" "yes" \
  "$(grep -o '72 deletions, [0-9]* distinct' $(ls $T/m/ladder_*.log) | awk '{print ($3 > 57) ? "yes" : "no"}')"
cp $P $T/one.g6; echo "${PG[0]}" > $T/one.g6
NOROWS=$T/one.g6 pool bash $S $T/one.g6 $T/n 1 > /dev/null 2>&1; rc=$?
check "graph without rows at a: closed, no deletions" "0 0 yes" "$rc $(wc -l < $T/n/left_d.g6) $(grep -q 'd: 0 graphs left after c; 0 deletions, 0 distinct' $(ls $T/n/ladder_*.log) && echo yes)"
# --- d2 pick over a long candidate list (2026-11-21: q01 ended "FAIL: round 0 pick" -- `sort | head` under pipefail, sort got
# SIGPIPE once its output outgrew the pipe). tests/data/t29_ladder/pick2000.g6 = every 10th of `nauty-geng -q 11 20:20`, first
# 2,000 (stubs only: graph content does not matter): 22,000 deletions, 10,687 distinct; stub pool_filter UNKNOWN everywhere
# except PRUNE at ND2, so every parent closes in d2. The old pick failed this 5 of 5 times (~9 s).
cat > $T/pfk.sh << 'EOF'
#!/bin/bash
nl=; while [ $# -gt 0 ]; do case $1 in --windows) w=$2; shift;; --node-limit) nl=$2; shift;; esac; shift; done
awk -v w="$w" -v v=$([ "$nl" = 222 ] && echo PRUNE || echo UNKNOWN) '{ print $1, "masks=1", "w" w "=" v, "t=0" }'
EOF
printf '#!/bin/bash\ncat "${@: -1}"\n' > $T/gmk.sh; chmod +x $T/pfk.sh $T/gmk.sh
env PF=$T/pfk.sh GM=$T/gmk.sh NLA=333 ND1=111 ND2=222 DCHUNK=1000 DROUND=50 bash $S $G/tests/data/t29_ladder/pick2000.g6 $T/k 4 > /dev/null 2>&1; rc=$?
Lk=$(ls $T/k/ladder_*.log)
check "long d2 pick: rc 0, 2000 open -> 0 left, 10687 distinct deletions, no pick FAIL" "0 0 yes 0" \
  "$rc $(wc -l < $T/k/left_d.g6 2> /dev/null) $(grep -q '22000 deletions, 10687 distinct' $Lk && echo yes) $(grep -c 'FAIL' $Lk)"
# --- q03 options (2026-11-21): SKIPB, NLC2 (step c2), PF_EXTRA (default --show-nodes), opts.ok.
# Real pool_filter, SKIPB=1: no step b; step c on a's two survivors refutes both (K?E@I`GEXNtv, PRUNE at b before, PRUNE at c).
check "default PF_EXTRA: nodes= on every step-a line" "4" "$(grep -c ' nodes=[0-9]' $T/w/a.out)"
SKIPB=1 CHUNK=1 bash $S $IN $T/wb 2 > /dev/null 2>&1; rc=$?
check "SKIPB=1: rc 0, b empty, c tests a's 2 survivors, both PRUNE, 0 left" "0|0|K?E@I\`GEXNtv=PRUNE KR?G?KIAwN\`|=PRUNE|0" \
  "$rc|$(wc -l < $T/wb/b.out)|$(verd $T/wb/c.out)|$(wc -l < $T/wb/left_d.g6)"
check "SKIPB=1: opts.ok and the command line record it" "SKIPB=1 NLC2= PF_EXTRA=--show-nodes yes" \
  "$(cat $T/wb/opts.ok) $(grep -q 'command: .*SKIPB=1 NLC2= ' $(ls $T/wb/ladder_*.log) && echo yes)"
PF_EXTRA= CHUNK=1 bash $S $IN $T/we 2 > /dev/null 2>&1
check "PF_EXTRA empty: no nodes=" "0" "$(cat $T/we/a.out $T/we/b.out $T/we/c.out | grep -c 'nodes=')"
SKIPB=1 CHUNK=1 bash $S $IN $T/w 2 > /dev/null 2>&1; rc=$?
check "rerun with other options than opts.ok: refused" "1 yes" "$rc $(grep -q 'FAIL: .* was started with' $T/w/summary.txt && echo yes)"
rm $T/w/opts.ok
SKIPB=1 CHUNK=1 bash $S $IN $T/w 2 > /dev/null 2>&1; r1=$?
CHUNK=1 bash $S $IN $T/w 2 > /dev/null 2>&1; r2=$?
check "workdir without opts.ok (done chunks): SKIPB refused, defaults resume and write opts.ok" "1 0 yes" \
  "$r1 $r2 $([ -s $T/w/opts.ok ] && echo yes)"
# Stub pool, NLC2=444: step c2 on the 6 left after c; graph 3 PRUNE at 444 (closed before the deletions; its relabelled copy
# is a different g6 and stays), graph 6 PASS at 444 (counts in pass_c; still closed by its PRUNE deletion at ND2).
{ cat $T/vt.txt; echo "${PG[2]} 16:11:17 444 PRUNE"; echo "${PG[5]} 16:11:17 444 PASS"; } > $T/vt2.txt
: > $PFLOG
VT=$T/vt2.txt pool NLC2=444 bash $S $P $T/c2 1 > /dev/null 2>&1; rc=$?
Lc=$(ls $T/c2/ladder_*.log)
check "NLC2: rc 0, left_d = graph 4, pass_c = graphs 4 and 6" "0|${PG[3]}|$(printf '%s\n' "${PG[3]}" "${PG[5]}" | sort | paste -sd' ')" \
  "$rc|$(cat $T/c2/left_d.g6)|$(sort $T/c2/pass_c.g6 | paste -sd' ')"
check "NLC2: c2 tested 6, deletions from c2's 5 survivors (60 deletions, 57 distinct)" "6 yes" \
  "$(wc -l < $T/c2/c2.out) $(grep -q 'd: 5 graphs left after c2; 60 deletions, 57 distinct' $Lc && echo yes)"
check "NLC2: node limits a-c 333 then c2 444" "3 333|1 444" "$(awk '{print $2}' $PFLOG | uniq -c | awk '{print $1, $2}' | head -2 | paste -sd'|')"
check "NLC2: summary has a step c2 line" "yes" "$(grep -q 'step c2: tested 6;' $Lc && echo yes)"
echo "t29_ladder: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
