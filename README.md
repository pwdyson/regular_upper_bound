# Regular induced subgraphs of order six: programs

Programs, tests and small data for the paper

> P. W. Dyson, *Upper bounds for Ramsey numbers for regular induced subgraphs of order six*,
> arXiv:2612.14762 (2026), https://arxiv.org/abs/2612.14762

## What the programs compute

For a graph family R (R_ge6: no regular induced subgraph of order at least 6;
R_eq6: none of order exactly 6) and a target (s, t), an *(s,t)-graph* is a graph
in R with no K_s and no independent set of size t. The programs

- generate complete catalogues of (s,t)-graphs by canonical augmentation
  (`extend_range_k_i`, built as `rangeki*`);
- glue a neighbourhood A and a non-neighbourhood B of a vertex into every graph
  of a given order (`glue_mac`; `glue` is an independent second gluing program);
- refute candidate sides by the window test and the compatibility values kappa,
  kappa' (`pool_filter`, `window_core.h`, `kappa_core.h`, and the same code
  inside `extend_range_k_i`);
- check results independently (`check_clean`, `refclean`, `window_ref`,
  `vbvdel`, `rootfilter`, `triple_kappa`).

All graph files are in nauty's graph6 format, one graph per line. Canonical
forms are those of nauty's `labelg`.

## Building

