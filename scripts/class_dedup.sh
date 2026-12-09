#!/bin/bash
# class_dedup.sh (2026-11-09) -- a degree class's glue completions -> its distinct witnesses, with the checks every class needs.
# Replaces the run.sh hand-copied for Delta 11, 12, 13 and delta 5.
#
#   class_dedup.sh --input COMPLETIONS.g6 --out DIR --known LIST.g6 --expect-lines N --min-degree R --max-degree R
#                  [--complement] [--run-g6 RUN.g6] [--controls 'GLOB'] [--jobs J] [--min-free-gb G]
#
# R: as pickg: V, L:H, L: or :H. Delta 5 (minimum 5, maximum <= 10): --min-degree 5 --max-degree :10. Delta 11: --min-degree 2:
# --max-degree 11. --complement: the completions are in the complement frame (a mirrored split: Delta 11-13).
# --out DIR: new or empty. --known: LC_ALL=C sorted, canonical with this labelg (checked on its first 1,000 lines, since "not in
# the list" means nothing across different canonical forms). --run-g6: the fleet's run.g6, whose "C <g6>" lines must equal the
# input. --controls: order-matching g6 files (quote the glob; *complete.g6 and *all_known* are skipped) whose graphs in the class
# must all be found. --jobs: parallel labelg | sort streams (default 2).
# Checks: line count; every result in the class; every class member of the known list and of the controls found. Exit 0 and
# done.ok only if all pass; else 1.
# Output in DIR: wit.g6 (the whole class list), new.g6 (not in the known list), known.g6, controls.g6, run_<ts>.log, cert_<ts>.txt,
# done.ok = "<wit lines> <wit md5> <new lines> <new md5>". The (6,6) N = 20 / 21 extension takes wit.g6, the (5,6) N = 19 check new.g6
# (plans/N18.md d2-6). check_clean: scripts/check_clean_run.sh on wit.g6. A rerun takes a new DIR.
set -u -o pipefail
export LC_ALL=C
ARGV=("$@"); SELF=$(readlink -f "$0"); G=$(cd "$(dirname "$SELF")/.." && pwd); NB=/usr/bin
die() { echo "class_dedup.sh: $*" >&2; exit 1; }
IN=; OUT=; K=; NEXP=; DMIN=; DMAX=; COMPL=0; RG=; CTL=; J=2; FREE=15
while [ $# -gt 0 ]; do
  case $1 in
    --complement) COMPL=1; shift; continue ;;
    --input|--out|--known|--expect-lines|--min-degree|--max-degree|--run-g6|--controls|--jobs|--min-free-gb) [ $# -ge 2 ] || die "$1 needs a value" ;;&
    --input) IN=$2 ;; --out) OUT=$2 ;; --known) K=$2 ;; --expect-lines) NEXP=$2 ;; --min-degree) DMIN=$2 ;; --max-degree) DMAX=$2 ;;
    --run-g6) RG=$2 ;; --controls) CTL=$2 ;; --jobs) J=$2 ;; --min-free-gb) FREE=$2 ;;
    *) die "unknown option $1" ;;
  esac; shift 2
