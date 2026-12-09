#!/bin/bash
# t29_ladder.sh (2026-11-19, the user: "do items needed for current runs", weekly review 2026-11-19 items 1-2) -- the T29 S3
# ladder on open case-16 end checks, in resumable chunks run in parallel. Same steps, windows, options and verdict logic as
# step 5 of runs/t29_q00_post_20261117_084102/run.sh (which ran it as one process: ~15 s per graph, q01's 12,157 ~2 days):
#   a 16:11:17 at 1e7; b + --a-degrees; c + --quad-window --struct-test (each on what the step before left);
#   d one-vertex deletions of what c left, d1 16:10:17 at 1e6 and d2 at 1e7 with c's options; a graph is closed when one of its
#   deletions is PRUNE (heredity).
# A graph (or deletion) without rows from glue_mac (kappa 0) is closed, as there.
# VERSION 2 (2026-11-19, the user: "build it for the q02 post run"): the deletion step is POOLED over the whole run instead of
# per chunk. After every chunk has done a-c, the deletions of all graphs left after c are canonicalised (labelg, as a filter),
# de-duplicated (on t29's q01 open16: 145,884 deletions -> 61,192 distinct; one order-11 graph is a deletion of 163 open graphs)
# and mapped back to their parents (del/del.txt: parent, labelled deletion, canonical deletion). d1 tests every distinct
# deletion; d2 runs in rounds of DROUND deletions, each round taking the untested d1 survivors with the most still-open parents
# first and skipping deletions all of whose parents are closed already (early stop). Verdicts are labelling-invariant, so a
# PRUNE of the canonical form closes every parent; node counts may differ from the labelled form (an UNKNOWN / PRUNE at a fixed
# limit may change either way; soundness does not).
#
# usage: t29_ladder.sh OPEN WORKDIR [JOBS]
#   OPEN: lines "g6 [letters]" (the post-pass open16.txt, or a plain g6 list); lines whose 2nd field has a P go first.
#   WORKDIR: created; WORKDIR/jobs.txt (one number), if present, overrides JOBS (default 4) at start.
#   env: PF (pool_filter, required), GM (glue_mac, default bin/glue_mac), LG (labelg, default /usr/bin/nauty-labelg),
#        CHUNK (graphs per a-c chunk, default 25), DCHUNK (deletions per d1 chunk, default 25), DCHUNK2 (deletions per d2 chunk,
#        default 1), DROUND (deletions per d2 round, default JOBS x DCHUNK2: one wave of chunks, so with one-deletion chunks a
#        graph stops at its first PRUNE deletion at no loss of parallelism; a d2 test is ~100-400 s, a round's overhead well
#        under 1 s; 2026-11-20, the user: "change the defaults"), WIN / DWIN (windows of a-c / d, default 16:11:17 / 16:10:17), NLA / ND1 / ND2 (node limits
#        of a-c / d1 / d2, default 1e7 / 1e6 / 1e7), NI (priority prefix, default nice 19 / ionice -c3 / chrt -i 0), MEM_KB
#        (ulimit -v per chunk, default 4000000), PREA (optional: pool_filter step-a output lines, same WIN / NLA, from an
#        earlier run; their graphs skip step a and keep those lines, the rest are tested; 2026-11-20, q01 resumed after its
#        single-process post run stopped at 7,973 of 12,157).
#   q03 options (2026-11-21, the user: "make the q03 ladder changes now"; defaults keep the old ladder except --show-nodes):
#     SKIPB=1: no step b (step c's options are b's + --quad-window --struct-test at the same window and limit: on q01 / q02 step c
#       refuted all 38 graphs b refuted, JOURNAL "step b refutes nothing"); step c runs on step a's survivors.
#     NLC2=N: step c2 = step c's options at node limit N on what step c left (q02: c at 1e8 closed all 21 c left at 1e7, node
#       counts 10.3M-50.4M); the deletions then start from c2's survivors; a PASS at c2 counts in pass_c like one at c.
#     PF_EXTRA (default --show-nodes): extra pool_filter flags on every call (q03: "--show-nodes --progress", a pool_filter with
#       --progress, e.g. bin/pool_filter3_avx2). Output parsing reads only the w...= tokens, so nodes= / prog= / est= are kept.
#     SKIPB / NLC2 / PF_EXTRA are recorded in WORKDIR/opts.ok at the first start; a rerun with other values is refused (a done
#     chunk would not match); a workdir without opts.ok (older) resumes only with SKIPB=0 and no NLC2.
# Chunks c_NNNN/ (in.g6, steps a-c, .done); deletion chunks del/d1/c_NNNN/ and del/d2_rNNNN/c_NNNN/ (in.g6, out, .done); round
# lists del/d2_rNNNN/list.g6 are kept, so a rerun with the same OPEN resumes where it stopped and makes the same choices.
# Merged at the end: WORKDIR/{a,b,c,d1,d2}.out, left_d.g6 (not closed by the ladder), pass_c.g6 (PASS under step c's options =
# a PASS on the graph itself: ends the route; a / b PASSes do not count), del/del.txt, and the summary in WORKDIR/ladder_<ts>.log.
# WORKDIR/summary.txt: this run's final line only ("ladder: ..." or the FAIL line), removed at start -- callers read this, not
# the last "ladder:" line of ladder_*.log (another ladder's log in the same dir can sort last: t28 T2, 2026-11-20).
# Exit 0 when every chunk finished, else 1.
set -u -o pipefail; export LC_ALL=C
G=${G:-$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)}   # the repo (gluing/): this script's parent directory
WIN=${WIN:-16:11:17}; DWIN=${DWIN:-16:10:17}; NLA=${NLA:-10000000}; ND1=${ND1:-1000000}; ND2=${ND2:-10000000}
SELF=$(readlink -f "$0")
GM=${GM:-$G/bin/glue_mac}; LG=${LG:-/usr/bin/nauty-labelg}; CHUNK=${CHUNK:-25}; DCHUNK=${DCHUNK:-25}; DCHUNK2=${DCHUNK2:-1}; MEM_KB=${MEM_KB:-4000000}
NI=${NI:-nice -n 19 ionice -c3 chrt -i 0}
BASE="--omega 6 --alpha 6 --mu-window --demand-bounds --triple-prop --struct-root-fast"
C_OPT="--a-degrees --quad-window --struct-test"
SKIPB=${SKIPB:-0}; NLC2=${NLC2:-}; PF_EXTRA=${PF_EXTRA---show-nodes}
export WIN DWIN NLA ND1 ND2 GM LG NI MEM_KB SKIPB NLC2 PF_EXTRA
nonprune() { awk '{ for (i = 2; i <= NF; i++) if ($i ~ /^w[0-9]/) { split($i, a, "="); if (a[2] != "PRUNE") { print $1; break } } }' "$1" | sort -u; }
step() {   # name in left windows nodelimit extra... (in the current dir)
    local name=$1 in=$2 left=$3 w=$4 nl=$5; shift 5
    : > $name.out; : > $name.cpu
    [ -s "$in" ] || { : > "$left"; return 0; }
    $GM --omega 6 --alpha 6 --list-rows "$in" > $name.rows 2> $name.gm.err || { echo "glue_mac failed ($name)" >&2; return 1; }
    /usr/bin/time -f '%U %S' -o $name.cpu $NI $PF --windows $w $BASE --node-limit $nl $PF_EXTRA "$@" < $name.rows > $name.out 2> $name.err \
        || { echo "pool_filter failed ($name)" >&2; return 1; }
    nonprune $name.out > "$left"
    rm -f $name.rows
}

