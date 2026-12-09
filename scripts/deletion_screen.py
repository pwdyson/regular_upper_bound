#!/usr/bin/env python3
"""deletion_screen.py -- screen an order-n pool by its one-vertex deletions (2026-10-06).

A graph that fits a split (non-neighbourhood or neighbourhood of a vertex u with all degrees in a window) has every
one-vertex deletion fitting the same split with the window relaxed by one. So if the order-(n-1) graphs that pass the
relaxed test are known, an order-n graph with a deletion outside that set can be discarded without building its
depth-0 list. This script keeps exactly the order-n graphs ALL of whose deletions are in the pass set.

Input:  POOL (g6, first token per line; any trailing fields are kept on output; '-' = stdin), order n.
        PASS: the order-(n-1) graphs that passed (first token per line; any labelling -- canonicalised here with
        labelg -- or, with --pass-canonical, already in labelg's canonical form). Lines that are pool_filter output
        are accepted: a line containing "result=PRUNE" is skipped, so a whole `.win` file can be given.
Output: the kept POOL lines (stdout or --out), in input order; a summary on stderr.
Streams the pool in chunks (--chunk graphs at a time through one labelg call), so memory is the pass set plus one chunk.

--hashed (2026-10-07): keep the pass set as a sorted numpy array of 64-bit BLAKE2b hashes of the canonical strings
(8 bytes per graph instead of ~100) -- for pass sets of tens of millions. A hash collision can only make a deletion
look like it passed, i.e. keep a graph that should go (never the reverse), so the screen stays sound; with 64-bit
hashes the expected number of false keeps over a whole run is far below one.

Usage: deletion_screen.py [--labelg PATH] [--chunk N] [--pass-canonical] [--hashed] [--out FILE] POOL PASS
"""
import argparse
import hashlib
import os
import subprocess
import sys


def g6_decode(s):
    n = ord(s[0]) - 63
    bits = []
    for c in s[1:]:
        v = ord(c) - 63
        bits.extend((v >> (5 - k)) & 1 for k in range(6))
    adj = [[0] * n for _ in range(n)]
    k = 0
    for j in range(1, n):
        for i in range(j):
            if bits[k]:
                adj[i][j] = adj[j][i] = 1
            k += 1
    return n, adj


def g6_encode(n, adj):
    bits = [adj[i][j] for j in range(1, n) for i in range(j)]
    while len(bits) % 6:
        bits.append(0)
    return chr(n + 63) + ''.join(chr(63 + int(''.join(map(str, bits[k:k + 6])), 2)) for k in range(0, len(bits), 6))


def canon(labelg, graphs):
    """canonical forms (labelg) of a list of g6 strings, in order"""
    if not graphs:
        return []
    r = subprocess.run([labelg, '-q'], input='\n'.join(graphs) + '\n', capture_output=True, text=True, check=True)
    out = r.stdout.split()
    if len(out) != len(graphs):
        sys.exit('deletion_screen: labelg returned %d graphs for %d' % (len(out), len(graphs)))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--labelg', default=os.path.expanduser('~/nauty2_9_3/labelg'))
    ap.add_argument('--chunk', type=int, default=20000)
    ap.add_argument('--pass-canonical', action='store_true')
    ap.add_argument('--out')
    ap.add_argument('--hashed', action='store_true')
    ap.add_argument('pool')
    ap.add_argument('passfile')
    a = ap.parse_args()

    raw = []
    with open(a.passfile) as f:
        for line in f:
            t = line.split()
            if t and 'result=PRUNE' not in line:
                raw.append(t[0])
    if a.hashed:
        import numpy as np

        def h64(x):
            return int.from_bytes(hashlib.blake2b(x.encode(), digest_size=8).digest(), 'little')
        parts = []
        for k in range(0, len(raw), a.chunk):
            block = raw[k:k + a.chunk] if a.pass_canonical else canon(a.labelg, raw[k:k + a.chunk])
            parts.append(np.fromiter((h64(x) for x in block), dtype=np.uint64, count=len(block)))
        del raw
        okarr = np.unique(np.concatenate(parts)) if parts else np.zeros(0, dtype=np.uint64)
        del parts

        def allin(cs):
            if okarr.size == 0:
                return False
            q = np.fromiter((h64(x) for x in cs), dtype=np.uint64, count=len(cs))
            i = np.searchsorted(okarr, q)
            i[i == okarr.size] = 0
            return bool(np.all(okarr[i] == q))
        npass = okarr.size
    else:
        ok = set()
        if a.pass_canonical:
            ok.update(raw)
        else:
            for k in range(0, len(raw), a.chunk):
                ok.update(canon(a.labelg, raw[k:k + a.chunk]))
        del raw

        def allin(cs):
            return all(x in ok for x in cs)
        npass = len(ok)

    fin = sys.stdin if a.pool == '-' else open(a.pool)
    fout = open(a.out, 'w') if a.out else sys.stdout
    seen = kept = 0
    order = None

    def flush(lines):
        nonlocal kept
        dels = []
        for line in lines:
            n, adj = g6_decode(line.split()[0])
            for v in range(n):
                keep = [x for x in range(n) if x != v]
                dels.append(g6_encode(n - 1, [[adj[x][y] for y in keep] for x in keep]))
        c = canon(a.labelg, dels)
        for i, line in enumerate(lines):
            if allin(c[order * i:order * (i + 1)]):
                fout.write(line if line.endswith('\n') else line + '\n')
                kept += 1

    buf = []
    for line in fin:
        t = line.split()
        if not t:
            continue
        n = ord(t[0][0]) - 63
        if order is None:
            order = n
        elif n != order:
            sys.exit('deletion_screen: mixed orders in the pool')
        buf.append(line)
        seen += 1
        if len(buf) == a.chunk:
            flush(buf)
            buf = []
    if buf:
        flush(buf)
    if a.out:
        fout.close()
    print('deletion_screen: pass set %d%s, pool %d (order %s), kept %d' % (npass, ' (hashed)' if a.hashed else '', seen, order, kept), file=sys.stderr)


if __name__ == '__main__':
    main()
