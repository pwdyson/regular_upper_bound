#!/usr/bin/env python3
# mu_ref.py OMEGA ALPHA MINREG CAP < rows (2026-10-17): independent reference for kappa_core.h mu_of (pool_filter --print-mu).
# Input: depth-0 list lines "<B g6> <mask> ...". For each row M prints the largest t <= CAP such that t twins (each adjacent
# to u and exactly to M in B, with ANY graph among the twins -- every one of the 2^(t(t-1)/2) is tried) can coexist with
# B + u: no regular induced subgraph on >= MINREG vertices, no OMEGA-clique, no ALPHA-independent set (every subset).
# Output lines: "<g6> mu=m1,m2,..." in row order (a value equal to CAP means >= CAP).
import sys, itertools
OM, AL, MR, CAP = map(int, sys.argv[1:5])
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
def fits(n, B, M, t):
    pairs = list(itertools.combinations(range(t), 2))
    for e in range(1 << len(pairs)):
        N = n + 1 + t; u = n; g = B[:] + [0] * (1 + t)
        for x in range(t):
            a = n + 1 + x; g[u] |= 1 << a; g[a] |= (1 << u) | M
            for v in range(n):
                if M >> v & 1: g[v] |= 1 << a
        for bit, (x, y) in enumerate(pairs):
            if e >> bit & 1: g[n + 1 + x] |= 1 << (n + 1 + y); g[n + 1 + y] |= 1 << (n + 1 + x)
        if clean(g, N): return True
    return False
for line in sys.stdin:
    f = line.split()
    if not f: continue
    n, B = rd(f[0]); out = []
    for m in f[1:]:
        M = int(m); t = 0
        while t < CAP and fits(n, B, M, t + 1): t += 1
        out.append(str(t))
    print(f[0], "mu=" + ",".join(out))
