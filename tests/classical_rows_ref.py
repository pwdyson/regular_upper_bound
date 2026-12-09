#!/usr/bin/env python3
"""classical_rows_ref.py (2026-12-01) -- brute-force admissible rows for a CLASSICAL Ramsey target, written from the
definition only (no repo code): tests/test_pool_filter_classical.sh compares pool_filter --classical with it.

usage: classical_rows_ref.py OMEGA ALPHA < g6 lines
For each graph B (order <= 10): skipped unless B + u (u a new vertex adjacent to nothing in B) has no OMEGA-clique and no
ALPHA-independent set; otherwise prints "<g6> m1 m2 ..." with every mask m (bit i = vertex i of B, ascending) such that
B + u + v, v adjacent to u and to exactly the vertices of m, has no OMEGA-clique and no ALPHA-independent set
(just "<g6>" if B has no such row). Small inputs only (every subset is enumerated)."""
import sys
from itertools import combinations


def g6_decode(s):
    s = s.strip()
    n = ord(s[0]) - 63
    bits = []
    for ch in s[1:]:
        v = ord(ch) - 63
        bits.extend((v >> (5 - k)) & 1 for k in range(6))
    adj = [[0] * n for _ in range(n)]
    p = 0
    for j in range(1, n):
        for i in range(j):
            if bits[p]:
                adj[i][j] = adj[j][i] = 1
            p += 1
    return n, adj


def clean(adj, om, al):
    n = len(adj)
    for k, e in ((om, 1), (al, 0)):
        if k > n:
            continue
        for S in combinations(range(n), k):
            if all(adj[a][b] == e for a, b in combinations(S, 2)):
                return False
    return True


def main():
    om, al = int(sys.argv[1]), int(sys.argv[2])
    for line in sys.stdin:
        g = line.split()[0] if line.strip() else ''
        if not g:
            continue
        n, B = g6_decode(g)
        bu = [row[:] + [0] for row in B] + [[0] * (n + 1)]          # u = vertex n
        if not clean(bu, om, al):
            continue
        rows = []
        for m in range(1 << n):
            N = n + 2                                                 # v = vertex n + 1
            a = [row[:] + [0] for row in bu] + [[0] * N]
            a[n][n + 1] = a[n + 1][n] = 1
            for i in range(n):
                if m >> i & 1:
                    a[i][n + 1] = a[n + 1][i] = 1
            if clean(a, om, al):
                rows.append(m)
        print(g, *rows)


if __name__ == '__main__':
    main()
