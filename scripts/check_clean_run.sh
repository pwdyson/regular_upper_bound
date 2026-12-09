#!/bin/bash
# check_clean_run.sh (2026-11-09) -- check that a list of graphs believed clean really is, and end with the figures a LEDGER
# row needs. Replaces the run.sh hand-copied for each of Delta 11, 12, 13; bin/check_clean itself is unchanged.
#
#   check_clean_run.sh --input FILE --out DIR --expect N --k K [--omega W] [--alpha A] [--expect-md5 M]
#                      [--threads T] [--bin PATH]
#
# --out DIR: new, or empty but for jobs.txt (a rerun takes a new DIR). Holds bin/check_clean (a copy, so a later rebuild cannot
# touch a running job), run_<ts>.log, cert_<ts>.txt, control.*, check_clean.err, and dirty.g6 if any graph is dirty.
# Threads: --threads, else DIR/jobs.txt (read at the start), else 2. Memory is capped at 4 GB (ulimit -v).
# Control first: the input's first graph (must be clean) and K_n (must be dirty). Then check_clean's clean output is
# compared with the input as a stream (constant memory, no copy kept): all clean <=> identical. If not, a second pass
# writes the input lines missing from the clean output, in order, to dirty.g6 (the input need not be sorted).
# Last lines of the log and of stdout: "RESULT: ..." (input, count, md5, clean, dirty, options, log and cert paths) and, when
# all are clean, "LEDGER: ..." (the text for a row's runs column).
# Exit: 0 all clean; 1 stopped (bad arguments, control or count mismatch, program failure); 3 some graph is dirty.
set -u
export LC_ALL=C
ARGV=("$@"); SELF=$(readlink -f "$0"); G=$(cd "$(dirname "$SELF")/.." && pwd)
die() { echo "check_clean_run.sh: $*" >&2; exit 1; }
IN=; OUT=; NW=; K=; O=; A=; MD5=; J=; B=$G/bin/check_clean
while [ $# -gt 0 ]; do
  case $1 in
    --input|--out|--expect|--k|--omega|--alpha|--expect-md5|--threads|--bin) [ $# -ge 2 ] || die "$1 needs a value" ;;&
    --input) IN=$2 ;; --out) OUT=$2 ;; --expect) NW=$2 ;; --k) K=$2 ;; --omega) O=$2 ;; --alpha) A=$2 ;;
    --expect-md5) MD5=$2 ;; --threads) J=$2 ;; --bin) B=$2 ;;
    *) die "unknown option $1" ;;
  esac; shift 2
done
posint() { [[ $2 =~ ^[1-9][0-9]*$ ]] || die "$1 must be a positive integer, got '$2'"; }
[ -n "$IN" ] && [ -n "$OUT" ] && [ -n "$NW" ] && [ -n "$K" ] || die "--input, --out, --expect and --k are required"
posint --expect "$NW"; posint --k "$K"
[ -z "$O" ] || posint --omega "$O"; [ -z "$A" ] || posint --alpha "$A"; [ -z "$J" ] || posint --threads "$J"
[ -z "$MD5" ] || [[ $MD5 =~ ^[0-9a-f]{32}$ ]] || die "--expect-md5 is not an md5: '$MD5'"
[ -s "$IN" ] && [ -f "$(readlink -f "$IN")" ] || die "no input file $IN"
[ -x "$B" ] || die "no binary $B"
IN=$(readlink -f "$IN")
if [ -e "$OUT" ]; then
  [ -d "$OUT" ] || die "--out $OUT is not a directory"
  [ -z "$(ls -A "$OUT" | grep -vx jobs.txt)" ] || die "--out $OUT is not empty (a rerun takes a new directory)"
fi
mkdir -p "$OUT/bin" || die "cannot create $OUT"
OUT=$(readlink -f "$OUT")
if [ -z "$J" ]; then
  J=2; if [ -e "$OUT/jobs.txt" ]; then J=$(tr -d ' \n' < "$OUT/jobs.txt"); posint jobs.txt "$J"; fi