if [ "${1:-}" = --chunk ]; then   # one a-c chunk (called by xargs below)
    d=$2; cd "$d" || exit 1; ulimit -v "$MEM_KB"
    if [ -n "${PREA:-}" ]; then   # step a already run on PREA's graphs: take their lines, test only the rest
        awk 'FILENAME == ARGV[1] { p[$1] = 1; next } !($1 in p)' "$PREA" in.g6 > a_in.g6
        step a a_in.g6 left_a.g6 $WIN $NLA || exit 1
        awk 'FILENAME == ARGV[1] { i[$1] = 1; next } ($1 in i)' in.g6 "$PREA" >> a.out
        nonprune a.out > left_a.g6
    else
        step a in.g6 left_a.g6 $WIN $NLA || exit 1
    fi
    if [ "$SKIPB" = 1 ]; then cp left_a.g6 left_b.g6; : > b.out; : > b.cpu   # SKIPB: c tests a's survivors
    else step b left_a.g6 left_b.g6 $WIN $NLA --a-degrees || exit 1; fi
    step c left_b.g6 left_c.g6 $WIN $NLA $C_OPT || exit 1
    if [ -n "$NLC2" ]; then step c2 left_c.g6 left_c2.g6 $WIN $NLC2 $C_OPT || exit 1; cp left_c2.g6 left_cx.g6
    else : > c2.out; : > c2.cpu; cp left_c.g6 left_cx.g6; fi   # left_cx.g6: what the deletions start from
    touch .done
    echo "[$(date '+%F %T')] $(basename "$d") done: in $(wc -l < in.g6), left after a/b/c/c2 $(wc -l < left_a.g6)/$(wc -l < left_b.g6)/$(wc -l < left_c.g6)/$(wc -l < left_cx.g6); cpu $(cat a.cpu b.cpu c.cpu c2.cpu | awk '{s += $1 + $2} END {printf "%.1f", s}') s" >> "$LADDER_LOG"
    exit 0
