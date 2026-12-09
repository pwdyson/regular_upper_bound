#!/usr/bin/env python3
# vertex_deletions.py < g6 (2026-10-23): every one-vertex deletion of each input graph, as g6 (not canonical; pipe
# through labelg | sort -u). Used by tests/test_extend_window_struct_root.sh.
import sys
def rd(s):
    n = ord(s[0]) - 63; bits = []
    for c in s[1:]: bits += [((ord(c) - 63) >> k) & 1 for k in range(5, -1, -1)]
    adj = [[0]*n for _ in range(n)]; t = 0
    for j in range(1, n):
        for i in range(j):
            if bits[t]: adj[i][j] = adj[j][i] = 1
            t += 1
    return n, adj
def wr(n, adj):
    bits = [adj[i][j] for j in range(1, n) for i in range(j)]
    bits += [0] * (-len(bits) % 6)
    return chr(n + 63) + "".join(chr(63 + int("".join(map(str, bits[k:k+6])), 2)) for k in range(0, len(bits), 6))
for line in sys.stdin:
    n, a = rd(line.split()[0])
    for v in range(n):
        keep = [x for x in range(n) if x != v]
        print(wr(n - 1, [[a[i][j] for j in keep] for i in keep]))
