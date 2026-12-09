#!/usr/bin/env python3
# pool_filter_colset_known.py W.g6 [U] (2026-11-16, tests/test_pool_filter_colset.sh): for each graph G of W and its first U (4) vertices u
# of degree >= 2, print "<B g6> T SET COLDEGS": B = G - N[u] (vertices in G's order), T = deg u, SET = G's degrees joined by '/',
# COLDEGS = deg_G of each B vertex joined by ','. In G every B vertex b has final degree deg_G(b), so the window T:SET with column b
# restricted to {deg_G(b)} is satisfied by G itself (a positive control: never PRUNE).
import sys
def rd(s):
    n = ord(s[0]) - 63; bits = []
    for c in s[1:]: bits += [((ord(c) - 63) >> k) & 1 for k in range(5, -1, -1)]
    adj = [set() for _ in range(n)]; t = 0
    for j in range(1, n):
        for i in range(j):
            if bits[t]: adj[i].add(j); adj[j].add(i)
            t += 1
    return n, adj
def wr(n, adj):
    bits = [1 if i in adj[j] else 0 for j in range(1, n) for i in range(j)]
    while len(bits) % 6: bits.append(0)
    return chr(n + 63) + "".join(chr(63 + int("".join(map(str, bits[k:k+6])), 2)) for k in range(0, len(bits), 6))
U = int(sys.argv[2]) if len(sys.argv) > 2 else 4
for l in open(sys.argv[1]):
    s = l.split()[0]; n, adj = rd(s); deg = [len(a) for a in adj]; dset = "/".join(str(d) for d in sorted(set(deg))); done = 0
    for u in range(n):
        if deg[u] < 2 or done == U: continue
        keep = [v for v in range(n) if v != u and v not in adj[u]]
        idx = {v: i for i, v in enumerate(keep)}
        badj = [set(idx[w] for w in adj[v] if w in idx) for v in keep]
        print(wr(len(keep), badj), deg[u], dset, ",".join(str(deg[v]) for v in keep)); done += 1
