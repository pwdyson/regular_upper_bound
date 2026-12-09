#!/usr/bin/env python3
# window_ref.py OMEGA ALPHA MINREG T LO HI [--mu CAP] [--triple] [--adeg] < rows (2026-10-17): independent brute-force reference for
# pool_filter's window test (--windows T:LO:HI, with --mu-window / --triple-prop when the flags are given). Input: depth-0 list
# lines "<B g6> <mask> ...". Prints "<g6> PASS|PRUNE": PASS iff some multiset of T rows has
#   every column b with deg_B(b) + c_b in [LO, HI] (c_b = chosen rows containing b), and sum |M| <= T (HI - 1);
#   every pair of chosen rows (repeats included) compatible: an adjacency e with B + u + a1 + a2 clean;
#   with --mu CAP: each row used at most mu(row) times (mu by brute force over all twin graphs, tests/mu_ref.py; a value
#   >= CAP counts as unlimited, as pool_filter treats its cap);
#   with --triple: every triple clean for some choice of the three adjacencies, each allowed for its pair;
#   with --adeg: each chosen row's A vertex has deg_A in [max(0, LO-1-|M|), min(T-1, HI-1-|M|)] meeting [forced, possible]
#   edges to the other chosen rows (pair bits), and T + S + 2 e_min <= T HI, T + S + 2 e_max >= T LO.
# "clean" = no regular induced subgraph on >= MINREG vertices, no OMEGA-clique, no ALPHA-independent set (every subset).
import sys, itertools
from functools import lru_cache
OM, AL, MR, T, LO, HI = map(int, sys.argv[1:7])
args = sys.argv[7:]
MUCAP = int(args[args.index('--mu') + 1]) if '--mu' in args else 0
TRI = '--triple' in args
# --maxreg M (2026-11-30, T3-RF1: the eq targets forbid regular subgraphs of sizes MINREG..M only, eq: 6..6; default no limit)
MX = int(args[args.index('--maxreg') + 1]) if '--maxreg' in args else 1 << 30
ADEG = '--adeg' in args  # A-vertex degrees: deg_A in [max(0, LO-1-|M|), min(T-1, HI-1-|M|)] vs forced/possible edges, and the degree sum
# --set D1/D2/... (2026-11-12, pool_filter --windows T:D1/D2/...): every degree in the set, not just in [LO, HI] (give LO = min,
# HI = max): each column deg_B(b) + c_b in the set; with --adeg each A vertex needs some deg_A in [forced, possible] with
# 1 + |M| + deg_A in the set; the totals stay T*LO .. T*HI.
DSET = set(range(LO, HI + 1)) if '--set' not in args else {int(x) for x in args[args.index('--set') + 1].split('/')}
if min(DSET) != LO or max(DSET) != HI: sys.exit("window_ref.py: --set needs LO = min and HI = max of the set")
# --posdeg PLO PHI (2026-12-01, pool_filter --pos-degrees; the interval is given here, not computed): every chosen row's
# A vertex has deg_A in [PLO, PHI], so its row size sz needs 1 + sz + d in the degree set for some d in [PLO, PHI]; the
# size total S = sum sz lies in [T LO - T - 2 floor(T PHI / 2), T HI - T - 2 ceil(T PLO / 2)] (e(A) between
# ceil(T PLO / 2) and floor(T PHI / 2)); with --adeg each A vertex's degree range is also cut to [PLO, PHI].
PD = (int(args[args.index('--posdeg') + 1]), int(args[args.index('--posdeg') + 2])) if '--posdeg' in args else None
def rd(s):
    n = ord(s[0]) - 63; bits = []
    for c in s[1:]: bits += [((ord(c) - 63) >> k) & 1 for k in range(5, -1, -1)]
    adj = [0] * n; t = 0
    for j in range(1, n):
        for i in range(j):
            if bits[t]: adj[i] |= 1 << j; adj[j] |= 1 << i
            t += 1
    return n, adj
