#!/usr/bin/env python3
"""g6_deletions.py -- print every one-vertex deletion of each graph6 line on stdin (2026-10-17).

Input lines: "<g6>" or "<anything> <g6> ..." with --field F (1-based, default 1). Output: one line per deletion,
"<deletion g6> <source line number> <deleted vertex>"; with --g6-only just the deletion's graph6. --keep T instead prints
every induced subgraph on T vertices ("<g6> <line> <kept vertices joined by '-'>"). Not canonical: pipe through nauty's
labelg to canonicalise. Used by verify_window_log.sh (D cases) and the plan-G tests."""
import itertools
import sys

def g6_decode(s):
    b = [ord(c) - 63 for c in s]
    if b[0] < 63: n, p = b[0], 1
    else: n, p = (b[1] << 12) | (b[2] << 6) | b[3], 4
    bits = []
    for x in b[p:]:
        for k in range(5, -1, -1): bits.append((x >> k) & 1)
    adj = [[0] * n for _ in range(n)]; i = 0
    for j in range(1, n):
        for a in range(j):
            if bits[i]: adj[a][j] = adj[j][a] = 1
            i += 1
    return n, adj

def g6_encode(n, adj):
    bits = [adj[a][j] for j in range(1, n) for a in range(j)]
    while len(bits) % 6: bits.append(0)
    out = chr(n + 63) if n < 63 else '~' + ''.join(chr(((n >> s) & 63) + 63) for s in (12, 6, 0))
    for i in range(0, len(bits), 6):
        out += chr(sum(bits[i + k] << (5 - k) for k in range(6)) + 63)
    return out

def main():
    field, only, keep = 1, False, 0
    a = sys.argv[1:]
    while a:
        if a[0] == '--field': field = int(a[1]); a = a[2:]
        elif a[0] == '--g6-only': only = True; a = a[1:]
        elif a[0] == '--keep': keep = int(a[1]); a = a[2:]
        else: sys.exit(f"g6_deletions: unknown option {a[0]}")
    for ln, line in enumerate(sys.stdin, 1):
        f = line.split()
        if len(f) < field: continue
        n, adj = g6_decode(f[field - 1])
        if keep:
            for c in itertools.combinations(range(n), keep):
                g = g6_encode(keep, [[adj[x][y] for y in c] for x in c])
                print(g if only else f"{g} {ln} {'-'.join(map(str, c))}")
            continue
        for v in range(n):
            rest = [u for u in range(n) if u != v]
            sub = [[adj[x][y] for y in rest] for x in rest]
            g = g6_encode(n - 1, sub)
            print(g if only else f"{g} {ln} {v}")

if __name__ == '__main__':
    main()
