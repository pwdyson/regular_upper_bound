#!/usr/bin/env python3
# window_quad_ref.py OMEGA ALPHA MINREG T MODE < rows (2026-10-22): independent reference for pool_filter's
# --quad-window / --struct-test (window T:0:99, no column constraint, no twin limits) on small instances. Input: depth-0
# list lines "<B g6> <mask> ...". Prints "<g6> PASS|PRUNE" per line. MODE:
#   quad    PASS iff some multiset of T rows has every pair compatible, every triple and every quadruple realisable (an
#           adjacency choice, each pair bit allowed for its pair, with B + u + the a's clean), as --triple-window
#           --quad-window define it;
#   struct  as quad without the quadruple condition, plus the structure requirement: for every (s, t) with
#           2 <= s <= OMEGA - 1, 2 <= t <= ALPHA and T >= thr(s, t), some s chosen rows realisable as a clique (all bits 1,
#           B + u + those a's clean) with s <= OMEGA - 2, or some t rows realisable as an independent set (all bits 0)
#           with t <= ALPHA - 1 (a requirement whose allowed side needs a K5+ or an I6+ is skipped, as window_core.h does);
#   quaddump  (T ignored) per sorted 4-multiset of row indices whose pairs and triples pass: "i.j.k.l=1" if realisable,
#           "=0" if not, as pool_filter --quad-dump prints them;
#   exact   PASS iff some multiset of T rows and some graph on the T A vertices make B + u + A clean (the true answer:
#           every test may only PRUNE where this says PRUNE).
# "clean" = no regular induced subgraph on >= MINREG vertices, no OMEGA-clique, no ALPHA-independent set, every subset
# checked; u is adjacent to the a's only and a_x to its row.
#   exact --set D1/D2/... (2026-11-20, plan T0): exact, and also every vertex of B + A has its degree in H = B + u + A in
#           the set (a B vertex: deg_B + its A neighbours; a_x: 1 + |row| + deg_A); u (degree T) is not constrained, as in
#           pool_filter's window T:D1/D2/...
import sys, itertools
from functools import lru_cache
OM, AL, MR, TT = map(int, sys.argv[1:5]); MODE = sys.argv[5]
DSET = {int(x) for x in sys.argv[sys.argv.index('--set') + 1].split('/')} if '--set' in sys.argv else None
if DSET is not None and MODE != 'exact': sys.exit("window_quad_ref.py: --set only with MODE exact")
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
            if k >= MR or (d == k - 1 and k >= OM) or (d == 0 and k >= AL): return False
    return True
def build(n, B, rows, edges):
    m = len(rows); N = n + 1 + m; u = n; g = B[:] + [0] * (1 + m)
    for x, r in enumerate(rows):
        a = n + 1 + x; g[u] |= 1 << a; g[a] |= 1 << u; g[a] |= r
        for v in range(n):
            if r >> v & 1: g[v] |= 1 << a
    for (x, y) in edges:
        a, b = n + 1 + x, n + 1 + y; g[a] |= 1 << b; g[b] |= 1 << a
    return g, N
def thr(s, t):   # same table as window_core.h (data, not logic): smallest order with no clean graph without K_s, I_t
    if s > t: s, t = t, s
    if s <= 1: return 1
    if s == 2: return t
    G = {(3, 3): 6, (3, 4): 9, (3, 5): 11, (3, 6): 14, (4, 4): 13, (4, 5): 16, (4, 6): 18, (5, 5): 18, (5, 6): 20}
    E = {(3, 3): 6, (3, 4): 9, (3, 5): 12, (3, 6): 14, (4, 4): 18, (4, 5): 19, (4, 6): 20, (5, 5): 26, (5, 6): 37}
    R = {(3, 3): 6, (3, 4): 9, (3, 5): 14, (3, 6): 18, (3, 7): 23, (3, 8): 28, (3, 9): 36, (4, 4): 18, (4, 5): 25}
    if MR == 6 and (s, t) in G: return G[(s, t)]      # ge (this reference is used with the default, unbounded maxreg)
    return R.get((s, t), 1 << 20)
def main():
    for line in sys.stdin:
        f = line.split()
        if not f: continue
        n, B = rd(f[0]); rows = [int(x) for x in f[1:]]
        def ok_set(ix, edges):
            return clean(*build(n, B, [rows[i] for i in ix], edges))
        def ok_deg(ix, edges):         # --set: every vertex but u has its degree in the set
            g, N = build(n, B, [rows[i] for i in ix], edges)
            return all(bin(g[v]).count("1") in DSET for v in range(N) if v != n)
        @lru_cache(maxsize=None)
        def pair_bits(i, j):
            return tuple(e for e in (0, 1) if ok_set((i, j), [(0, 1)] if e else []))
        def realisable(ix):            # some choice of bits, each allowed for its pair, makes B + u + the a's clean
            pairs = list(itertools.combinations(range(len(ix)), 2))
            choices = [pair_bits(*sorted((ix[x], ix[y]))) for x, y in pairs]
            for bits in itertools.product(*choices):
                if ok_set(ix, [p for p, b in zip(pairs, bits) if b]): return True
            return False
        @lru_cache(maxsize=None)
        def real_sorted(ix): return realisable(ix)
        def mono(ix, e):               # the rows as a clique (e = 1) or an independent set (e = 0): clean?
            pairs = list(itertools.combinations(range(len(ix)), 2))
            return ok_set(ix, pairs if e else [])
        if MODE == 'quaddump':         # per 4-multiset passing the pair and triple conditions: realisable?
            out = [f[0]]
            for c in itertools.combinations_with_replacement(range(len(rows)), 4):
                if any(not pair_bits(c[x], c[y]) for x, y in itertools.combinations(range(4), 2)): continue
                if any(not real_sorted(tuple(c[x] for x in tr)) for tr in itertools.combinations(range(4), 3)): continue
                out.append("%d.%d.%d.%d=%d" % (c + (int(real_sorted(c)),)))
            print(" ".join(out)); continue
        found = False
        for c in itertools.combinations_with_replacement(range(len(rows)), TT):
            if MODE == 'exact':
                pairs = list(itertools.combinations(range(TT), 2))
                for bits in itertools.product((0, 1), repeat=len(pairs)):
                    es = [p for p, b in zip(pairs, bits) if b]
                    if DSET is not None and not ok_deg(c, es): continue
                    if ok_set(c, es): found = True; break
                if found: break
                continue
            if any(not pair_bits(*sorted((c[x], c[y]))) for x, y in itertools.combinations(range(TT), 2)): continue
            if any(not real_sorted(tuple(sorted(c[x] for x in tr))) for tr in itertools.combinations(range(TT), 3)): continue
            if MODE == 'quad' and any(not real_sorted(tuple(sorted(c[x] for x in q))) for q in itertools.combinations(range(TT), 4)): continue
            if MODE == 'struct':
                good = True
                for s in range(2, OM):
                    for t in range(2, AL + 1):
                        if TT < thr(s, t): continue
                        if (s <= OM - 2 and s > 4) or (t <= AL - 1 and t > 5): continue   # window_core checks sets up to K4 / I5 only
                        ks = s <= OM - 2 and any(mono([c[x] for x in sub], 1) for sub in itertools.combinations(range(TT), s))
                        it = t <= AL - 1 and any(mono([c[x] for x in sub], 0) for sub in itertools.combinations(range(TT), t))
                        if not (ks or it): good = False
                if not good: continue
            found = True; break
        print(f[0], "PASS" if found else "PRUNE")
main()
