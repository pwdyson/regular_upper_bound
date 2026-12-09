#!/usr/bin/env python3
"""window_calc.py (2026-10-29) -- the pool_filter / glue_mac window for one split, with the arithmetic shown.

Setting (pool_filter's header): an order-N graph H is split at a vertex u of degree d: A = N(u) (d vertices),
B = non-N(u) (N - 1 - d vertices). The window test on B takes T = d rows (one per A vertex) and LO:HI = the range every
vertex's final degree in H must lie in. So T:LO:HI = d:lo:hi, and d must itself lie in [lo, hi] (u is a vertex of H).

Mirrored ("A side", run when A is the big side): complement H. In the complement u has degree N - 1 - d, its
non-neighbourhood is the complement of A, every degree e becomes N - 1 - e, and omega / alpha swap (maxreg is
unchanged: complements of regular sets are regular). So the test runs on the complemented A graphs with
T:LO:HI = (N-1-d):(N-1-hi):(N-1-lo) and --omega alpha --alpha omega.

Usage: window_calc.py --omega W --alpha A [--maxreg M] --N N --degree d --lo LO --hi HI --side B|A
  LO, HI: the assumed degree range in H (e.g. from the case order: minimum degree = d gives lo = d).
Prints the derivation, then one line "PF_ARGS: --omega .. --alpha .. [--maxreg ..] --windows T:LO:HI" and one line
"INPUT: ..." describing what the test must be run on. Exit 1 (message on stderr) if the split is impossible.
"""
import argparse, sys

def calc(omega, alpha, maxreg, N, d, lo, hi, side):
    err = []
    if not (0 <= lo <= hi <= N - 1): err.append(f"degree range [{lo}, {hi}] not inside [0, {N - 1}]")
    if not (lo <= d <= hi): err.append(f"split degree {d} not in the range [{lo}, {hi}] (u is a vertex of H)")
    if not (0 <= d <= N - 1): err.append(f"degree {d} impossible at order {N}")
    if err: return None, err
    b = N - 1 - d
    lines = [f"H: order {N}, (omega, alpha) = ({omega}, {alpha}){f', maxreg {maxreg}' if maxreg else ''}; "
             f"u of degree d = {d}: |A| = {d}, |B| = {N} - 1 - {d} = {b}; all degrees in [{lo}, {hi}]"]
    if side == "B":
        T, L, Hh, om, al = d, lo, hi, omega, alpha
        lines.append(f"direct (B side): T = d = {T}, LO:HI = {lo}:{hi}")
        inp = f"order-{b} B graphs (the non-neighbourhood side), as they are"
    else:
        T, L, Hh, om, al = N - 1 - d, N - 1 - hi, N - 1 - lo, alpha, omega
        lines.append(f"mirrored (A side, complement H): T = {N} - 1 - {d} = {T}, "
                     f"LO = {N} - 1 - {hi} = {L}, HI = {N} - 1 - {lo} = {Hh}; omega, alpha swap -> ({om}, {al})")
        inp = f"complements of the order-{d} A graphs (the neighbourhood side)"
    args = f"--omega {om} --alpha {al}" + (f" --maxreg {maxreg}" if maxreg else "") + f" --windows {T}:{L}:{Hh}"
    return (lines, args, inp, (T, L, Hh, om, al)), []

def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--omega", type=int, required=True); ap.add_argument("--alpha", type=int, required=True)
    ap.add_argument("--maxreg", type=int, default=0)
    ap.add_argument("--N", type=int, required=True); ap.add_argument("--degree", type=int, required=True)
    ap.add_argument("--lo", type=int, required=True); ap.add_argument("--hi", type=int, required=True)
    ap.add_argument("--side", choices=["A", "B"], required=True)
    a = ap.parse_args()
    res, err = calc(a.omega, a.alpha, a.maxreg, a.N, a.degree, a.lo, a.hi, a.side)
    if err:
        for e in err: print(f"window_calc: {e}", file=sys.stderr)
        sys.exit(1)
    lines, args, inp, _ = res
    for l in lines: print(l)
    print(f"PF_ARGS: {args}")
    print(f"INPUT: {inp}")

if __name__ == "__main__":
    main()