fi
if [ "${1:-}" = --dchunk ]; then   # one deletion chunk: --dchunk DIR NODELIMIT
    d=$2; cd "$d" || exit 1; ulimit -v "$MEM_KB"
    step d in.g6 left.g6 $DWIN $3 $C_OPT || exit 1
    touch .done; exit 0
fi

OPEN=${1:?usage: t29_ladder.sh OPEN WORKDIR [JOBS]}; W=${2:?usage: t29_ladder.sh OPEN WORKDIR [JOBS]}; JOBS=${3:-4}
mkdir -p "$W" && W=$(cd "$W" && pwd) || exit 1
export LADDER_LOG=$W/ladder_$(date +%Y%m%d_%H%M%S).log
rm -f "$W/summary.txt"   # this run's final line (ladder: ... or FAIL ...); callers read it, never grep ladder_*.log (2026-11-20)
say() { local l="[$(date '+%F %T')] $*"; echo "$l" >> "$LADDER_LOG"; case $* in FAIL*|ladder:*) echo "$l" > "$W/summary.txt";; esac; }
[ -s "$W/jobs.txt" ] && JOBS=$(tr -dc 0-9 < "$W/jobs.txt")
[ -s "$OPEN" ] || { say "FAIL: no input $OPEN"; echo "FAIL: no input $OPEN" >&2; exit 1; }
[ -n "${PF:-}" ] && [ -x "$PF" ] && [ -x "$GM" ] && [ -x "$LG" ] || { say "FAIL: PF / GM / LG not executable"; echo "FAIL: PF / GM / LG not executable" >&2; exit 1; }
[ "${JOBS:-0}" -ge 1 ] 2> /dev/null || { say "FAIL: JOBS '$JOBS'"; exit 1; }
PF=$(readlink -f "$PF"); GM=$(readlink -f "$GM"); LG=$(readlink -f "$LG"); export GM LG   # chunks run in their own dirs
if [ -n "${PREA:-}" ]; then
    [ -s "$PREA" ] || { say "FAIL: PREA '$PREA' missing or empty"; echo "FAIL: PREA missing" >&2; exit 1; }
    PREA=$(readlink -f "$PREA"); export PREA
    say "PREA $PREA: $(wc -l < "$PREA") step-a lines taken as given (md5 $(md5sum < "$PREA" | cut -c1-32)); a.cpu counts only the rest"
