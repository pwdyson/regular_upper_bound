#!/usr/bin/env python3
"""n18_delta01_build.py -- the (5,6)-graphs of R_ge6 with minimum degree <= 1, by construction (no search).

Released copy (2026-12-08) of runs/n18_delta01_20261029_153344/build.py, which built the order-18 ones (Theorem 7.1,
delta <= 1); the order is now taken from the input instead of being fixed at 17 / 16. Target (5,6), forbidden regular
induced subgraphs of order >= 6:
 d0: G = H + an isolated vertex u, H any order-n (5,5)-graph of R_ge6. (u + I5 would be I6, so alpha(H) <= 4 is needed;
     a regular set through u is independent, hence needs an I6 -- impossible; so every such G is a witness.)
 d1: G = B + u + w, u adjacent to w only, w adjacent to u and to its row r in B: B an order-n (5,5)-graph of R_ge6 and
     r one of B's depth-0 rows for the (5,6) target (B + w clean by definition; sets through u but not w are
     independent, impossible as above; sets through u and w contain the edge uw, and u has degree 1 in them, so they
     are 1-regular, below order 6). Every (B, r) pair is a witness.
Usage: n18_delta01_build.py d0|d1 FILE [N]  -> order-(n+1) (d0) or order-(n+2) (d1) g6 lines on stdout, streamed, with
       repeats (canonicalise and deduplicate afterwards, e.g. labelg | sort -u). d1 input: '<B g6> <row> <row> ...'
       (bit i of a row = vertex i), as written by glue_mac --list-rows. N: refuse any input graph whose order is not N.
Order 18 (the paper): d0 on ge6_5_5_n17.g6 (N 17), d1 on the order-16 depth-0 lists (N 16).
Test: tests/test_n18_delta01_build.sh (order 10 against the complete ge6_5_6_n10 catalogue)."""
import sys


def dec(s):
    n = ord(s[0]) - 63
    adj = [0] * n
    bits = []
    for c in s[1:]:
        v = ord(c) - 63
        bits += [(v >> (5 - k)) & 1 for k in range(6)]
    p = 0
    for j in range(1, n):
        for i in range(j):
            if bits[p]:
                adj[i] |= 1 << j
                adj[j] |= 1 << i
            p += 1
    return n, adj


def enc(n, adj):
    out = [chr(63 + n)]
    cur = 0
    k = 0
    for j in range(1, n):
        for i in range(j):
            cur = cur << 1 | (adj[i] >> j & 1)
            k += 1
            if k == 6:
                out.append(chr(63 + cur))
                cur = 0
                k = 0
    if k:
        out.append(chr(63 + (cur << (6 - k))))
    return "".join(out)


def main():
    if len(sys.argv) not in (3, 4) or sys.argv[1] not in ("d0", "d1"):
        sys.exit("usage: n18_delta01_build.py d0|d1 FILE [N]")
    mode, fn = sys.argv[1], sys.argv[2]
    want = int(sys.argv[3]) if len(sys.argv) == 4 else None
    w = sys.stdout.write
    with open(fn) as fh:
        for line in fh:
            f = line.split()
            if not f:
                continue
            n, adj = dec(f[0])
            if n > 60 or (want is not None and n != want):
                sys.exit(f"order {n} in {fn}" + (f" (expected {want})" if want is not None else ""))
            if mode == "d0":
                w(enc(n + 1, adj + [0]) + "\n")
                continue
            u, x = n, n + 1                     # u (degree 1) adjacent to x only; x adjacent to u and to row r
            for m in f[1:]:
                if not m.isdigit():
                    break                       # trailing non-numeric fields
                r = int(m)
                if r >> n:
                    sys.exit(f"row {r} has a bit beyond order {n} in {fn}")
                a = adj[:] + [1 << x, (1 << u) | r]
                for i in range(n):
                    if r >> i & 1:
                        a[i] |= 1 << x
                w(enc(n + 2, a) + "\n")


if __name__ == "__main__":
    main()