Needs a C compiler with OpenMP, GNU make, Python 3, and nauty 2.9.x
(https://pallini.di.uniroma1.it/), built separately for each instruction set
used:

    make NAUTY=/path/to/nauty            \  # a plain build; also the source tree (geng.c) for geng646 / geng656
         NAUTY_AVX2=/path/to/nauty-avx2  \  # configured for AVX2
         NAUTY_SSE42=/path/to/nauty-sse42\  # configured for SSE4.2 only
         NAUTY_TLS=/path/to/nauty-tls       # configured --enable-tls (OpenMP programs)
    make geng646 geng656 extend_graphs       # the geng pruning hooks, and the original extender

Binaries go to `bin/`. `*_avx2` and `*_sse42` are the same programs built for
the two instruction sets; the distributed runs used both, and each launch first
checked that the two builds give identical output on test inputs.

## Tests

    for t in tests/test_*.sh; do bash "$t"; done

Each test prints its passes and failures and exits non-zero on a failure. Some
checks print `SKIP` with a reason (the distributed launchers and the git history
are not part of this release). Several tests compare two independent programs
(for example `glue_mac` against `glue`, or the window test against a brute-force
reference).

## Command-line conventions

- `--omega s --alpha t`: the target (s, t).
- R_eq6 versus R_ge6: `--max-k 6` checks regular induced subgraphs of order
  exactly 6 (R_eq6); without it every order >= 6 is checked (R_ge6).
- `rangeki* K IN OUT --to N ...` writes `OUT.g6` with lines `ORDER GRAPH6` for
  every saved order.
- Large runs were split into batches of input graphs and run on many machines;
  the batches are independent, so running the same command on the whole input
  (or any split of it) gives the same union of outputs. The coordinator that
  distributed the batches is not part of this release.

## Results and the commands that prove them

`COMMANDS.md` gives, for each result, its cases, the inputs of each case and the
commands run. Results are named by the paper's theorem numbers. "Fleet-scale"
means hundreds to thousands of core-hours; the paper gives the recorded totals
(Theorems 6.3, 7.1, 9.4, 11.6: about 17, 27, 12 and 6 thousand core-hours).

| Result | Main computation | Program | Scale |
|---|---|---|---|
| Theorem 3.1 and Table 3 (counts) | catalogues by canonical augmentation | `rangeki_avx2` | catalogues to order 11: hours; larger orders fleet-scale |
| Theorem 6.3 (the 324 order-19 (5,6)-graphs) | compatibility values, window screens, gluing of the pools | `pool_filter`, `glue_mac` | ~17,000 core-hours (fleet) |
| Theorem 6.4 (N_ge6(5,6) = 20) | every one-vertex extension of the 324 | `rangeki_avx2` | minutes |
| Theorem 7.1 (151,306,305 order-18 graphs) | the (delta, Delta) classes | `glue_mac`, `pool_filter`, `rangeki_avx2` | ~27,000 core-hours (fleet) |
| Corollary 7.2 | one-vertex extensions of the order-18 list with a universal vertex | `rangeki_hybrid_avx2` | part of the Theorem 8.1 runs |
| Theorem 8.1 | every two-vertex extension of the order-18 list | `rangeki_hybrid_avx2` | not recorded (none of its 13 runs kept CPU times) |
| Theorem 9.4 (N_ge6 <= 29) | canonical augmentation from the order-11 graphs with the window test | `rangekid*` builds of `extend_range_k_i` | ~12,000 core-hours (11,839 fleet, ~120 local) |
| Theorem 10.3 (N_eq6(5,6) = 27) | window screens and vertex-by-vertex searches | `pool_filter`, `rangeki_hybrid` | not recorded (24 of its 34 runs kept no CPU times) |
| Theorem 11.6 (N_eq6 <= 52) | order-25 and order-26 classifications | `rangekid*`, `glue_mac`, `pool_filter` | ~6,000 core-hours (~5,600 fleet, ~540 local) |

### Catalogues

Each catalogue starts from K1 (`data/K1/K1.g6`) or a stored order and is
extended order by order; every graph is produced exactly once by its canonical
parent. Example (the (5,5)-graphs of R_eq6 from order 11 to 25, run in batches;
orders 12-16 counted, not stored):

    bin/rangeki_avx2 6 eq6_5_5_n11.g6 out --omega 5 --alpha 5 --to 25 --save-from 17 --max-k 6 --skip-base-check

### N_ge6(5,6) = 20: no extension of the 324

    bin/rangeki_avx2 6 ge6_5_6_n19.g6 ext20 --to 20 --omega 5 --alpha 6 --skip-canonical-parent --no-min-degree-filter

The output has no order-20 graph. (Control: extending the vertex-deleted
subgraphs of the 324 gives back the 324.)

### Corollary 7.2 and Theorem 8.1: extensions of the order-18 list

Each order-18 graph H is given a vertex 0 joined to all of H (order 19), then
extended:

    python3 -I scripts/add_universal_first.py < H.g6 > H_plus_universal.g6
    bin/rangeki_hybrid_avx2 6 H_plus_universal.g6 out --to 21 --save-from 20 --omega 6 --alpha 6 --skip-base-check \
      --skip-canonical-parent --threads 1 --forbid-adj 0 --prefix-reuse --direct-ratio 128

Some parts instead glued the order-1 and order-2 non-neighbourhoods to the
complemented H with `glue_mac`; both routes and which part used which are in
COMMANDS.md.

### N_ge6 <= 29 (Theorem 9.4)

Input: the complements of all 134,671,494 order-11 (5,6)-graphs of R_ge6 (run as
four quarters). Each batch:

    bin/rangekid11_avx2 6 batch.g6 out --omega 6 --alpha 5 --to 14 --save-from 11 --skip-base-check \
      --prune-depth0 --kappa-min-at 11:14,12:14,13:14,14:14 --kappa-prune-from 11 --kappa-incremental-from 11 \
      --kappa-colour-clique --kappa-cap 20 --no-masks --window-prune 14,16 --window-L 18 --window-nested \
      --window-all-cases --window-order 29 --window-node-limit 100000 --window-end-node-limit 1000000 \
      --window-row-order degree --window-end-deletions --window-struct-root-fast --window-triple \
      --window-prune-from 11 --window-seeds --window-log @out --window-log-compact

No graph survives to order 14. The quarters used the builds `rangekid7` (q00,
q01), `rangekid9` (q02) and `rangekid10` (q03); see "Program versions" below.
The end checks left open within the node limit were closed afterwards
(`scripts/t29_ladder.sh`), and the refutation records are checked by
`scripts/verify_window_log.sh` with a second program; the commands are in
COMMANDS.md.

### N_eq6 <= 52 (Theorem 11.6)

Order 25, generic cells (minimum degree k): A = the neighbourhood of a vertex of
degree k (every order-k (4,6)-graph of R_eq6), B = its non-neighbourhood (an
order-(24-k) (5,5)-graph), window k:k:19. Example (k = 8, the B side generated
with the window test):

    bin/rangekid11_avx2 6 eq6_5_5_n10.g6 out --omega 5 --alpha 5 --to 16 --save-from 16 --skip-base-check --max-k 6 \
      --prune-depth0 --kappa-min 8 --kappa-cap 8 --kappa-prune-from 11 --window-prune 8 --window-order 25 \
      --window-L 20 --window-lo 8 --window-prune-from 11 --window-node-limit 100000 \
      --window-end-node-limit 1000000 --window-row-order degree --window-struct-root-fast --window-triple \
      --no-masks --window-log @out --window-log-compact

then `glue_mac --compute-rows` of any survivors against every A. Every cell (k =
0 to 11), the low-k route and the order-26 cases are in COMMANDS.md.

## Catalogues not stored at every order

The complete catalogues are stored at the orders listed in `DATA.md`. Three
families were too large to store at some orders; there only their counts are
given (Table 3 of the paper, and the counts files):

- (5,5)-graphs of R_ge6, orders 12-15 (1.4 to 26 billion graphs per order);
- (5,5)-graphs of R_eq6, orders 12-16 (1.9 to 85 billion graphs per order);
- (5,6)-graphs of R_ge6, orders 12-17: counted at orders 12 and 13 only (4.2 and
  101 billion graphs; these two counts are in the counts files, not in the
  paper); orders 14-17 were never generated (no result uses them);
  orders 18 and 19 are stored complete, found by gluing.

The counted orders were generated with `rangeki_avx2` from the stored order 11
by the catalogue command above, and can be generated again the same way (at the
cost of the original runs). The (5,5)-catalogue of R_eq6 was generated a second
time in a single run from order 11 to order 25 (2026-12-07): the counts at
orders 12-16 agree, and the stored orders 17-25 are identical.

## Inputs that a rerun must regenerate

Some results used intermediate inputs that are not published (they are
regenerable, and very large):

- the (5,5) B pools of orders 12-15 for the order-19 gluing (Theorem 6.3): the
  order-11 (5,5)-graphs of R_ge6 extended to order 15 with kappa pruning
  (`--prune-depth0 --kappa-min-at 12:6,13:5,14:4,15:3`); fleet-scale;
- the window-test survivors (pools) of each split, made by `pool_filter` /
  `rangekid*` from the catalogues;
- the order-25 B sides of Theorem 11.6, made by `rangekid11` from the order-10
  (5,5)-graphs of R_eq6.

What a rerun of each result regenerates first (the costs are included in the
totals of the table above, where recorded):

- Theorem 6.3: the B pools of orders 12-15 (above), then the window passes of
  COMMANDS.md (B sides of orders 9-13, A sides of orders 9, 11, 12); the A-side
  kappa' / kappa3' values of orders 13-16.
- Theorem 7.1: the window survivors of each class (COMMANDS.md); the A pools are
  the stored catalogues of orders <= 10.
- Theorem 8.1 / Corollary 7.2: nothing beyond the stored order-18 list.
- Theorem 9.4: nothing; the run starts from the stored order-11 (5,6) catalogue.
- Theorem 10.3: the B sides of degrees 14 and 15 come from the stored order-11
  (5,5) catalogue of R_eq6; the A sides are the stored eq6_4_6 catalogues of
  orders 10-16.
- Theorem 11.6: the order-25 B sides (k = 8 to 11) and the order-26 B sides
  (minimum degree 9, 10) from the stored order-10 (5,5)-graphs of R_eq6.

## Program versions

The runs used dated builds of `src/extend_range_k_i.c`, kept under new names
(`rangekid0` ... `rangekid11`) so that a running computation never had its
program replaced. This release contains only the latest source; `rangekid11`,
`rangekid10` and `rangeki` are built from it. Each build added options; the rows
marked * also changed what an existing option decides.

| Build | Date | Change | Used for |
|---|---|---|---|
| rangekid0 | 2026-10 | depth-0 rows and kappa pruning (`--prune-depth0`, `--kappa-min-at`) | kappa' of the order-13 (4,6)-graphs (Theorem 6.3) |
| rangekid1 | 2026-10-05 | `--no-masks` (output format only) | the (5,5) B pools of orders 12-15 (Theorem 6.3) |
| rangekid2 | 2026-10-17 | the window test in the extension (`--window-*`), case table, record (`--window-log`) | earlier window runs (not in the final proofs) |
| rangekid3* | 2026-10-22 | the triple memo evicts instead of skipping: verdicts exact and independent of labelling | -- |
| rangekid4, 5 | 2026-10-24/25 | `--window-struct-root(-fast)`, `--window-log-compact` (faster filters, same verdicts) | -- |
| rangekid6* | 2026-11-14 | twin-cap guard: kappa decisions above the twin-weight cap only when every weight is below it | -- |
| rangekid7 | 2026-11-15 | `--window-extremal` (a single pass for Theorem 9.4) | Theorem 9.4 quarters q00, q01 |
| rangekid8* | 2026-11-17 | option guards: a kappa threshold or case table looser than the window is refused (refuses bad runs; no verdict changes) | -- |
| rangekid9* | 2026-11-17 | a graph whose kappa search hit its node limit is window-tested and recorded (before: kept, extended, unrecorded) | Theorem 9.4 q02; Theorem 11.6 order 26, minimum degree 10 |
| rangekid10 | 2026-11-20 | window-test speed-ups (same output) | Theorem 9.4 q03; Theorem 11.6 order 26, minimum degree 9; the order-13 (5,6) count |
| rangekid11 | 2026-11-23 | `--window-lo` | Theorem 11.6 order 25 (<= 143 edges) |

The catalogues and the other extension runs (Theorem 3.1, Theorem 8.1, the eq6
work) used `rangeki` without window options, built from the source current at
the time; none of the starred changes affects a run without kappa or window
options. In `src/extend_range_k_i.c`, the twin-cap guard is reached only in the
`--kappa-min-at` branch of the extension (`g_kappa_min`) and in the window test
(`wp_test_case`). The triple memo (`window_core.h`) and the record of graphs
with a node-limited kappa search are reached only when the window test is on
(`wprune && g_wp_nd`). The option guards only refuse combinations of kappa
thresholds, case tables and window options.

How the changes affect the results:

- rangekid9: under rangekid7 (q00, q01), a graph whose kappa search hit its node
  limit was kept and extended but had no window record, so its end check was
  never made. The post-processing compares the saved graphs with the records and
  lists every such graph. q00 had 7 order-12 graphs and 2 seeds, and q01 had 172
  order-12 graphs and 1 seed. All were refuted by follow-up runs (the 7 and the
  172 by the window test; the seeds rerun with rangekid7 and rangekid9). The
  1,000-seed pilot of Theorem 9.4 gives the same 1,289 records under rangekid7
  and rangekid9.
- rangekid3 and rangekid6: every result above used a build that already had both
  changes, except the kappa pools of Theorem 6.3 (rangekid0, rangekid1). Those
  use thresholds 3 to 6, below the twin-weight cap 14, so the guard does not
  apply, and they do not use the window test. In the code, a threshold d is
  decided as before whenever d is at most the cap (`kappa_mu_exact`,
  `kappa_mu_exact_n`, and the `need > cap` test in `kinc_prefilter`). For orders
  up to 16 the cap is 14 (`kappa_mu_cap_n` lowers it only above order 16), and
  the pools' thresholds are `--kappa-min-at 12:6,13:5,14:4,15:3`.
- Each new build was checked by the regression tests (the tests in this release
  include those added with each change, e.g. `test_window_kappa_limited.sh`,
  `test_window_l18_guards.sh`, `test_extend_twincap_guard.sh`), and the avx2 and
  sse4.2 builds were compared on the Theorem 9.4 pilot seeds.

The released source was checked against the builds the runs used. Samples of
each run's own input (three blocks of 50 graphs: the start, the middle and the
end of the input) were run with the run's own options, by the run's build and by
`rangekid11` built from this release. Their outputs, window records included,
are identical for every build in the table: rangekid0 (1,061 lines), rangekid7,
rangekid9 and rangekid10 (the order-29 quarters: 1,139, 182 and 208 lines),
rangekid10 and the order-26 run's build (104,900 and 38,968), and the rangekid11
build of the order-25 runs (k = 8 to 11: 241,098 to 11,425 lines). For the
order-15 pools of Theorem 6.3 the run's build was not kept: all 2,222 lines the
release build writes at orders 12 to 15 are in the stored pools.