fi
DROUND=${DROUND:-$((JOBS * DCHUNK2))}
say "command: cd $PWD && WIN=$WIN DWIN=$DWIN NLA=$NLA ND1=$ND1 ND2=$ND2 SKIPB=$SKIPB NLC2=$NLC2 PF_EXTRA='$PF_EXTRA' $(printf '%q ' "$SELF" "$@"); JOBS $JOBS, CHUNK $CHUNK, DCHUNK $DCHUNK, DCHUNK2 $DCHUNK2, DROUND $DROUND;" \
    "input md5 $(md5sum < "$OPEN" | cut -c1-32); pool_filter md5 $(md5sum < "$PF" | cut -c1-32); glue_mac md5 $(md5sum < "$GM" | cut -c1-32);" \
    "labelg md5 $(md5sum < "$LG" | cut -c1-32); t29_ladder.sh md5 $(md5sum < "$SELF" | cut -c1-32)"
in_md5=$(md5sum < "$OPEN" | cut -c1-32)
split_into() {   # DIR LIST N: LIST's lines into DIR/c_NNNN/in.g6, N per chunk
    awk -v n="$3" -v w="$1" -v prev=-1 '{ c = int((NR - 1) / n); if (c != prev) { if (f != "") close(f); prev = c }
        d = sprintf("%s/c_%04d", w, c); if ((NR - 1) % n == 0) system("mkdir -p " d); f = d "/in.g6"; print > f }' "$2"
}
run_chunks() {   # DIR MODE [NODELIMIT]: run DIR's not-done chunks JOBS at a time; 0 iff all done
    for d in "$1"/c_*; do [ -f "$d/.done" ] || echo "$d"; done | xargs -r -P "$JOBS" -I{} bash "$SELF" $2 {} ${3:-}
    [ "$(ls "$1"/c_*/.done 2> /dev/null | wc -l)" -eq "$(ls -d "$1"/c_* 2> /dev/null | wc -l)" ]
}
if [ -f "$W/chunks.ok" ]; then
    [ "$(cat "$W/chunks.ok")" = "$in_md5" ] || { say "FAIL: $W was split from another input"; echo "FAIL: workdir from another input" >&2; exit 1; }
else
    ls -d "$W"/c_* > /dev/null 2>&1 && { say "FAIL: chunks without chunks.ok in $W"; exit 1; }
    { awk '$2 ~ /P/' "$OPEN"; awk '$2 !~ /P/' "$OPEN"; } | awk '!seen[$1]++ { print $1 }' > "$W/open.g6"
    split_into "$W" "$W/open.g6" "$CHUNK"; rm -f "$W/open.g6"
    echo "$in_md5" > "$W/chunks.ok"
fi
opts="SKIPB=$SKIPB NLC2=$NLC2 PF_EXTRA=$PF_EXTRA"   # the chunk options: one set per workdir
if [ -f "$W/opts.ok" ]; then
    [ "$(cat "$W/opts.ok")" = "$opts" ] || { say "FAIL: $W was started with '$(cat "$W/opts.ok")', not '$opts'"; echo "FAIL: options differ from the workdir's" >&2; exit 1; }
elif ls "$W"/c_*/.done > /dev/null 2>&1; then   # an older workdir: its done chunks ran b and no c2
    [ "$SKIPB" = 0 ] && [ -z "$NLC2" ] || { say "FAIL: $W has done chunks from before opts.ok; SKIPB / NLC2 need a new workdir"; echo "FAIL: old workdir" >&2; exit 1; }
    echo "$opts" > "$W/opts.ok"
else echo "$opts" > "$W/opts.ok"; fi
nch=$(ls -d "$W"/c_* | wc -l); ngr=$(cat "$W"/c_*/in.g6 | wc -l)
say "chunks: $nch; done before this start: $(ls "$W"/c_*/.done 2> /dev/null | wc -l); running $JOBS at a time ($ngr graphs, P first: $(awk '$2 ~ /P/' "$OPEN" | awk '!s[$1]++' | wc -l))"
export PF
run_chunks "$W" --chunk || { n=$(ls "$W"/c_*/.done 2> /dev/null | wc -l); say "FAIL: $n of $nch chunks done (rerun the same command to resume)"; echo "FAIL: $n of $nch chunks done" >&2; exit 1; }
for s in a b c c2; do cat "$W"/c_*/$s.out 2> /dev/null > "$W/$s.out"; done
cat "$W/c.out" "$W/c2.out" | awk '{ for (i = 2; i <= NF; i++) if ($i ~ /^w[0-9].*=PASS/) { print $1; break } }' | sort -u > "$W/pass_c.g6"

