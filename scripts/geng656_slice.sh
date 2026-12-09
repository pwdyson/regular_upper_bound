#!/bin/bash
# geng656_slice.sh (2026-11-23, the user: "write the fleet launcher for the ge6_5_6 order-13 count") -- a worker "binary" for
# coord.py / worker.py that counts geng slices with the ge6_5_6 PRUNE hook (geng656, built from nauty's geng.c + prune656.c;
# runs/ge656_n13_count_slice_20261106_021013). worker.py calls it as: geng656_slice.sh K IN_PATH OUT_BASE [extra args...].
#   IN_PATH: one slice token per line, "S" + the residue's decimal digits written as letters a-j (0 -> a, ..., 9 -> j), e.g.
#            residue 1203 -> "Sbcad" (g6-safe: no digits in an input line, coord.py's batches.log relies on that).
#   extra args: --g656-order N (default 13) and --g656-mod M (default 4000) are used; all others (--omega etc. that the
#            fleet launcher adds) are ignored.
#   OUT_BASE.g6: per slice "<1000 + order> <token> <residue> <count> <geng seconds>" (a record line: coord.py files sizes
#            >= 1000 as size_<1000 + order>.wlog, e.g. size_1013.wlog), then "COUNT <order> <sum of the batch's counts>" (summed by coord.py into size_counts.json) and
#            "DONE <slices>".
# geng656 is looked up next to this script. Any failure (missing geng656, bad token, geng error, no ">Z" summary) kills this
# script with SIGKILL, so worker.py reports "binary killed by signal" and the coordinator reassigns the batch -- a failed slice
# is never reported as a count. Test: tests/test_geng656_slice.sh.
set -u -o pipefail; export LC_ALL=C
die() { echo "geng656_slice: $*" >&2; kill -KILL $$; }
[ $# -ge 3 ] || die "usage: geng656_slice.sh K IN_PATH OUT_BASE [extra...]"
IN=$2; OUT=$3.g6; shift 3
ORDER=13; MOD=4000
while [ $# -gt 0 ]; do
    case $1 in
        --g656-order) ORDER=${2:-}; shift 2 ;;
        --g656-mod) MOD=${2:-}; shift 2 ;;
        *) shift ;;
    esac
done
[[ $ORDER =~ ^[0-9]+$ && $MOD =~ ^[0-9]+$ && $MOD -ge 1 ]] || die "bad --g656-order / --g656-mod"
GENG=$(cd "$(dirname "$0")" && pwd)/geng656
[ -x "$GENG" ] || die "no $GENG"
[ -r "$IN" ] || die "cannot read $IN"
: > "$OUT" || die "cannot write $OUT"
tot=0; n=0
while IFS= read -r tok || [ -n "$tok" ]; do
    [ -z "$tok" ] && continue
    [[ $tok =~ ^S[a-j]+$ ]] || die "bad token '$tok'"
    r=$(printf '%s' "${tok#S}" | tr 'a-j' '0-9'); r=$((10#$r))
    [ "$r" -lt "$MOD" ] || die "residue $r >= mod $MOD"
    z=$("$GENG" -u "$ORDER" "$r/$MOD" 2>&1 > /dev/null) || die "geng656 failed on $tok: $z"
    line=$(printf '%s\n' "$z" | awk '$1 == ">Z" && $3 == "graphs" && $4 == "generated"')
    [ -n "$line" ] || die "no >Z summary for $tok: $z"
    c=$(printf '%s\n' "$line" | awk '{print $2}'); s=$(printf '%s\n' "$line" | awk '{print $6}')
    [[ $c =~ ^[0-9]+$ ]] || die "bad count for $tok: $line"
    echo "$((1000 + ORDER)) $tok $r $c $s" >> "$OUT"
    tot=$((tot + c)); n=$((n + 1))
done < "$IN"
echo "COUNT $ORDER $tot" >> "$OUT"
echo "DONE $n" >> "$OUT"
exit 0
