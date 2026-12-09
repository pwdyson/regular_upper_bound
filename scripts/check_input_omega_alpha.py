#!/usr/bin/env python3
"""check_input_omega_alpha.py FILE OMEGA ALPHA [--sample N] (2026-11-23, the user: "add the K5/I5 preflight check to the
launchers").

Preflight for runs that pass --skip-base-check: the input graphs must have no K_OMEGA and no I_ALPHA (the run's own
--omega / --alpha), else the run silently tests the wrong graphs -- the 2026-11-23 D = 11 pilot and the 2026-11-14 extremal
sample fed the ge6_5_6 catalogue (no K5, no I6) as B = non-N(v) (no I5): its complement was meant (JOURNAL 2026-11-23).

A wrong orientation is a whole-file error that shows in a large share of the graphs (70 / 552 at order 9), so an evenly spread
sample is enough: N lines (default 2000), one at a jittered byte offset in each of N equal strides (fixed seed; seek, skip to
the next line start), so a file of
any size is checked in constant time and memory, never scanned. Files with at most N lines are checked completely.
Prints one line "checked C of ~T graphs (sample|all): K_OMEGA in X, I_ALPHA in Y" and exits 0 if X = Y = 0, else 1
(2 on a usage or format error). The first token of each line is the g6 string (window logs / tagged lines allowed).
Test: tests/test_check_input_omega_alpha.sh.
"""
import os
import random
import sys


def parse_g6(s):
    if s.startswith('>>graph6<<'):
        s = s[10:]
    if not s or s[0] == '~':
        raise ValueError('order > 62 or empty')
    n = ord(s[0]) - 63
    adj = [0] * n
    bit = 0
    data = s[1:]
    for j in range(1, n):
        for i in range(j):
            byte = bit // 6
            if byte >= len(data):
                raise ValueError('short g6')
            if (ord(data[byte]) - 63) >> (5 - bit % 6) & 1:
                adj[i] |= 1 << j
                adj[j] |= 1 << i
            bit += 1
    return n, adj


def has_clique(adj, cand, need):
    """a clique of size `need` inside the vertex set cand (bitmask)"""
    if need == 0:
        return True
    if bin(cand).count('1') < need:
        return False
    while cand:
        v = cand.bit_length() - 1
        cand &= ~(1 << v)
        if has_clique(adj, cand & adj[v], need - 1):
            return True
        if bin(cand).count('1') < need:
            return False
    return False


def sample_lines(path, n):
    size = os.path.getsize(path)
    with open(path, 'rb') as f:
        head = f.read(1 << 20)
        if head.count(b'\n') <= n and len(head) == size:   # small file: every line
            return [l for l in head.decode().split('\n') if l.strip()], 'all', None
        lines, last = [], -1
        rng = random.Random(1)                                # fixed seed: the same sample every run
        for k in range(n):
            lo, hi = size * k // n, size * (k + 1) // n       # one offset per stride, jittered (no aliasing with
            off = rng.randrange(lo, max(lo + 1, hi))          # periodic files)
            f.seek(off)
            if off > 0:
                f.readline()                                  # skip to the next line start
            pos = f.tell()
            if pos <= last or pos >= size:
                continue
            line = f.readline().decode()
            last = pos
            if line.strip():
                lines.append(line)
        avg = size / max(1, sum(len(l) for l in lines) / max(1, len(lines)))
        return lines, 'sample', int(avg)


def main(argv):
    args = [a for a in argv[1:]]
    sample = 2000
    if '--sample' in args:
        i = args.index('--sample')
        try:
            sample = int(args[i + 1])
        except (IndexError, ValueError):
            print('usage: check_input_omega_alpha.py FILE OMEGA ALPHA [--sample N]'); return 2
        del args[i:i + 2]
    if len(args) != 3 or sample < 1:
        print('usage: check_input_omega_alpha.py FILE OMEGA ALPHA [--sample N]'); return 2
    path = args[0]
    try:
        omega, alpha = int(args[1]), int(args[2])
    except ValueError:
        print('OMEGA and ALPHA must be numbers'); return 2
    if not os.path.isfile(path) or os.path.getsize(path) == 0:
        print(f'FAIL: no input {path}'); return 2
    lines, mode, total = sample_lines(path, sample)
    xk = xi = c = 0
    for line in lines:
        tok = line.split()[0]
        if tok in ('DONE', 'COUNT', 'STATS'):
            continue
        try:
            n, adj = parse_g6(tok)
        except ValueError as e:
            print(f'FAIL: bad g6 line ({e}): {tok[:40]}'); return 2
        full = (1 << n) - 1
        cadj = [(~adj[v]) & full & ~(1 << v) for v in range(n)]
        c += 1
        xk += has_clique(adj, full, omega)
        xi += has_clique(cadj, full, alpha)
    tot = c if mode == 'all' else f'~{total}'
    print(f'checked {c} of {tot} graphs ({mode}): K{omega} in {xk}, I{alpha} in {xi}')
    return 0 if c > 0 and xk == 0 and xi == 0 else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
