#!/bin/bash
# vbv_checks.sh (2026-11-19; the user: "package it ... Can this run on one core?") -- the Fable T3 checks (runs/fable_verif_audit_
# 20261115_155704/report.txt 3.4; plans/verifications.md "Fable T3 order" step 4) of vertex-by-vertex searches whose level files
# are stored, so that the large level files can then be removed. One core: every step is one process at a time.
# A search dir S holds lev<k>.g6 (or lev<k>.g6.zst), level 12 = the root u (vertex 0) + co-B, coB.g6, and each level k = the
# graphs of order k rooted at a vertex of degree 11 whose neighbourhood is isomorphic to co-B (rootfilter), labelg -fa (root fixed),
# sorted. A complete search makes level k = every such rooted clean graph of order k (under --max-deg / --max-nondeg caps from
# level CAPSFROM on), which the checks test:
#   M   manifest: lines and md5 of every level file; sortedness of every file used as a lookup; whether this host's labelg gives
#       the stored canonical forms (first 1,000 lines relabelled; if not, a lookup file is relabelled here before use).
#   V3  deletion closure: every one-co-A-vertex deletion (vbvdel del) of a level-k graph, labelg -fa, is in level k-1. For every k
#       above the peak level, and below it when the deletions number <= DEL_MAX. Catches a level that lost graphs.
#   V5  sampled re-run (V5-light): SAMPLE graphs of level k-1 (evenly spaced) extended by the search's hybrid binary (HYB, the
#       search's options) and by plain rangeki (PLAIN: no --forbid-adj, no prefix reuse), both through rootfilter + labelg -fa:
#       hybrid's set within plain's, plain's within level k. For every k with a non-empty level k-1.
#   V2  converse witness check: every known eq6_5_6 witness (WIT: the order-21..26 lists), complemented, rooted at each vertex whose
#       neighbourhood is isomorphic to co-B: in level n if stored; none at all for n at or above an EMPTY level.
# Usage: vbv_checks.sh OUTDIR S[:CAPSFROM] ...      (CAPSFROM 0 = no caps; caps = --max-deg 16 --max-nondeg 15)
# Env (all required unless a default is given): LABELG, COMPLG (nauty filters), RF (the searches' rootfilter), HYB (their hybrid
#   rangeki), PLAIN (plain rangeki), VBVDEL (src/vbvdel.c built), WIT (dir of witness g6 files), ZSTD (zstd, for .zst levels; default
#   zstd), DEL_MAX (300000000), SAMPLE (1000), SORTMEM (512M), RELABEL_MAX (200000000). Exit 0 if every check passed.
# Portable: bash 3.2 and BSD tools (macOS); nice it from the caller.
set -u -o pipefail; export LC_ALL=C
OUT=${1:?usage: vbv_checks.sh OUTDIR S[:CAPSFROM] ...}; shift
[ $# -ge 1 ] || { echo "usage: vbv_checks.sh OUTDIR S[:CAPSFROM] ..." >&2; exit 2; }
DEL_MAX=${DEL_MAX:-300000000}; SAMPLE=${SAMPLE:-1000}; SORTMEM=${SORTMEM:-512M}; RELABEL_MAX=${RELABEL_MAX:-200000000}; ZSTD=${ZSTD:-zstd}
CAPS="--max-deg 16 --max-nondeg 15"
mkdir -p "$OUT/tmp" || exit 2; OUT=$(cd "$OUT" && pwd); TMP=$OUT/tmp
LOG=$OUT/vbv_checks_$(date +%Y%m%d_%H%M%S).log
say() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" >> "$LOG"; }
md5f() { if command -v md5sum > /dev/null; then md5sum | cut -c1-32; else md5 -q; fi; }
for v in LABELG COMPLG RF HYB PLAIN VBVDEL WIT; do eval "x=\${$v:-}"; [ -n "$x" ] && [ -e "$x" ] || { say "FAIL: $v not set or missing (${x:-unset})"; echo "FAIL: $v" >&2; exit 2; }; done
say "command: cd $PWD && $0 $OUT $*; host $(hostname); DEL_MAX $DEL_MAX SAMPLE $SAMPLE"
for v in LABELG COMPLG RF HYB PLAIN VBVDEL; do eval "x=\$$v"; say "binary $v $x md5 $(md5f < "$x")"; done
say "witnesses: $(cat "$WIT"/*.g6 | wc -l | tr -d ' ') graphs in $(ls "$WIT"/*.g6 | wc -l | tr -d ' ') files, md5 $(cat "$WIT"/*.g6 | md5f)"
NFAIL=0
fail() { NFAIL=$((NFAIL + 1)); say "FAIL $*"; }
cnt() { wc -l | tr -d ' '; }   # wc, not awk: BSD awk (macOS) is far slower on big levels
lsort() { sort -u -S "$SORTMEM" -T "$TMP"; }

for arg in "$@"; do
  S=${arg%%:*}; CF=0; case "$arg" in *:*) CF=${arg#*:} ;; esac
  name=$(basename "$S"); W=$OUT/$name; mkdir -p "$W"
  # per-search state: no level variable or cached level of the previous search may leak in (the macOS host's search b4 has no lev12; ctl's did)
  for k in $(seq 12 40); do unset N$k F$k Z$k L$k; done; rm -f "$TMP"/lev*.g6 "$TMP"/rel*.g6
  [ -s "$S/coB.g6" ] || { fail "$name: no coB.g6"; continue; }
  # levels present
  LV=""; for f in "$S"/lev*.g6 "$S"/lev*.g6.zst; do [ -e "$f" ] || continue; k=$(basename "$f" | sed 's/^lev\([0-9]*\)\.g6.*/\1/'); LV="$LV $k"; done
  LV=$(echo $LV | tr ' ' '\n' | sort -n | uniq | tr '\n' ' ')
  [ -n "$LV" ] || { fail "$name: no level files"; continue; }
  # M: manifest (lines, md5, sorted, labelling)
  : > "$W/manifest.txt"; peak=0; peakn=-1; last=0; lastn=0
  for k in $LV; do
    f="$S/lev$k.g6"; z=0; [ -e "$f" ] || { f="$S/lev$k.g6.zst"; z=1; }
    eval "F$k=\$f; Z$k=\$z"
    if [ $z = 1 ]; then n=$("$ZSTD" -dc "$f" | cnt); m=$("$ZSTD" -dc "$f" | md5f); else n=$(cnt < "$f"); m=$(md5f < "$f"); fi
    lab=same; if [ "$n" -gt 0 ]; then
      if [ $z = 1 ]; then "$ZSTD" -dc "$f" | head -1000 > "$TMP/h.g6"; else head -1000 "$f" > "$TMP/h.g6"; fi
      "$LABELG" -q -fa < "$TMP/h.g6" 2> /dev/null | cmp -s - "$TMP/h.g6" || lab=differs
    fi
    eval "N$k=\$n; L$k=\$lab"
    echo "lev$k lines $n md5 $m labelling $lab $(basename "$f")" >> "$W/manifest.txt"
    [ "$n" -gt "$peakn" ] && { peak=$k; peakn=$n; }; last=$k; lastn=$n
  done
  empty=0; [ "$lastn" -eq 0 ] && empty=$last
  say "$name: levels $LV; peak $peak ($peakn); last $last ($lastn lines)$( [ $empty -gt 0 ] && echo ", EMPTY at $empty"); caps from ${CF:-0}; manifest $W/manifest.txt"
  rd() { eval "local f=\$F$1 z=\$Z$1"; if [ "$z" = 1 ]; then "$ZSTD" -dc "$f"; else cat "$f"; fi; }
  # look(k): a sorted lookup file of level k in this host's labelling (the stored file, or a relabelled copy); "" if too large
  look() { local k=$1; eval "local lab=\$L$1 n=\$N$1 z=\$Z$1 f=\$F$1"
    if [ "$lab" = same ]; then
      if [ ! -e "$W/sorted$k.ok" ]; then rd "$k" | sort -c 2> /dev/null && touch "$W/sorted$k.ok" || { echo "UNSORTED"; return; }; fi
      if [ "$z" = 1 ]; then [ -e "$TMP/lev$k.g6" ] || "$ZSTD" -dc "$f" > "$TMP/lev$k.g6"; echo "$TMP/lev$k.g6"; else echo "$f"; fi
    elif [ "$n" -le "$RELABEL_MAX" ]; then [ -e "$TMP/rel$k.g6" ] || rd "$k" | "$LABELG" -q -fa 2> /dev/null | lsort > "$TMP/rel$k.g6"; echo "$TMP/rel$k.g6"
    else echo ""; fi; }
  # V3
  for k in $LV; do
    p=$((k - 1)); eval "np=\${N$p:-x}"; eval "nk=\$N$k"
    [ "$np" != x ] && [ "$k" -ge 13 ] && [ "$nk" -gt 0 ] || continue
    nd=$((nk * (k - 12)))
    if [ "$k" -le "$peak" ] && [ "$nd" -gt "$DEL_MAX" ]; then say "$name V3 k=$k: skipped ($nd deletions > DEL_MAX, at or below the peak)"; continue; fi
    lk=$(look $p); [ "$lk" = UNSORTED ] && { fail "$name V3 k=$k: lev$p not sorted"; continue; }
    [ -n "$lk" ] || { say "$name V3 k=$k: skipped (lev$p needs relabelling, over RELABEL_MAX)"; continue; }
    t0=$(date +%s)
    rd "$k" | "$VBVDEL" del | "$LABELG" -q -fa 2> /dev/null | lsort > "$TMP/del.g6"; s="${PIPESTATUS[*]}"
    [ "$s" = "0 0 0 0" ] || { fail "$name V3 k=$k: pipeline status $s"; continue; }
    comm -23 "$TMP/del.g6" "$lk" > "$W/v3_missing_$k.g6"; miss=$(cnt < "$W/v3_missing_$k.g6")
    msg="$name V3 k=$k: $nd deletions of $nk graphs, $(cnt < "$TMP/del.g6") distinct, not in lev$p: $miss; $(( $(date +%s) - t0 )) s"
    [ "$miss" -eq 0 ] && say "PASS $msg" || fail "$msg (first in v3_missing_$k.g6)"
    rm -f "$TMP/del.g6"
  done
  # V5
  for k in $LV; do
    p=$((k - 1)); eval "np=\${N$p:-x}"; [ "$np" != x ] && [ "$np" -gt 0 ] || continue
    st=$(( (np + SAMPLE - 1) / SAMPLE )); rd "$p" | awk -v s=$st 'NR % s == 1' > "$TMP/samp.g6"; ns=$(cnt < "$TMP/samp.g6")
    c=""; [ "$CF" -gt 0 ] && [ "$k" -ge "$CF" ] && c=$CAPS
    E="--to $k --save-from $k --omega 6 --alpha 5 --max-k 6 --skip-base-check --skip-canonical-parent --threads 1 $c"
    ok=1
    "$HYB" 6 "$TMP/samp.g6" "$TMP/h" $E --forbid-adj 0 --prefix-reuse --direct-ratio 128 > /dev/null 2> "$TMP/h.err" || ok=0
    "$PLAIN" 6 "$TMP/samp.g6" "$TMP/p" $E > /dev/null 2> "$TMP/p.err" || ok=0
    dh=$(awk '$1 == "DONE" {print $2}' "$TMP/h.g6" | tail -1); dp=$(awk '$1 == "DONE" {print $2}' "$TMP/p.g6" | tail -1)
    [ $ok = 1 ] && [ "${dh:-x}" = "$ns" ] && [ "${dp:-x}" = "$ns" ] || { fail "$name V5 k=$k: an extension run failed (DONE ${dh:-none} / ${dp:-none} of $ns)"; continue; }
    for x in h p; do awk -v k=$k '$1 == k {print $2}' "$TMP/$x.g6" | "$RF" 11 "$S/coB.g6" 2> /dev/null | "$LABELG" -q -fa 2> /dev/null | lsort > "$TMP/$x.s"; done
    eval "nk=\$N$k"; if [ "$nk" -gt 0 ]; then lk=$(look $k); else lk=/dev/null; fi
    [ "$lk" = UNSORTED ] && { fail "$name V5 k=$k: lev$k not sorted"; continue; }
    [ -n "$lk" ] || { say "$name V5 k=$k: hybrid within plain checked only (lev$k over RELABEL_MAX)"; lk=""; }
    hp=$(comm -23 "$TMP/h.s" "$TMP/p.s" | cnt); pl=0; [ -n "$lk" ] && pl=$(comm -23 "$TMP/p.s" "$lk" | cnt)
    msg="$name V5 k=$k: $ns of lev$p ($np) extended$( [ -n "$c" ] && echo ' (caps)'): hybrid $(cnt < "$TMP/h.s"), plain $(cnt < "$TMP/p.s") rooted classes; hybrid not in plain $hp; plain not in lev$k $pl"
    [ "$hp" -eq 0 ] && [ "$pl" -eq 0 ] && say "PASS $msg" || { fail "$msg"; comm -23 "$TMP/p.s" "${lk:-/dev/null}" > "$W/v5_missing_$k.g6"; }
  done
  # V2
  cat "$WIT"/*.g6 | awk '{print $1}' | "$COMPLG" -q 2> /dev/null | "$RF" 11 "$S/coB.g6" 2> /dev/null | "$LABELG" -q -fa 2> /dev/null | lsort > "$W/wit_rooted.g6"
  say "$name V2: $(cnt < "$W/wit_rooted.g6") rooted known witnesses (complemented, a degree-11 vertex with neighbourhood co-B)"
  ORD='BEGIN { for (i = 63; i < 126; i++) o[sprintf("%c", i)] = i - 63 }'
  for n in $(awk "$ORD"' { print o[substr($1, 1, 1)] }' "$W/wit_rooted.g6" | sort -nu); do
    awk -v n=$n "$ORD"' o[substr($1, 1, 1)] == n' "$W/wit_rooted.g6" > "$TMP/w.g6"
    if [ "$CF" -gt 0 ] && [ "$n" -ge "$CF" ]; then "$VBVDEL" caps 16 15 < "$TMP/w.g6" > "$TMP/w2.g6"; mv "$TMP/w2.g6" "$TMP/w.g6"; fi
    nw=$(cnt < "$TMP/w.g6"); [ "$nw" -gt 0 ] || continue
    eval "nn=\${N$n:-x}"
    if [ "$nn" != x ]; then
      if [ "$nn" -gt 0 ]; then lk=$(look $n); else lk=/dev/null; fi
      [ "$lk" = UNSORTED ] && { fail "$name V2 n=$n: lev$n not sorted"; continue; }
      [ -n "$lk" ] || { say "$name V2 n=$n: skipped (lev$n over RELABEL_MAX)"; continue; }
      miss=$(comm -23 "$TMP/w.g6" "$lk" | cnt); msg="$name V2 n=$n: $nw rooted witnesses, not in lev$n: $miss"
      [ "$miss" -eq 0 ] && say "PASS $msg" || fail "$msg"
    elif [ "$empty" -gt 0 ] && [ "$n" -gt "$empty" ]; then fail "$name V2 n=$n: $nw rooted witnesses above the EMPTY level $empty"
    else say "$name V2 n=$n: $nw rooted witnesses, lev$n not stored here (not checked)"; fi
  done
  rm -f "$TMP"/lev*.g6 "$TMP"/rel*.g6 "$TMP"/samp.g6 "$TMP"/[hp].* "$TMP"/w*.g6 "$TMP"/h.g6
done
say "done: $NFAIL FAIL lines"
[ "$NFAIL" -eq 0 ]
