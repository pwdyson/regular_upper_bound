#!/usr/bin/env python3
# pool_filter_witness_splits.py W.g6 (2026-10-16): every vertex split of every graph of W -- used by tests/test_pool_filter_mu_window.sh
import sys
# splits.py W.g6: for every vertex u of every graph, print "T LO HI <g6 of B = G - N[u]>" (T = deg u, [LO, HI] = G's degree range)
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
# --set (2026-11-20, tests/test_window_set_options.sh): also print a 5th field, G's degree set "D1/D2/..." (u's degree
# left out: a window T:D1/D2/... does not constrain u)
SET = '--set' in sys.argv[2:]
for l in open(sys.argv[1]):
    s = l.split()[0]; n, adj = rd(s); deg = [len(a) for a in adj]; lo, hi = min(deg), max(deg)
    for u in range(n):
        keep = [v for v in range(n) if v != u and v not in adj[u]]
        idx = {v: i for i, v in enumerate(keep)}
        badj = [set(idx[w] for w in adj[v] if w in idx) for v in keep]
        ds = "/".join(map(str, sorted({deg[v] for v in range(n) if v != u})))
        print(deg[u], lo, hi, wr(len(keep), badj), *([ds] if SET else []))
