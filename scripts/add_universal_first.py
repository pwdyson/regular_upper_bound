#!/usr/bin/env python3
# add_universal_first.py -- released copy (2026-12-08) of the run-directory script of the route-2 runs of Theorem 8.1 / Corollary 7.2
# (runs/n18_d*_to_66_n20_n21_*/add_universal_first.py, one md5 in every run). Usage: add_universal_first.py < H.g6 > H_u.g6
# Test: tests/test_add_universal_first.sh (nauty addptg -c and delptg -v0 as references).
# Reads order-n g6 lines (one field) on stdin, writes each graph with a new vertex 0 joined to all n vertices (old vertex
# i becomes i + 1), order n + 1: u first, for --forbid-adj 0. g6's upper triangle is column-wise (column j: the bits
# (i, j), i < j), so the new column j + 1 is '1' (the edge to u) followed by the old column j.
import sys
out = sys.stdout.write
for line in sys.stdin:
    s = line.split()[0]; n = ord(s[0]) - 63
    if n > 61: sys.exit("order too large")
    b = ''.join(format(ord(c) - 63, '06b') for c in s[1:])
    cols, p = [], 0
    for j in range(n): cols.append('1' + b[p:p + j]); p += j
    bits = ''.join(cols); bits += '0' * (-len(bits) % 6)
    out(chr(n + 64) + ''.join(chr(63 + int(bits[i:i + 6], 2)) for i in range(0, len(bits), 6)) + '\n')
