"""aut_break_orbits.py -- helper for tests/test_glue_mac_aut_break.sh (2026-10-31). Reads glue_mac --rows output of a
plain glue (argv[1]) and of the same glue with --aut-break (argv[2]); nb = order of the B side (argv[3]). For every
plain line: (B, A, rows) with A = H on vertices nb+1.., rows = the rows= masks in A order; its orbit key = the
lex-least rows tuple over Aut(A) (brute force). Prints: plain lines, orbits, aut-break lines, aut-break lines that are
not lex-least, orbits missing from aut-break, aut-break lines not among the plain orbits."""
import itertools
import sys


def dec(s):
    n = ord(s[0]) - 63; bits = []
    for c in s[1:]:
        v = ord(c) - 63; bits += [(v >> (5 - i)) & 1 for i in range(6)]
    adj = [[0] * n for _ in range(n)]; k = 0
    for j in range(1, n):
        for i in range(j):
            adj[i][j] = adj[j][i] = bits[k]; k += 1
    return n, adj


auts = {}


def parse(line, nb):
    g, r = line.split()
    rows = tuple(int(x) for x in r[len('rows='):].split(','))
    n, adj = dec(g)
    A = tuple(tuple(adj[nb + 1 + i][nb + 1 + j] for j in range(n - nb - 1)) for i in range(n - nb - 1))
    B = tuple(tuple(adj[i][j] for j in range(nb)) for i in range(nb))
    if A not in auts:
        m = len(A)
        auts[A] = [p for p in itertools.permutations(range(m)) if all(A[i][j] == A[p[i]][p[j]] for i in range(m) for j in range(m))]
    return B, A, rows


def least(A, rows):
    best = rows
    for p in auts[A]:
        img = [0] * len(rows)
        for v in range(len(rows)):
            img[p[v]] = rows[v]
        best = min(best, tuple(img))
    return best


def read(f, nb):
    return [parse(l, nb) for l in open(f) if l.split() and l.split()[0] not in ('COUNT', 'DONE')]


nb = int(sys.argv[3])
plain, ab = read(sys.argv[1], nb), read(sys.argv[2], nb)
orbits = {(B, A, least(A, r)) for B, A, r in plain}
abset = {(B, A, r) for B, A, r in ab}
print(len(plain), len(orbits), len(ab), sum(1 for B, A, r in ab if least(A, r) != r), len(orbits - abset), len(abset - orbits))
