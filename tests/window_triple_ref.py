#!/usr/bin/env python3
# window_triple_ref.py OMEGA ALPHA MINREG T < rows (2026-10-17): independent reference for pool_filter --triple-window
# (window T:0:99, i.e. no column constraint) on small instances. Input: depth-0 list lines "<B g6> <mask> ...". For each B
# prints "<g6> PASS|PRUNE": PASS iff some multiset of T rows has every pair compatible (an adjacency e with B + u + a1 + a2
# clean) and every triple clean for some choice of the three adjacencies, each allowed for its pair (B + u + a1 + a2 + a3
# clean), where u is adjacent to the a's only and a_x to its row; "clean" = no regular induced subgraph on >= MINREG
# vertices, no OMEGA-clique, no ALPHA-independent set, every subset checked. B + u must be clean: '--bu-clean' as a 5th
# argument only prints the input lines whose B + u is clean.
import sys, itertools
from functools import lru_cache
OM, AL, MR, TT = map(int, sys.argv[1:5])
FILTER = len(sys.argv) > 5 and sys.argv[5] == '--bu-clean'   # print only the lines whose B + u is clean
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
def main():
    for line in sys.stdin:
        f = line.split()
        if not f: continue
        n, B = rd(f[0]); rows = [int(x) for x in f[1:]]
        if FILTER:
            if clean(B + [0], n + 1): print(line.strip())
            continue
        @lru_cache(maxsize=None)
        def pair_bits(i, j):        # adjacencies e for which B + u + a_i + a_j is clean
            return tuple(e for e in (0, 1) if clean(*build(n, B, [rows[i], rows[j]], [(0, 1)] if e else [])))
        @lru_cache(maxsize=None)
        def triple_ok(i, j, k):
            for e01 in pair_bits(i, j):
                for e02 in pair_bits(i, k):
                    for e12 in pair_bits(j, k):
                        ed = [p for p, e in zip(((0, 1), (0, 2), (1, 2)), (e01, e02, e12)) if e]
                        if clean(*build(n, B, [rows[i], rows[j], rows[k]], ed)): return True
            return False
        found = False
        for c in itertools.combinations_with_replacement(range(len(rows)), TT):
            if all(pair_bits(i, j) for i, j in itertools.combinations(c, 2)) and \
               all(triple_ok(i, j, k) for i, j, k in itertools.combinations(c, 3)):
                found = True; break
        print(f[0], "PASS" if found else "PRUNE")
main()
