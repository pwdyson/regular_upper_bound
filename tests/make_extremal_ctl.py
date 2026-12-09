#!/usr/bin/env python3
"""make_extremal_ctl.py -- positive-control B sides for --window-extremal (2026-11-15; tests/test_extend_extremal.sh).
Reads (6,6) witnesses (g6, first field) on stdin; for each W: D = max over x of max(deg x, n-1-deg x); orient (complement W if
the maximum is a non-degree) so that some u has deg u = D; prints "D <g6 of B = W[non-N(u)]>". B is a (6,5) graph of order n-1-D
and Q(D, B) holds (H = B + u + N(u) has every degree in [|B|, D]), so case D of --window-extremal must never refute it.
Usage: python3 -I make_extremal_ctl.py < witnesses.g6 > ctl.txt
"""
import sys

def dec(s):
    n = ord(s[0]) - 63; bits = []
    for c in s[1:]:
        v = ord(c) - 63; bits += [(v >> k) & 1 for k in (5, 4, 3, 2, 1, 0)]
    adj = [0] * n; p = 0
    for j in range(1, n):
        for i in range(j):
            if bits[p]: adj[i] |= 1 << j; adj[j] |= 1 << i
            p += 1
    return adj

def enc(adj, vs):
    n = len(vs); bits = []
    for j in range(1, n):
        for i in range(j): bits.append(adj[vs[i]] >> vs[j] & 1)
    while len(bits) % 6: bits.append(0)
    return chr(63 + n) + ''.join(chr(63 + int(''.join(map(str, bits[k:k + 6])), 2)) for k in range(0, len(bits), 6))

for line in sys.stdin:
    if not line.strip(): continue
    a = dec(line.split()[0]); n = len(a); full = (1 << n) - 1
    deg = [bin(x).count('1') for x in a]
    D = max(max(d, n - 1 - d) for d in deg)
    if max(deg) < D:
        a = [full & ~x & ~(1 << i) for i, x in enumerate(a)]; deg = [bin(x).count('1') for x in a]
    u = deg.index(D)
    print(D, enc(a, [v for v in range(n) if v != u and not (a[u] >> v & 1)]))
