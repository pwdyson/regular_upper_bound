#!/usr/bin/env python3
"""edge_glue_ref.py -- Python reference for src/edge_glue.c (2026-11-15). The glue functions are copied from Fable's prototype
(runs/fable_eq27_close_20261115_113935/edge_glue_sample.py: dec, comp, patterns, extend; closure_glue.py: glue10, glue15), with one
change: extend() also returns its node count. Reads edge_glue --glues lines (C run with --py-degree, the prototype's degree rule)
and recomputes each glue: verdict and node count must be equal (UNK only where both hit the cap).
Usage: python3 -I edge_glue_ref.py GLUES_FILE CAP DEGCAP [MAXLINES]
Output: one line per glue "agree|DISAGREE C=<verdict>/<nodes> PY=<verdict>/<nodes>", then "ref: N agree, M disagree".
"""
import sys, itertools
import numpy as np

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

C5 = {}; C4 = {}
def combs(n, k, cache):
    if n not in cache: cache[n] = np.array(list(itertools.combinations(range(n), k)), dtype=np.int64).reshape(-1, k)
    return cache[n]

def patterns(adj):
    n = len(adj); M = np.zeros((n, n), dtype=np.int64)
    for i in range(n):
        for j in range(n): M[i, j] = adj[i] >> j & 1
    mc = []; mnc = []
    f = combs(n, 4, C4)
    if len(f):
        e = sum(M[f[:, i], f[:, j]] for i in range(4) for j in range(i + 1, 4))
        k4 = f[e == 6]
        if len(k4): mc.append((1 << k4).sum(1)); mnc.append(np.zeros(len(k4), dtype=np.int64))
    f = combs(n, 5, C5)
    if len(f):
        d = np.stack([sum(M[f[:, i], f[:, j]] for j in range(5) if j != i) for i in range(5)], 1)
        bit = 1 << f
        for r in range(6):
            lo = d == r - 1; hi = d == r
            ok = (lo | hi).all(1) & (lo.sum(1) == r)
            if ok.any(): mc.append((bit * lo)[ok].sum(1)); mnc.append((bit * hi)[ok].sum(1))
    if not mc: return np.zeros(0, dtype=np.int64), np.zeros(0, dtype=np.int64)
    return np.concatenate(mc), np.concatenate(mnc)

class Cap(Exception): pass
def extend(adj, plan, cap, degcap=15):
    nodes = [0]
    def rec(adj, i):
        if i == len(plan): return True
        nodes[0] += 1
        if nodes[0] > cap: raise Cap()
        must, free = plan[i](len(adj))
        mc, mnc = patterns(adj)
        c = np.array([must | sum(1 << free[j] for j in range(len(free)) if s >> j & 1) for s in range(1 << len(free))], dtype=np.int64)
        if len(mc):
            bad = (((c[:, None] & mc[None, :]) == mc[None, :]) & ((c[:, None] & mnc[None, :]) == 0)).any(1)
            c = c[~bad]
        z = len(adj)
        for m in c.tolist():
            if degcap > 0 and any(bin(adj[v]).count('1') >= degcap for v in range(z) if m >> v & 1): continue
            na = [adj[v] | (1 << z if m >> v & 1 else 0) for v in range(z)] + [m]
            if rec(na, i + 1): return True
        return False
    try: r = 'YES' if rec(adj, 0) else 'NO'
    except Cap: r = 'UNK'
    return r, nodes[0]

def glue10(A, a, K, w, sigma, cap, degcap):
    dA = len(A); adj = [sum(1 << (v + 1) for v in range(dA))] + [1 | (A[v] << 1) for v in range(dA)]
    link = [v for v in range(dA) if A[a] >> v & 1]; P = [v for v in range(dA) if v != a and not (A[a] >> v & 1)]
    Q = [v for v in range(len(K)) if v != w and not (K[w] >> v & 1)]; inv = {sigma[l]: l for l in link}
    plan = []
    for qi, q in enumerate(Q):
        def step(n, qi=qi, q=q):
            must = 1 << (a + 1)
            for kv, l in inv.items():
                if K[q] >> kv & 1: must |= 1 << (l + 1)
            for qj in range(qi):
                if K[q] >> Q[qj] & 1: must |= 1 << (dA + 1 + qj)
            return must, [p + 1 for p in P]
        plan.append(step)
    return extend(adj, plan, cap, degcap)

def glue15(A, a, B, emb, cap, degcap):
    # emb: A's P-vertex -> B vertex (C's form); the prototype's (S, sigma) has sigma: B vertex -> A vertex
    dA = len(A); adj = [sum(1 << (v + 1) for v in range(dA))] + [1 | (A[v] << 1) for v in range(dA)]
    link = [v for v in range(dA) if A[a] >> v & 1]
    sigma = {b: x for x, b in emb.items()}; S = sorted(sigma); R = [v for v in range(len(B)) if v not in sigma]
    plan = []
    for ri, r in enumerate(R):
        def step(n, ri=ri, r=r):
            must = 0
            for s in S:
                if B[r] >> s & 1: must |= 1 << (sigma[s] + 1)
            for rj in range(ri):
                if B[r] >> R[rj] & 1: must |= 1 << (dA + 1 + rj)
            return must, [l + 1 for l in link]
        plan.append(step)
    return extend(adj, plan, cap, degcap)

def field(toks, key):
    for t in toks:
        if t.startswith(key + '='): return t[len(key) + 1:]
    return None

def main():
    path, cap, degcap = sys.argv[1], int(sys.argv[2]), int(sys.argv[3]); maxl = int(sys.argv[4]) if len(sys.argv) > 4 else 10 ** 9
    agree = dis = 0
    for k, line in enumerate(open(path)):
        if k >= maxl: break
        toks = line.split()
        kind = 'G10' if 'G10' in toks else 'G15'
        cv = 'YES' if 'YES' in toks else 'UNK' if 'UNK' in toks else 'NO'
        cn = int(field(toks, 'nodes'))
        A = dec(field(toks, 'A')); a = int(field(toks, 'a'))
        if kind == 'G10':
            K = dec(field(toks, 'K')); w = int(field(toks, 'w'))
            sig = {int(p.split('>')[0]): int(p.split('>')[1]) for p in field(toks, 'sigma').split(',') if p}
            pv, pn = glue10(A, a, K, w, sig, cap, degcap)
        else:
            B = dec(field(toks, 'B'))
            emb = {int(p.split('>')[0]): int(p.split('>')[1]) for p in field(toks, 'emb').split(',') if p}
            pv, pn = glue15(A, a, B, emb, cap, degcap)
        ok = (cv == pv and (cv == 'UNK' or cn == pn))
        agree += ok; dis += not ok
        print('%s %s C=%s/%d PY=%s/%d' % ('agree' if ok else 'DISAGREE', kind, cv, cn, pv, pn), flush=True)
    print('ref: %d agree, %d disagree' % (agree, dis))
    sys.exit(1 if dis else 0)

if __name__ == '__main__': main()