# d: pooled deletions
D=$W/del; mkdir -p "$D"
if [ ! -f "$D/del.ok" ]; then
    rm -rf "$D"/d1 "$D"/d2_r*; : > "$D/del.txt"
    for d in "$W"/c_*; do if [ -f "$d/left_cx.g6" ]; then cat "$d/left_cx.g6"; else cat "$d/left_c.g6"; fi; done | sort -u > "$D/parents.g6"
    if [ -s "$D/parents.g6" ]; then
        python3 -I $G/scripts/g6_deletions.py < "$D/parents.g6" > "$D/del_lab.txt" || { say "FAIL: g6_deletions"; exit 1; }
        awk '{ print $1 }' "$D/del_lab.txt" | $LG -q > "$D/del_canon.g6" 2> /dev/null || { say "FAIL: labelg"; exit 1; }
        [ "$(wc -l < "$D/del_lab.txt")" -eq "$(wc -l < "$D/del_canon.g6")" ] || { say "FAIL: labelg line count"; exit 1; }
        paste -d' ' "$D/del_lab.txt" "$D/del_canon.g6" | awk 'FILENAME == ARGV[1] { p[FNR] = $1; next } { print p[$2], $1, $4 }' "$D/parents.g6" - > "$D/del.txt"
        rm -f "$D/del_lab.txt" "$D/del_canon.g6"
    fi
    awk '{ print $3 }' "$D/del.txt" | sort -u > "$D/d_all.g6"
    mkdir -p "$D/d1"; split_into "$D/d1" "$D/d_all.g6" "$DCHUNK"
    touch "$D/del.ok"
