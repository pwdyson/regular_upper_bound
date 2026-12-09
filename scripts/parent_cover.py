#!/usr/bin/env python3
"""parent_cover.py -- parent file for `glue_mac --parents` (2026-10-06).

For an A pool of order n (g6, one graph per line), every induced subgraph on n - d vertices is canonicalised with
nauty's labelg, for each level d given. Levels are taken deepest first (--level D:R, repeatable; default 1:6.4): a greedy
hybrid cover picks parents of order n - D in order of how many still-uncovered pool graphs contain them, while a parent
covers MORE than R uncovered children (R = the cost of a parent pair in child pairs; measured on the N = 20 delta = 9
split: ~6.5 for d = 1, ~40 for d = 2); the next level only sees what is still uncovered, and the rest runs directly.

Output: one line per parent, "<parent g6> <child line index> ..." (0-based line numbers of the A pool), the format
glue_mac --parents reads (glue_mac re-checks every parent/child relation). A summary goes to stderr.

Usage: parent_cover.py [--level D:R ...] [--ratio R] [--labelg PATH] A_pool.g6 parents.txt
(--ratio R is short for --level 1:R.)
"""
import argparse
import heapq
import itertools
import os
import subprocess
import sys
import tempfile
from collections import defaultdict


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


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--ratio', type=float, default=None)
    ap.add_argument('--level', action='append', default=[])
    ap.add_argument('--labelg', default=os.path.expanduser('~/nauty2_9_3/labelg'))
    ap.add_argument('pool')
    ap.add_argument('out')
    a = ap.parse_args()
    levels = []
    for spec in a.level:
        d, r = spec.split(':')
        levels.append((int(d), float(r)))
    if a.ratio is not None:
        levels.append((1, a.ratio))
    if not levels:
        levels = [(1, 6.4)]
    levels.sort(key=lambda x: -x[0])
    if len({d for d, r in levels}) != len(levels) or min(d for d, r in levels) < 1:
        sys.exit('parent_cover: levels must be distinct and >= 1')

    chosen, cost, left = [], 0.0, None
    with tempfile.TemporaryDirectory(dir=os.path.dirname(os.path.abspath(a.out)) or '.') as td:
        for d, ratio in levels:
            dels = os.path.join(td, 'del.g6')
            n_pool, order, per = 0, None, None
            with open(a.pool) as fin, open(dels, 'w') as fd:   # streamed: one pool graph at a time
                for line in fin:
                    t = line.split()
                    if not t:
                        continue
                    n, adj = g6_decode(t[0])
                    if order is None:
                        order = n
                        if d >= n:
                            sys.exit('parent_cover: level %d needs order > %d' % (d, d))
                        per = sum(1 for _ in itertools.combinations(range(n), d))
                    elif n != order:
                        sys.exit('parent_cover: mixed orders in the pool')
                    for gone in itertools.combinations(range(n), d):
                        keep = [x for x in range(n) if x not in gone]
                        fd.write(g6_encode(n - d, [[adj[x][y] for y in keep] for x in keep]) + '\n')
                    n_pool += 1
            if left is None:
                left = set(range(n_pool))
            can = os.path.join(td, 'del.can')
            with open(dels) as fi, open(can, 'w') as fo:   # filter form only (nauty rule, 2026-11-03)
                subprocess.run([a.labelg, '-q'], stdin=fi, stdout=fo, check=True, stderr=subprocess.DEVNULL)
            kids = defaultdict(set)
            with open(can) as fc:
                for k, line in enumerate(fc):
                    if k // per in left:
                        kids[line.strip()].add(k // per)
            heap = [(-len(v), p) for p, v in kids.items()]
            heapq.heapify(heap)
            n_lev, cov = 0, 0
            while heap:
                c, p = heapq.heappop(heap)
                k = kids[p] & left
                if len(k) < -c:
                    heapq.heappush(heap, (-len(k), p))
                    continue
                if len(k) <= ratio:
                    break
                left -= k
                chosen.append((p, sorted(k)))
                n_lev += 1
                cov += len(k)
            cost += n_lev * ratio
            print('parent_cover: level %d (order %d, ratio %.1f): %d parents covering %d' % (d, order - d, ratio, n_lev, cov),
                  file=sys.stderr)
    with open(a.out, 'w') as fo:
        for p, k in chosen:
            fo.write(p + ' ' + ' '.join(map(str, k)) + '\n')
    cost += len(left)
    print('parent_cover: pool %d (order %s), parents %d covering %d, direct %d, estimated speed-up %.2f'
          % (n_pool, order, len(chosen), n_pool - len(left), len(left), n_pool / cost if cost else 1.0), file=sys.stderr)


if __name__ == '__main__':
    main()
