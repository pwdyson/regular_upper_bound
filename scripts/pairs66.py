# pairs66.py (2026-11-30, T3-PC2 timing slice) -- pairs.py (runs/t3pc1_20261129) at (6,6): reads g6 witnesses W (stdin,
# order n, no regular induced subgraph on >= 6 vertices, omega <= 5, alpha <= 5) and for every vertex u (degree d, not 0 or
# n - 1) prints two lines "<side> <T> <LO> <HI> <D1/D2/..> <X g6>":
#   side B: X = W - N[u], T = d picks, window = W's degrees (pool_filter --omega 6 --alpha 6);
#   side A: X = W[N(u)] as stored (pool_filter --complement-graph complements it), T = n - 1 - d, window = the complement's
#           degrees (n - 1 - deg). The frame is the same both ways at (6,6).
# The true side always has a solution in both windows, so a PRUNE is a wrong refutation.
# usage: python3 -I pairs66.py < witnesses.g6 > sides.txt
import sys
def dec(s):
    n = ord(s[0]) - 63; b = ''.join(format(ord(c) - 63, '06b') for c in s[1:]); adj = [set() for _ in range(n)]; p = 0
    for j in range(1, n):
        for i in range(j):
            if b[p] == '1': adj[i].add(j); adj[j].add(i)
            p += 1
    return n, adj
def enc(n, adj):
    bits = ''.join('1' if i in adj[j] else '0' for j in range(1, n) for i in range(j)); bits += '0' * (-len(bits) % 6)
    return chr(n + 63) + ''.join(chr(63 + int(bits[i:i + 6], 2)) for i in range(0, len(bits), 6))
def sub(g, vs):
    ix = {v: k for k, v in enumerate(vs)}; return enc(len(vs), [{ix[w] for w in g[v] if w in ix} for v in vs])
for line in sys.stdin:
    s = line.split()
    if not s: continue
    n, g = dec(s[0]); deg = [len(a) for a in g]
    ds = sorted(set(deg)); dc = sorted(set(n - 1 - x for x in deg))
    for u in range(n):
        d = deg[u]
        if d == 0 or d == n - 1: continue
        print('B', d, ds[0], ds[-1], '/'.join(map(str, ds)) if len(ds) > 1 else '%d/%d' % (ds[0], ds[0]),
              sub(g, [v for v in range(n) if v != u and v not in g[u]]))
        print('A', n - 1 - d, dc[0], dc[-1], '/'.join(map(str, dc)) if len(dc) > 1 else '%d/%d' % (dc[0], dc[0]),
              sub(g, sorted(g[u])))