fi
cd "$OUT" || die "cannot enter $OUT"
cp "$B" bin/check_clean || die "cannot copy $B"
B=$OUT/bin/check_clean
TS=$(date +%Y%m%d_%H%M%S); LOG=$OUT/run_$TS.log; CERT=$OUT/cert_$TS.txt
say() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }; cert() { echo "[$(date '+%F %T')] $*" >> "$CERT"; }
stop() { say "STOP: $*"; echo "check_clean_run.sh: STOP: $* (log $LOG)" >&2; exit 1; }
md5() { md5sum < "$1" | cut -c1-32; }; cnt() { awk 'END { print NR }' "$1"; }
commas() { echo "$1" | sed -E ':a; s/([0-9])([0-9]{3})($|,)/\1,\2\3/; ta'; }
rel() { case $1 in "$G"/*) echo "${1#"$G"/}" ;; *) echo "$1" ;; esac; }
field() { sed -nE "s/.*\b$1=([0-9]+).*/\1/p" "$2" | tail -1; }   # field NAME FILE: from check_clean's summary line
X=(--k "$K"); [ -z "$O" ] || X+=(--omega "$O"); [ -z "$A" ] || X+=(--alpha "$A"); X+=(--threads "$J")
ulimit -v 4000000
cmdline="cd $(printf '%q' "$PWD") && bash $(printf '%q' "$SELF")$(printf ' %q' "${ARGV[@]}")"
say "pid $$; command: $cmdline; threads $J"
cert "host $(hostname); git $(git -C "$G" rev-parse HEAD 2> /dev/null); check_clean_run.sh md5 $(md5 "$SELF"); bin/check_clean md5 $(md5 "$B")"
cert "command: $cmdline"
# control: the first input graph (clean) and K_n (every n-vertex set is regular, so dirty whenever n >= K)
first=$(head -1 "$IN"); c=${first:0:1}; n=$(( $(printf '%d' "'$c") - 63 ))
[ "$n" -ge 1 ] && [ "$n" -le 62 ] || stop "first input line is not a g6 graph of order 1-62"
[ "$n" -ge "$K" ] || stop "order $n is below --k $K: the K_n control cannot be dirty"
bits=$(( n * (n - 1) / 2 )); r=$(( bits % 6 )); kn=$(printf "\\$(printf '%03o' $(( n + 63 )))")$(printf '~%.0s' $(seq 1 $(( bits / 6 ))))
[ $r -eq 0 ] || kn+=$(printf "\\$(printf '%03o' $(( (((1 << r) - 1) << (6 - r)) + 63 )))")
printf '%s\n%s\n' "$first" "$kn" > control.g6
printf '%s\n' "$first" > control_expect.g6
nice "$B" control.g6 "${X[@]}" > control_clean.g6 2> control.err; rc=$?
if [ $rc -eq 0 ] && [ "$(field total control.err)" = 2 ] && [ "$(field clean control.err)" = 1 ] && cmp -s control_clean.g6 control_expect.g6; then ok=yes; else ok=NO; fi
say "control (first input graph + K_$n): rc $rc; $(grep 'total=' control.err | tail -1); passed: $ok"; cert "control: $(grep 'total=' control.err | tail -1); passed $ok"
[ $ok = yes ] || stop "control failed: the first input graph is dirty or the binary is wrong"
m=$(md5 "$IN"); lines=$(cnt "$IN")
say "start: $IN ($lines graphs, md5 $m)"; cert "input $IN lines $lines md5 $m; cmd: nice bin/check_clean <in> ${X[*]} | cmp -s - <in>"
[ "$lines" -eq "$NW" ] || stop "input has $lines lines, expected $NW"
[ -z "$MD5" ] || [ "$m" = "$MD5" ] || stop "input md5 $m, expected $MD5"
nice "$B" "$IN" "${X[@]}" 2> check_clean.err | cmp -s - "$IN"; r=("${PIPESTATUS[@]}")
if [ "${r[1]}" = 0 ]; then
  [ "${r[0]}" = 0 ] || stop "check_clean rc ${r[0]} (see check_clean.err)"
  tot=$(field total check_clean.err); cl=$(field clean check_clean.err); dirty=$(( ${tot:-0} - ${cl:-0} ))
  [ "${tot:-x}" = "$NW" ] && [ "${cl:-x}" = "$NW" ] || stop "check_clean's summary (total=${tot:-none} clean=${cl:-none}) disagrees with the $NW graphs"
  same=yes
else
  # cmp stopped at the first difference (check_clean then dies of SIGPIPE, 141): a full second pass gives the counts
  case ${r[0]} in 0|141) ;; *) stop "check_clean rc ${r[0]} (see check_clean.err)" ;; esac
  say "clean output differs from the input: second pass to list the dirty graphs"
  nice "$B" "$IN" "${X[@]}" > clean_pass2.g6 2> check_clean.err; rc=$?
  [ $rc -eq 0 ] || stop "check_clean (second pass) rc $rc (see check_clean.err)"
  awk 'FILENAME == ARGV[1] { if (!have) { have = ((getline c < ARGV[2]) > 0) } if (have && ($0 "") == (c "")) have = 0; else print; next }' "$IN" clean_pass2.g6 > dirty.g6
  r[0]=$rc; tot=$(field total check_clean.err); cl=$(field clean check_clean.err); dirty=$(( ${tot:-0} - ${cl:-0} )); same=NO
  nc=$(cnt clean_pass2.g6); nd=$(cnt dirty.g6); rm -f clean_pass2.g6
  [ "${tot:-x}" = "$NW" ] && [ "$nc" = "${cl:-x}" ] && [ "$nd" = "$dirty" ] || stop "second pass inconsistent: total=${tot:-none} clean=${cl:-none}, clean lines $nc, dirty lines $nd"
  say "dirty (in the input, not clean): $nd -> dirty.g6"; cert "dirty.g6 lines $nd md5 $(md5 dirty.g6)"
fi
sum=$(grep 'total=' check_clean.err | tail -1)
say "check_clean rc=${r[0]}: $sum; clean output identical to the input: $same"
cert "check_clean rc ${r[0]}; $sum; identical to the input: $same"
if [ -n "$O" ] && [ -n "$A" ] && [ "$K" = 6 ]; then label="($O,$A)"; else label="(--k $K${O:+ --omega $O}${A:+ --alpha $A})"; fi
RES="input $(rel "$IN"); $(commas "$NW") graphs; md5 $m; clean $(commas "$cl"); dirty $(commas "$dirty"); options --k $K${O:+ --omega $O}${A:+ --alpha $A}; log $(rel "$LOG"); cert $(rel "$CERT")"
say "RESULT: $RES"; echo "RESULT: $RES"
if [ "$dirty" -eq 0 ] && [ $same = yes ]; then
  L="check_clean $label of all: $(commas "$cl") clean, 0 dirty, clean output identical to the input ($(rel "$LOG")); md5 $m"
  say "LEDGER: $L"; echo "LEDGER: $L"; say "done"; exit 0
fi
say "done: NOT all clean"; exit 3
