#!/bin/bash
# vwl_step.sh -- worker "binary" (2026-11-26, T29-V2 on the fleet): scripts/verify_window_log.sh on one batch of window-record
# lines, so a whole --window-log record (e.g. the t29 pass's ~181M lines) can be re-checked by coord.py / worker.py.
#
#   vwl_step.sh <k> <batch> <out_base> <verify_window_log.sh options...>
#
# Batch lines: window-record lines WITH the order field first ("<order> <g6> <kappa> <cases> <p|k|a>", the compact form of
# extend_range_k_i --window-log-compact with the order put back, or the long form). The options go to
# verify_window_log.sh unchanged (e.g. --order 29 --cases 14,16 --L 18 --node-limit 1e7 --triple --struct-root-fast
# --mu-cap 14 --omega 6 --alpha 5 --require-d --require-closed). k is ignored (worker.py's convention).
# Writes <out_base>.g6:
#   every "DISAGREE ..." line of the verifier, verbatim (with --require-d / --require-closed this includes the D lines whose
#   deletion line is not in the batch and the open end checks: scripts/vwl_central.sh sorts them out on the coordinator);
#   "VWLSUM lines=<n> checks=<c> disagree=<e> punk=<p> dok=<a> dunchk=<b> endseen14=.. endopen14=.. ..." (one per batch);
#   "DONE <n>".
# A batch is refused (exit 1, no DONE: worker.py reassigns it) when the verifier fails (rc other than 0 / 1), when its
# summary does not count exactly the batch's lines, when labelg / python3 / the deployed tools are missing, or when the
# batch's directory or / is short of space. Tools: glue_mac, pool_filter, verify_window_log.sh, window_log_expand.sh,
# g6_deletions.py from this script's directory; nauty's labelg from $LABELG_BIN, else labelg or nauty-labelg on PATH, else
# ~/nauty2_9_3/labelg, ~/nauty2_9_1/labelg or ~/Documents/erdos_82/nauty2_9_1/labelg (VWL_SKIP_PATH_LABELG=1, for the
# test only, skips PATH) (nauty is installed on the hosts, not shipped). Temp files beside the batch
# (worker.py's tmp/), never /tmp. Test: tests/test_vwl_step.sh.
set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
[[ $# -ge 3 ]] || { echo "usage: $0 <k> <batch> <out_base> <verify_window_log.sh options>" >&2; exit 2; }
in=$2 out=$3; shift 3
[[ "$out.g6" -ef "$in" ]] && { echo "vwl_step: output $out.g6 is the input file $in -- refusing" >&2; exit 2; }
for f in glue_mac pool_filter verify_window_log.sh window_log_expand.sh g6_deletions.py; do
    [[ -f "$DIR/$f" ]] || { echo "vwl_step: $DIR/$f missing" >&2; exit 1; }; done
command -v python3 > /dev/null || { echo "vwl_step: python3 not found" >&2; exit 1; }
LG=${LABELG_BIN:-}
if [[ -z "$LG" ]]; then
    onpath=(); [[ "${VWL_SKIP_PATH_LABELG:-0}" == 1 ]] || onpath=("$(command -v labelg 2>/dev/null)" "$(command -v nauty-labelg 2>/dev/null)")
    for c in "${onpath[@]}" "$HOME/nauty2_9_3/labelg" "$HOME/nauty2_9_1/labelg" "$HOME/Documents/erdos_82/nauty2_9_1/labelg"; do
        [[ -n "$c" && -x "$c" ]] && { LG=$c; break; }; done
fi
[[ -n "$LG" && -x "$LG" ]] || { echo "vwl_step: nauty labelg not found on $(hostname) (LABELG_BIN, PATH, ~/nauty2_9_3, ~/nauty2_9_1, ~/Documents/erdos_82/nauty2_9_1)" >&2; exit 1; }
tdir=$(cd "$(dirname "$in")" && pwd); MIN_FREE_MB=${MIN_FREE_MB:-1024}
for p in "$tdir" /; do
    free=$(df -Pm "$p" 2>/dev/null | awk 'NR==2 {print $4}')
    [[ -n "$free" && "$free" -ge "$MIN_FREE_MB" ]] || { echo "vwl_step: only ${free:-?} MB free on $p (need $MIN_FREE_MB) -- refusing" >&2; exit 1; }
done
tmp=$(mktemp -d "$tdir/vwl_step.XXXXXX") || exit 1
trap 'rm -rf "$tmp"' EXIT
trap 'exit 143' TERM INT HUP
awk 'NF' "$in" > "$tmp/in.log"
n=$(awk 'END {print NR}' "$tmp/in.log")
TMPDIR=$tmp LABELG_BIN=$LG PF_BIN=$DIR/pool_filter GM_BIN=$DIR/glue_mac \
    bash "$DIR/verify_window_log.sh" "$tmp/in.log" "$@" > "$tmp/v.out" 2> "$tmp/v.err"
rc=$?
[[ $rc -eq 0 || $rc -eq 1 ]] || { echo "vwl_step: verify_window_log.sh rc $rc: $(head -c 400 "$tmp/v.err")" >&2; exit 1; }
python3 -I - "$tmp/v.out" "$n" "$out.g6.part" <<'EOF' || exit 1
import re, sys
vout, n, outp = sys.argv[1], int(sys.argv[2]), sys.argv[3]
dis = []; s = {'punk': 0, 'dok': 0, 'dunchk': 0}; ends = []; ver = None
for l in open(vout):
    l = l.rstrip('\n')
    if l.startswith('DISAGREE '): dis.append(l); continue
    m = re.match(r'verified (\d+) lines, (\d+) case checks, (\d+) disagreements$', l)
    if m: ver = tuple(map(int, m.groups())); continue
    m = re.match(r'end check, case (\d+) at order \d+: (\d+) lines, (\d+) open$', l)
    if m: ends.append(f"endseen{m[1]}={m[2]} endopen{m[1]}={m[3]}"); continue
    m = re.match(r'P cases left UNKNOWN by pool_filter .*: (\d+)$', l)
    if m: s['punk'] = int(m[1]); continue
    m = re.match(r'D cases: (\d+) confirmed by a deletion.s line, (\d+) unchecked', l)
    if m: s['dok'], s['dunchk'] = int(m[1]), int(m[2]); continue
if ver is None: sys.exit(f"vwl_step: no 'verified' summary from verify_window_log.sh")
if ver[0] != n: sys.exit(f"vwl_step: verifier counted {ver[0]} lines, the batch has {n}")
if ver[2] != len(dis): sys.exit(f"vwl_step: verifier reports {ver[2]} disagreements, {len(dis)} DISAGREE lines")
with open(outp, 'w') as f:
    for l in dis: print(l, file=f)
    print(f"VWLSUM lines={ver[0]} checks={ver[1]} disagree={ver[2]} punk={s['punk']} dok={s['dok']} dunchk={s['dunchk']} " + ' '.join(ends), file=f)
    print(f"DONE {n}", file=f)
EOF
mv "$out.g6.part" "$out.g6"
