#!/bin/bash
# Regression tests for --kappa-cap / --kappa-cap-at of gluing/src/extend_range_k_i.c (kappa_core.h KC_CAP, 2026-10-14):
# kappa's clique search stops at weight C; below C kappa is exact, at or above it is written as the lower bound
# "kappa=K+" (C <= K <= exact). The graphs written must be unchanged. Four order-10 ge6_5_5 seeds, the N = 18 profile
# options one order shorter (--omega 5 --alpha 5 --to 13, thresholds 11:6,12:5,13:4, pruning from 11).
# References: the same source without a cap, and the committed (HEAD) source, built in the test dir.
# SRCDIR=<dir with extend_range_k_i.c and kappa_core.h> tests another copy (mutants). About 1.5 minutes on a 2020s desktop core.
set -e
cd "$(dirname "$0")"
export LC_ALL=C
PASS=0; FAIL=0
check() { local desc="$1" expected="$2" actual="$3"
    if [ "$actual" = "$expected" ]; then echo "PASS: $desc"; PASS=$((PASS+1)); else echo "FAIL: $desc (expected '$expected', got '$actual')"; FAIL=$((FAIL+1)); fi; }
NT=${NAUTY_TLS:-$HOME/builds_nauty2_9_3/skylake_threads}   # a nauty build configured --enable-tls (OpenMP)
T=$(mktemp -d "${TMPDIR:-/tmp}/rk_kappa_cap_test_XXXXXX"); [ -n "${KEEP:-}" ] || trap 'rm -rf $T' EXIT; echo "test dir $T"
SRCDIR=${SRCDIR:-../src}
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -o $T/rk $SRCDIR/extend_range_k_i.c -I$SRCDIR -I$NT $NT/nauty.a -lm
mkdir -p $T/old; cp ../src/*.h $T/old/
# the repo: run_tests.sh's snapshot is not a git repo, but its bin/ is a symlink into the real tree (2026-11-12)
REPO=$(cd "$(readlink -f ../bin)/.." && pwd)
if git -C "$REPO" rev-parse HEAD > /dev/null 2>&1; then
  for f in extend_range_k_i.c kappa_core.h window_core.h; do git -C "$REPO" show HEAD:gluing/src/$f > $T/old/$f; done
else   # (2026-12-07) the code release has no git history: the "HEAD" comparisons compare this source with itself
  echo "INFO: no git repository: the HEAD-source comparisons use this source"; cp $SRCDIR/extend_range_k_i.c $SRCDIR/kappa_core.h $SRCDIR/window_core.h $T/old/
fi
gcc -O3 -mpopcnt -DUSE_OPENMP -fopenmp -o $T/rk_old $T/old/extend_range_k_i.c -I$T/old -I$NT $NT/nauty.a -lm
awk 'NR % 768000 == 1 && NR <= 2304001' ../data/ge6_5_5/ge6_5_5_n10.g6 > $T/seeds.g6        # 4 seeds
OPTS="--omega 5 --alpha 5 --to 13 --save-from 11 --skip-base-check --prune-depth0 --kappa-min-at 11:6,12:5,13:4 --kappa-prune-from 11 --no-masks"
# rk <bin> <tag> [flags...]: run on the seeds with OPTS (1 thread unless THREADS), keep $T/<tag>.g6 and .err; prints rc
rk() { local b=$1 tag=$2; shift 2; local rc=0
    ( ulimit -v 4000000; OMP_NUM_THREADS=${THREADS:-1} timeout 600 $T/$b 6 $T/seeds.g6 $T/$tag $OPTS "$@" > /dev/null 2> $T/$tag.err ) || rc=$?
    echo $rc; }
graphs() { grep -E '^[0-9]+ ' $T/$1.g6 | sort; }
# cmpcap <exact tag> <capped tag> <caps "11:6 12:6 13:6">: same graphs, same other fields; exact < cap -> identical
# kappa; exact >= cap -> "K+" with cap <= K <= exact. Prints "<status> <capped per size> <stopped early>"
cmpcap() { python3 - $T/$1.g6 $T/$2.g6 "$3" <<'EOF'
import sys, re, collections
def load(p):
    d = {}
    for l in open(p):
        f = l.split()
        if f and f[0].isdigit(): d[(f[0], f[1])] = f[2:]
    return d
a, b = load(sys.argv[1]), load(sys.argv[2])
caps = {int(x.split(':')[0]): int(x.split(':')[1]) for x in sys.argv[3].split()}
bad = 0 if set(a) == set(b) and a else 1
capped = collections.Counter(); early = 0
for k in a.keys() & b.keys():
    ea, eb = a[k], b[k]; c = caps[int(k[0])]
    ma = re.fullmatch(r'kappa=(\d+)(\+?)', ea[0]); mb = re.fullmatch(r'kappa=(\d+)(\+?)', eb[0])
    if ea[1:] != eb[1:] or not ma or not mb: bad += 1; continue
    xa, xb = int(ma.group(1)), int(mb.group(1))
    if xa < c and not ma.group(2):
        if ea[0] != eb[0]: bad += 1
    elif xa >= c:
        if mb.group(2) != '+' or not (c <= xb <= xa): bad += 1
        else: capped[k[0]] += 1; early += xb < xa
print("ok" if not bad else "BAD%d" % bad, " ".join("%d:%d" % (s, capped[str(s)]) for s in sorted(caps)), "early" if early else "none")
EOF
}
stats_capped() { grep '^STATS [0-9]* kappa_capped' $T/$1.g6 | awk '{printf "%s%s:%s", (NR > 1 ? " " : ""), $2, $4}'; }
stats_other() { grep '^STATS' $T/$1.g6 | grep -vE ' kappa | kappa_capped | kappa_limit ' | sort; }   # a cap can avoid limit hits

# no cap: identical to the committed source
check "exact runs (new and HEAD source) exit 0" "0 0" "$(rk rk E) $(rk rk_old O)"
check "no cap: output identical to the HEAD source (graph and STATS lines)" same \
    "$(cmp -s <(sort $T/E.g6) <(sort $T/O.g6) && echo same)"
check "no cap: no '+' beyond node-limit hits, no kappa_capped STATS, no caps line" "0 0" \
    "$(grep -c kappa_capped $T/E.g6) $(grep -c 'kappa caps' $T/E.err)"

# --kappa-cap 6 at every size (= the size-11 write threshold)
check "--kappa-cap 6: exit 0" 0 "$(rk rk C6 --kappa-cap 6)"
r=$(cmpcap E C6 "11:6 12:6 13:6"); set -- $r
check "--kappa-cap 6: same graphs, exact below 6, K+ (6 <= K <= exact) above" ok "$1"
check "--kappa-cap 6: capped graphs at sizes 11 and 12, some stopped below the exact value" "yes yes early" \
    "$(echo $2 | grep -qv '11:0' && echo yes) $(echo $3 | grep -qv '12:0' && echo yes) $5"
check "--kappa-cap 6: STATS kappa_capped = capped lines per size" "$(echo $2 $3 $4 | tr ' ' '\n' | grep -v ':0$' | paste -sd' ')" "$(stats_capped C6)"
check "--kappa-cap 6: other STATS (depth0 counts) unchanged (kappa histogram, limit hits aside)" same "$(cmp -s <(stats_other E) <(stats_other C6) && echo same)"
check "--kappa-cap 6: caps reported on stderr" "  kappa caps (size:cap): 11:6 12:6 13:6" "$(grep 'kappa caps' $T/C6.err)"
check "--kappa-cap 6: stderr names the capped counts" yes "$(grep -q 'capped at 6:' $T/C6.err && echo yes)"

# per size: --kappa-cap-at entries override --kappa-cap
check "--kappa-cap 9 --kappa-cap-at 12:5,13:4: exit 0" 0 "$(rk rk CP --kappa-cap 9 --kappa-cap-at 12:5,13:4)"
check "per-size caps reported" "  kappa caps (size:cap): 11:9 12:5 13:4" "$(grep 'kappa caps' $T/CP.err)"
r=$(cmpcap E CP "11:9 12:5 13:4"); set -- $r
check "per-size caps: same graphs, exact below each size's cap, K+ above" ok "$1"
check "per-size caps: capped graphs at sizes 11, 12 and 13" "yes yes yes" \
    "$(echo $2 | grep -qv ':0$' && echo yes) $(echo $3 | grep -qv ':0$' && echo yes) $(echo $4 | grep -qv ':0$' && echo yes)"

# threads: the same output with 4 threads (KC_CAP is per thread, set per call)
check "4 threads, --kappa-cap 6: identical to 1 thread" same \
    "$(THREADS=4 rk rk C6t --kappa-cap 6 > /dev/null; cmp -s <(sort $T/C6.g6) <(sort $T/C6t.g6) && echo same)"

# refusals (each before any work), and caps the run never uses accepted
rej() { local rc; rc=$(rk rk R "$@"); echo "$rc $(grep -cE "$REJ" $T/R.err)"; }
REJ='cap 5 at size 11 is below its threshold 6'; check "cap 5 < size-11 write threshold 6: refused" "1 1" "$(rej --kappa-cap 5)"
REJ='cap 4 at size 12 is below its threshold 5'; check "cap-at 12:4 < size-12 threshold 5: refused" "1 1" "$(rej --kappa-cap-at 12:4)"
REJ='cap 3 at size 13 is below its threshold 4'; check "cap-at 13:3 < size-13 threshold 4: refused" "1 1" "$(rej --kappa-cap-at 13:3)"
REJ='want C >= 1'; check "--kappa-cap 0: refused" "1 1" "$(rej --kappa-cap 0)"
REJ='bad entry'; check "--kappa-cap-at 12x: refused" "1 1" "$(rej --kappa-cap-at 12x)"
OPTS0=$OPTS; OPTS="--omega 5 --alpha 5 --to 12 --save-from 12 --skip-base-check --prune-depth0 --no-masks"
REJ='needs --kappa-min'; check "--kappa-cap without a kappa threshold: refused" "1 1" "$(rej --kappa-cap 6)"
# pruning-only size: size 11 is not written (save-from 12) but pruned from 11 with threshold 5
OPTS="--omega 5 --alpha 5 --to 12 --save-from 12 --skip-base-check --prune-depth0 --kappa-min-at 12:5 --kappa-prune-from 11 --no-masks"
REJ='cap 4 at size 11 is below its threshold 5'; check "prune-only size 11, cap-at 11:4 < prune threshold 5: refused" "1 1" "$(rej --kappa-cap-at 11:4)"
check "prune-only size 11, cap-at 11:5: accepted" 0 "$(rk rk A1 --kappa-cap-at 11:5)"
check "a cap at a size kappa is not computed (10:1): accepted" 0 "$(rk rk A2 --kappa-cap-at 10:1)"
check "... and its output equals the uncapped run" same "$(rk rk A0 > /dev/null; cmp -s <(sort $T/A0.g6) <(sort $T/A2.g6) && echo same)"
OPTS=$OPTS0

echo "extend_range_k_i kappa cap: $PASS passed, $FAIL failed"
[ $FAIL -eq 0 ]