def clean(adj, n):
    for S in range(1, 1 << n):
        k = bin(S).count("1")
        if k < 2: continue
        degs = {bin(adj[v] & S).count("1") for v in range(n) if S >> v & 1}
        if len(degs) == 1:
            d = degs.pop()
            if MR <= k <= MX or (d == k - 1 and k >= OM) or (d == 0 and k >= AL): return False
    return True
def build(n, B, rows, edges):
    m = len(rows); N = n + 1 + m; u = n; g = B[:] + [0] * (1 + m)
    for x, r in enumerate(rows):
        a = n + 1 + x; g[u] |= 1 << a; g[a] |= (1 << u) | r
        for v in range(n):
            if r >> v & 1: g[v] |= 1 << a
    for (x, y) in edges:
        a, b = n + 1 + x, n + 1 + y; g[a] |= 1 << b; g[b] |= 1 << a
    return g, N
def main():
    for line in sys.stdin:
        f = line.split()
        if not f: continue
        n, B = rd(f[0]); rows = [int(x) for x in f[1:]]; R = len(rows)
        deg = [bin(B[v]).count("1") for v in range(n)]
        @lru_cache(maxsize=None)
        def pair_bits(i, j):
            return tuple(e for e in (0, 1) if clean(*build(n, B, [rows[i], rows[j]], [(0, 1)] if e else [])))
        @lru_cache(maxsize=None)
        def triple_ok(i, j, k):
            for e01 in pair_bits(i, j):
                for e02 in pair_bits(i, k):
                    for e12 in pair_bits(j, k):
                        ed = [p for p, e in zip(((0, 1), (0, 2), (1, 2)), (e01, e02, e12)) if e]
                        if clean(*build(n, B, [rows[i], rows[j], rows[k]], ed)): return True
            return False
        @lru_cache(maxsize=None)
        def mu(i):
            t = 0
            while t < MUCAP:
                tt = t + 1; pairs = list(itertools.combinations(range(tt), 2)); ok = False
                for e in range(1 << len(pairs)):
                    if clean(*build(n, B, [rows[i]] * tt, [p for b, p in enumerate(pairs) if e >> b & 1])): ok = True; break
                if not ok: break
                t = tt
            return 1 << 20 if t >= MUCAP else t
        found = False
        for c in itertools.combinations_with_replacement(range(R), T):
            if sum(bin(rows[i]).count("1") for i in c) > T * (HI - 1): continue
            if PD:
                S = sum(bin(rows[i]).count("1") for i in c)
                if S < T * LO - T - 2 * ((T * PD[1]) // 2) or S > T * HI - T - 2 * ((T * PD[0] + 1) // 2): continue
                if not all(any(1 + bin(rows[i]).count("1") + d in DSET for d in range(PD[0], PD[1] + 1)) for i in c): continue
            cnt = [0] * n
            for i in c:
                for v in range(n):
                    if rows[i] >> v & 1: cnt[v] += 1
            if any(deg[v] + cnt[v] not in DSET for v in range(n)): continue
            if MUCAP and any(c.count(i) > mu(i) for i in set(c)): continue
            if not all(pair_bits(i, j) for i, j in itertools.combinations(c, 2)): continue
            if TRI and not all(triple_ok(i, j, k) for i, j, k in itertools.combinations(c, 3)): continue
            if ADEG:
                ok = True; ef = ep = 0
                for x in range(T):
                    sz = bin(rows[c[x]]).count("1"); l = max(0, LO - 1 - sz); u = min(T - 1, HI - 1 - sz)
                    fc = sum(1 for y in range(T) if y != x and pair_bits(min(c[x], c[y]), max(c[x], c[y])) == (1,))
                    pp = sum(1 for y in range(T) if y != x and 1 in pair_bits(min(c[x], c[y]), max(c[x], c[y])))
                    ef += fc; ep += pp
                    plo, phi = (PD if PD else (0, T - 1))
                    if not any(1 + sz + x in DSET for x in range(max(fc, l, plo), min(pp, u, phi) + 1)): ok = False; break
                S = sum(bin(rows[i]).count("1") for i in c)
                if not ok or T + S + ef > T * HI or T + S + ep < T * LO: continue
            found = True; break
        print(f[0], "PASS" if found else "PRUNE")
main()
