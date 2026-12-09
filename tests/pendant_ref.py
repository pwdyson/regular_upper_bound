#!/usr/bin/env python3
"""pendant.py (2026-11-28, D13 sizing; sample-scale only): for each order-n graph H on stdin (g6), write the n graphs
H + a new vertex u adjacent to exactly one vertex v of H (v = 0..n-1), in g6, one per line. A production run would do this
in C (streamed); this is for timing samples. Self-test: python3 -I pendant.py --test."""
import sys


def dec(s):
    n = ord(s[0]) - 63
    bits = []
    for ch in s[1:]:
        x = ord(ch) - 63
        bits.extend((x >> (5 - i)) & 1 for i in range(6))
    adj = [[0] * n for _ in range(n)]
    k = 0
    for j in range(1, n):
        for i in range(j):
            if bits[k]:
                adj[i][j] = adj[j][i] = 1
            k += 1
    return n, adj


def enc(n, adj):
    bits = [adj[i][j] for j in range(1, n) for i in range(j)]
    bits += [0] * (-len(bits) % 6)
    return chr(n + 63) + "".join(chr(63 + int("".join(map(str, bits[i:i + 6])), 2)) for i in range(0, len(bits), 6))


def pendants(s):
    n, adj = dec(s)
    for v in range(n):
        a = [row + [0] for row in adj] + [[0] * (n + 1)]
        a[v][n] = a[n][v] = 1
        yield enc(n + 1, a)


def test():
    # P2 "A_" -> pendants at 0 and 1 give paths of order 3: edges {01, 02} and {01, 12}
    n, adj = dec("A_")
    assert n == 2 and adj[0][1] == 1 and enc(2, adj) == "A_"
    out = list(pendants("A_"))
    assert len(out) == 2
    for g, (x, y) in zip(out, [(0, 2), (1, 2)]):
        m, b = dec(g)
        assert m == 3 and b[0][1] == 1 and b[x][y] == 1 and sum(map(sum, b)) == 4, g
    # round trip on an order-16 graph
    s = "O" + "".join(chr(63 + (i * 7) % 64) for i in range(20))
    assert enc(*dec(s)) == s
    print("pendant.py self-test OK")


if __name__ == "__main__":
    if sys.argv[1:] == ["--test"]:
        test()
    else:
        for line in sys.stdin:
            f = line.split()
            if f:
                sys.stdout.write("\n".join(pendants(f[0])) + "\n")