fi
say "d: $(wc -l < "$D/parents.g6") graphs left after c$([ -n "$NLC2" ] && echo 2); $(wc -l < "$D/del.txt") deletions, $(wc -l < "$D/d_all.g6") distinct (canonical)"
run_chunks "$D/d1" --dchunk "$ND1" || { say "FAIL: d1 chunks not all done (rerun the same command to resume)"; echo "FAIL: d1" >&2; exit 1; }
cat "$D"/d1/c_*/d.out 2> /dev/null > "$W/d1.out"; nonprune "$W/d1.out" > "$D/left1.g6"
# PASS at d1 is final (a higher node limit cannot turn it into PRUNE): not retested in d2 (v1 retested it: t28 T2 c_0000, 7 of 10)
awk '{ for (i = 2; i <= NF; i++) if ($i ~ /^w[0-9].*=PASS/) { print $1; break } }' "$W/d1.out" | sort -u > "$D/pass1.g6"
# closed parents / next round, from d1's survivors, d2's tested deletions and d2's survivors so far. A deletion refutes when it
# is not among d1's survivors (PRUNE, or no rows) or was tested in d2 and is not among d2's survivors.
state() {   # MODE N KMAX, from d2 rounds 0..KMAX only: pick = the next N deletions; open = the parents not closed (N unused)
    local r rs=(); for r in "$D"/d2_r*; do [ -d "$r" ] && [ $((10#${r##*_r})) -le $3 ] && rs+=("$r"); done
    : > "$D/t2.g6"; : > "$D/d2_sofar.out"
    for r in "${rs[@]}"; do cat "$r"/c_*/in.g6 2> /dev/null; done | sort -u > "$D/t2.g6"
    for r in "${rs[@]}"; do cat "$r"/c_*/d.out 2> /dev/null; done > "$D/d2_sofar.out"; nonprune "$D/d2_sofar.out" > "$D/l2.g6"
    awk -v mode=$1 -v R=${2:-0} 'FILENAME == ARGV[1] { if (!(($1, $3) in pr)) { pr[$1, $3] = 1; np++; P[np] = $1; C[np] = $3 }; par[$1] = 1; next }
         FILENAME == ARGV[2] { l1[$1] = 1; next }  FILENAME == ARGV[3] { t2[$1] = 1; next }  FILENAME == ARGV[4] { l2[$1] = 1; next }
         FILENAME == ARGV[5] { p1[$1] = 1; next }
         END { for (i = 1; i <= np; i++) { c = C[i]; if (!(c in l1) || ((c in t2) && !(c in l2))) closed[P[i]] = 1 }
               if (mode == "open") { for (p in par) if (!(p in closed)) print p; exit }
               for (i = 1; i <= np; i++) { c = C[i]; if ((c in l1) && !(c in t2) && !(c in p1) && !(P[i] in closed)) n[c]++ }
               for (c in n) print n[c], c }' "$D/del.txt" "$D/left1.g6" "$D/t2.g6" "$D/l2.g6" "$D/pass1.g6" \
        | if [ $1 = pick ]; then sort -k1,1nr -k2,2 | awk -v n="$2" 'NR <= n { print $2 }'; else sort; fi   # no head: sort got SIGPIPE, pipefail failed the pick (q01, 2026-11-21)
}
k=0; nskip=0
while :; do
    R=$(printf '%s/d2_r%04d' "$D" $k)
    if [ ! -f "$R/list.ok" ]; then
        state pick "$DROUND" $((k - 1)) > "$D/next.g6" || { say "FAIL: round $k pick"; exit 1; }
        [ -s "$D/next.g6" ] || break
        rm -rf "$R"; mkdir -p "$R"; mv "$D/next.g6" "$R/list.g6"; split_into "$R" "$R/list.g6" "$DCHUNK2"; touch "$R/list.ok"
    fi
    run_chunks "$R" --dchunk "$ND2" || { say "FAIL: d2 round $k chunks not all done (rerun the same command to resume)"; echo "FAIL: d2" >&2; exit 1; }
    say "d2 round $k: tested $(wc -l < "$R/list.g6"); open graphs after it $(state open 0 $k | wc -l)"
    k=$((k + 1))
done
rm -f "$D/next.g6"
cat "$D"/d2_r*/c_*/d.out 2> /dev/null > "$W/d2.out"
state open 0 $((k - 1)) > "$W/left_d.g6"
n1=$(wc -l < "$D/left1.g6"); n2=$(wc -l < "$D/t2.g6")
say "d: d1 left $n1 of $(wc -l < "$D/d_all.g6") ($(wc -l < "$D/pass1.g6") PASS, final); d2 tested $n2 in $k rounds, $((n1 - n2)) skipped (PASS at d1, or every parent closed: early stop)"
cpu_of() { cat "$@" 2> /dev/null | awk '{t += $1 + $2} END {printf "%.1f", t}'; }
for s in a b c c2 d1 d2; do
    case $s in a|b|c|c2) cf=$(cpu_of "$W"/c_*/$s.cpu);; d1) cf=$(cpu_of "$D"/d1/c_*/d.cpu);; d2) cf=$(cpu_of "$D"/d2_r*/c_*/d.cpu);; esac
    say "step $s: tested $(wc -l < "$W/$s.out"); cpu $cf s; verdicts $(awk '{for (i = 2; i <= NF; i++) if ($i ~ /^w[0-9]/) print $i}' "$W/$s.out" | sort | uniq -c | tr '\n' ' ')"
done
say "ladder: $ngr open -> $(wc -l < "$W/left_d.g6") left (left_d.g6); PASS under step c's options: $(wc -l < "$W/pass_c.g6") (pass_c.g6; any > 0 ends the route; step a / b PASSes do not); cpu $(cpu_of "$W"/c_*/*.cpu "$D"/d1/c_*/d.cpu "$D"/d2_r*/c_*/d.cpu) s"
say done