done
[ -n "$IN" ] && [ -n "$OUT" ] && [ -n "$K" ] && [ -n "$NEXP" ] && [ -n "$DMIN" ] && [ -n "$DMAX" ] || die "--input, --out, --known, --expect-lines, --min-degree and --max-degree are required"
[[ $NEXP =~ ^[1-9][0-9]*$ ]] || die "--expect-lines must be a positive integer, got '$NEXP'"
[[ $J =~ ^[1-9][0-9]*$ ]] || die "--jobs must be a positive integer, got '$J'"
[[ $FREE =~ ^[0-9]+$ ]] || die "--min-free-gb must be an integer, got '$FREE'"
range='^([0-9]+|[0-9]+:[0-9]+|[0-9]+:|:[0-9]+)$'
[[ $DMIN =~ $range ]] || die "--min-degree: not a degree range: '$DMIN'"
[[ $DMAX =~ $range ]] || die "--max-degree: not a degree range: '$DMAX'"
[ -s "$IN" ] || die "no input file $IN"
[ -s "$K" ] || die "no known list $K"
[ -z "$RG" ] || [ -s "$RG" ] || die "no run.g6 $RG"
for f in nauty-labelg nauty-complg nauty-pickg nauty-countg; do [ -x $NB/$f ] || die "no $NB/$f"; done
if [ -e "$OUT" ]; then [ -d "$OUT" ] && [ -z "$(ls -A "$OUT")" ] || die "--out $OUT exists and is not an empty directory (a rerun takes a new one)"; fi
IN=$(readlink -f "$IN"); K=$(readlink -f "$K"); [ -z "$RG" ] || RG=$(readlink -f "$RG")
mkdir -p "$OUT" || die "cannot create $OUT"
OUT=$(readlink -f "$OUT"); cd "$OUT" || die "cannot enter $OUT"
ulimit -v 4000000
TS=$(date +%Y%m%d_%H%M%S); LOG=$OUT/run_$TS.log; CERT=$OUT/cert_$TS.txt
say() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }; cert() { echo "[$(date '+%F %T')] $*" >> "$CERT"; }
stop() { say "STOP: $*"; echo "class_dedup.sh: STOP: $* (log $LOG)" >&2; exit 1; }
cnt() { awk 'END { print NR }' "$1"; }; md5() { md5sum < "$1" | cut -c1-32; }
rel() { case $1 in "$G"/*) echo "${1#"$G"/}" ;; *) echo "$1" ;; esac; }
frame() { if [ $COMPL = 1 ]; then $NB/nauty-complg -q; else cat; fi; }
cmdline="cd $(printf '%q' "$PWD") && bash $(printf '%q' "$SELF")$(printf ' %q' "${ARGV[@]}")"
say "pid $$; command: $cmdline"
cert "host $(hostname); git $(git -C "$G" rev-parse HEAD 2> /dev/null); class_dedup.sh md5 $(md5 "$SELF"); labelg md5 $(md5 $NB/nauty-labelg); complg md5 $(md5 $NB/nauty-complg); pickg md5 $(md5 $NB/nauty-pickg)"
cert "command: $cmdline"
a=$(df -BG --output=avail . | tail -1 | tr -dc 0-9); [ "$a" -ge "$FREE" ] || stop "only ${a} GB free here, need $FREE"
n=$(cnt "$IN"); [ "$n" -eq "$NEXP" ] || stop "input has $n lines, expected $NEXP"
if [ -n "$RG" ]; then
  awk '$1 == "C"' "$RG" | cut -d' ' -f2 | cmp -s - "$IN" || stop "input differs from the C lines of $RG"
  say "input: $n lines, identical to the C lines of $(rel "$RG")"
else say "input: $n lines"; fi
head -n 1000 "$K" > known_head.g6; sort -S 100M known_head.g6 > known_head.sorted
$NB/nauty-labelg -q < known_head.g6 2> /dev/null | sort -S 100M | cmp -s - known_head.sorted || stop "the known list's first lines are not canonical under $NB/nauty-labelg"
rm -f known_head.g6 known_head.sorted
cert "input $IN md5 $(md5 "$IN") lines $n; known list $K md5 $(md5 "$K") lines $(cnt "$K")${RG:+; run.g6 $RG md5 $(md5 "$RG")}"
cert "cmd: split -n l/i/$J <input> | $([ $COMPL = 1 ] && echo 'nauty-complg -q | ')nauty-labelg -q | sort -u -S 1G (i = 1..$J); sort -m -u"
for i in $(seq 1 "$J"); do
  ( split -n l/$i/$J "$IN" | frame | $NB/nauty-labelg -q 2> /dev/null | awk -v f="w_$i.n" '{ print } END { print NR > f }' | nice -n 19 ionice -c3 sort -u -S 1G -T . > "w_$i.g6"
    echo "${PIPESTATUS[*]}" > "w_$i.rc" ) &
done; wait
for i in $(seq 1 "$J"); do [ "$(cat "w_$i.rc")" = "0 0 0 0 0" ] || stop "stream $i failed: rc $(cat "w_$i.rc")"; done
t=$(cat w_*.n | awk '{ s += $1 } END { print s + 0 }'); [ "$t" -eq "$n" ] || stop "labelg returned $t graphs for $n input lines"
nice -n 19 ionice -c3 sort -m -u -S 1G -T . w_*.g6 > wit.g6 || stop "merge failed"
rm -f w_*.g6 w_*.n w_*.rc
nw=$(cnt wit.g6); say "distinct witnesses: $nw -> wit.g6 (md5 $(md5 wit.g6))"
dg=$($NB/nauty-countg -q --ndD < wit.g6 2>&1 | grep -v altogether | tr -s ' ' | tr '\n' ';'); say "countg (n, minimum degree, maximum degree):$dg"
pick() { $NB/nauty-pickg -q -d"$DMIN" -D"$DMAX" 2> /dev/null; }
ng=$(pick < wit.g6 | awk 'END { print NR }'); nbad=$((nw - ng)); say "outside the class (minimum $DMIN, maximum $DMAX): $nbad"
: > controls.g6
if [ -n "$CTL" ]; then
  # shellcheck disable=SC2086 -- the glob is meant to expand
  for f in $CTL; do case $f in *complete.g6|*all_known*) ;; *) [ -e "$f" ] && cut -d' ' -f1 "$f" ;; esac; done | pick | $NB/nauty-labelg -q 2> /dev/null | sort -u -S 1G -T . > controls.g6
fi
nc=$(cnt controls.g6); ncm=$(comm -23 controls.g6 wit.g6 | awk 'END { print NR }'); say "controls (minimum $DMIN, maximum $DMAX): $nc; missing from wit.g6: $ncm"
pick < "$K" | sort -S 1G -T . > known.g6 || stop "pickg of the known list failed"
nk=$(cnt known.g6); nkm=$(comm -23 known.g6 wit.g6 | awk 'END { print NR }'); say "known in the class: $nk; missing from wit.g6: $nkm"
comm --check-order -23 wit.g6 "$K" > new.g6 2> comm.err || stop "the known list is not sorted (comm: $(head -1 comm.err))"
rm -f comm.err
nn=$(cnt new.g6); say "new (not in the known list): $nn -> new.g6 (md5 $(md5 new.g6))"
cert "wit.g6 md5 $(md5 wit.g6) lines $nw; degrees$dg; outside the class $nbad; controls $nc (md5 $(md5 controls.g6)), missing $ncm; known $nk (md5 $(md5 known.g6)), missing $nkm; new.g6 md5 $(md5 new.g6) lines $nn"
RES="wit $(rel "$OUT")/wit.g6 ($nw, md5 $(md5 wit.g6)); new $nn (md5 $(md5 new.g6)); known in the class $nk; controls $nc; outside the class $nbad; missing known $nkm, controls $ncm; log $(rel "$LOG"); cert $(rel "$CERT")"
say "RESULT: $RES"; echo "RESULT: $RES"
if [ "$nbad" -eq 0 ] && [ "$ncm" -eq 0 ] && [ "$nkm" -eq 0 ] && [ "$nw" -eq $((nk + nn)) ]; then
  echo "$nw $(md5 wit.g6) $nn $(md5 new.g6)" > done.ok; cert "PASS"; say "PASS: done.ok: $(cat done.ok)"; say "done"; exit 0
fi
cert "FAIL"; say "FAIL: a check failed (see above)"; say "done"; exit 1