The other programs were checked in the same way. First, every build of
`glue_mac`, `pool_filter` and `rangeki_hybrid` behind a final proof was
identified exactly: rebuilt from the dated source it was built from, it is
byte-identical to the run's recorded binary (sha256). The gcc builds are
deterministic, so this pins down the source of each run. The runs on a macOS
host kept their source files instead; these are identical to the dated sources
below. Then each build was compared with the build from this release on
150-graph samples (the start, the middle and the end of the run's input, with
the run's options), comparing every verdict line (PASS, PRUNE and UNKNOWN alike)
or every output graph.

| Program | Source dates | Used for | Comparison with this release |
|---|---|---|---|
| `glue_mac` | 2026-10-07, 10-15, 10-16 (two), 10-30 (two), 10-31, 11-03, 11-07 | Theorem 6.3 window passes and gluings, Theorem 7.1 delta 6-9, Theorem 10.3 degrees 10-16, Theorem 11.6 cells | identical: the 136 completions of the Theorem 6.3 delta = 3 gluing for the six builds of the Theorem 6.3 / Theorem 7.1 / Theorem 10.3 gluings; the other three on the Theorem 7.1 delta 7-9 window gluings and the Theorem 10.3 degree-12 screen |
| `pool_filter` (the runs' `pool_filter2`, `pool_filter3` are builds of `src/pool_filter.c`) | 2026-10-11, 10-26, 10-30 (three), 11-03, 11-07 (three), 11-12, 11-16, 11-21 | Theorem 6.3 window screens, Theorem 7.1 delta 6-9, Theorem 10.3 degrees 10-16 and the degree sets, Theorem 9.4 open ends, Theorem 11.6 low-k cells and the 12-regular screen | identical verdicts in 22 cases covering every build |
| `rangeki_hybrid` | 2026-11-02 (`src/rangeki_hybrid.c` is that file, byte for byte, under a new name) | every Theorem 8.1 search, the Corollary 7.2 route, every Theorem 10.3 vertex-by-vertex search | identical: 136,813 lines with the Theorem 10.3 options, 10,923,838 lines with the Theorem 8.1 options |
| `glue` | 2026-10-06 | the Theorem 11.6 cells k <= 6 | identical: the 74 completions of the Theorem 6.3 delta = 2 gluing |

The certificates of these checks (inputs and their md5, commands, binary hashes,
per-case results) are kept with the runs' records; the Theorem 11.6 k = 6 gluing
itself (about 16 core-hours per build, no completions) was not repeated.

## Data

See `DATA.md` (sizes, line counts, md5 checksums). Files under 50 MB are in this
repository, uncompressed; every data file is archived, compressed, at Zenodo,
https://doi.org/10.5281/zenodo.24970318. A sample of the 49,871,540 graphs of
order 20 of the earlier paper (Dyson and McKay) is at
https://users.cecs.anu.edu.au/~bdm/data/ramsey.html.

## Licence and citation

GPL-3.0-or-later (`COPYING`). To cite, see `CITATION.cff`.
