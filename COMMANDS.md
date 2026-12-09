# Commands, by result

For each result of the paper: its cases, the inputs of each case, and the
commands that were run. Commands are given as they were run on each batch of
input graphs (see README, "Command-line conventions"); file names are the inputs
described in the same row.

Notation: a window screen `wD:L:H` is the window test with `--window D:L:H` in
the step scripts (`--windows D:L:H` in `pool_filter` itself, which reads rows
from `glue_mac --list-rows`): the vertex of the split has degree D and every
degree of the target is in [L, H]; `A` is the neighbourhood and `B` the
non-neighbourhood of the split vertex u; "mirrored" means the split is done in
the complement (the target (5,6) becomes (6,5)).

## Theorem 6.3: the order-19 (5,6)-graphs of R_ge6 are exactly the 324

Every degree of an order-19 witness is in [2, 16] (Section 6 of the paper). Each
case splits at a vertex of the extreme degree named, screens the sides, and
glues every remaining A with every remaining B with `glue_mac --compute-rows`,
every degree of the completed graph in [lo, hi]. The union of the completions of
all cases is the 324.

| Case | A (neighbourhoods) | B (non-neighbourhoods) | Completions |
|---|---|---|---|
| Delta = 16, [2,16], mirrored | 7 order-16 (4,6)-graphs with kappa' >= 2 | the 2 order-2 (5,5)-graphs | 9 |
| Delta = 15 | 189 order-15 A with kappa' >= 3 | the 4 order-3 (5,5)-graphs | 50 |
| Delta = 14 | 260 order-14 A with kappa3' >= 4 | the 11 order-4 (5,5)-graphs | 99 |
| Delta = 13, part 1 | 6,634 order-13 A with kappa' >= 6, kappa3' >= 5 | the 32 order-5 (5,5)-graphs | 42 |
| Delta = 13, kappa' = 5 | 14,952,027 order-13 A | the 32 order-5 (5,5)-graphs | 86 (8 also found by part 1: the Delta = 13 row of the paper has 120) |
| delta = 2, [2,12] | the 2 order-2 (4,6)-graphs | the 30 order-16 (5,5)-graphs with kappa >= 2 | 11 |
| delta = 3, [3,12] | the 4 order-3 (4,6)-graphs | the 2,336 order-15 B (pool) | 24 |
| delta = 4, [4,12] | the 10 order-4 (4,6)-graphs | the 1,165,190 order-14 B (pool) | 11 |
| delta = 5, [5,12] | the 29 order-5 (4,6)-graphs | 13,988,649 order-13 B passing w5:5:12 | 0 |
| Delta = 12, delta >= 6, [6,12], mirrored | the 138 order-6 (5,5)-graphs, complemented | 5,362,632 order-12 A passing w6:6:12, complemented | 0 |
| delta = 6, Delta <= 11, [6,11] | the 113 order-6 (4,6)-graphs | 14,716,541 order-12 B passing w6:6:11 | 0 |
| Delta = 11, delta >= 7, [7,11], mirrored | the 858 order-7 (5,5)-graphs, complemented | 814,667 order-11 A passing w7:7:11, complemented | 0 |
| delta = 7, Delta <= 10, [7,10] | the 620 order-7 (4,6)-graphs | 2,497,250 order-11 B passing w7:7:10 | 0 |
| delta = 8, Delta <= 10, [8,10] | the 5,170 order-8 (4,6)-graphs | 754,071 order-10 B passing w8:8:10 | 0 |
| delta = 9, Delta <= 10, [9,10] | 17,722 order-9 A passing w9:8:9 | 93,857 order-9 B passing w9:9:10 | 0 |

The B pools of orders 12 to 15 are the order-11 (5,5)-graphs of R_ge6 extended
with kappa pruning (README, "Inputs that a rerun must regenerate"):

    bin/rangeki_avx2 6 ge6_5_5_n11.g6 pool --omega 5 --alpha 5 --to 15 --save-from 12 --skip-base-check \
      --prune-depth0 --kappa-min-at 12:6,13:5,14:4,15:3 --kappa-prune-from 12 --no-masks

The kappa' values of the A sides (orders 13 to 16), for example at order 15:

    bin/pool_filter --kappa --complement-input --mu-cap 14 --omega 6 --alpha 5 --node-limit 50000000 < A_masks.txt

kappa3' (Delta = 14, and Delta = 13 part 1) is `bin/triple_kappa --omega 6
--alpha 5 --complement-input` (as `bin/kappa34 --complement-input --report-min
5` on order 13) on the A graphs that pass the kappa' cut.

**Window screens.** Every screen ran `scripts/window_rows_step.sh` on batches of
its input (depth-0 rows by `glue_mac --list-rows`, then `pool_filter
--windows`), node limit 5,000,000; a graph is kept if the window gives PASS or
UNKNOWN. B sides are tested at target (5,6); A sides complemented, at target
(6,5):

    scripts/window_rows_step.sh 6 batch.g6 out --omega 5 --alpha 6 --node-limit 5000000 --window T:LO:HI   # B sides
    scripts/window_rows_step.sh 6 batch.g6 out --omega 6 --alpha 5 --node-limit 5000000 --window T:LO:HI   # A sides

| Pool (table row) | Input | Windows in the same run |
|---|---|---|
| order-13 B, w5:5:12 (delta = 5) | the order-13 B pool (kappa >= 5) | 6:4:12, 5:5:12 |
| order-12 A, w6:6:12 (Delta = 12) | all ge6_4_6_n12, complemented | 7:7:12, 6:6:12 |
| order-12 B, w6:6:11 (delta = 6) | the order-12 B pool, first screened by its one-vertex deletions (below) | 7:7:10, 6:6:11 |
| order-11 A, w7:7:11 (Delta = 11) | ge6_4_6_n11 complemented, lines 5,000,001 to the end | 8:8:12, 7:6:12, 7:7:11 |
| (same) | lines 1 to 5,000,000: first 7:7:12 (with 8:8:12 and 7:6:12), then the graphs kept at 7:7:12 | 7:7:11 |
| order-11 B, w7:7:10 (delta = 7) | all ge6_5_5_n11 | 8:8:10, 7:6:10, 7:7:10, 6:5:11 |
| order-10 B, w8:8:10 (delta = 8) | all ge6_5_5_n10 | 8:8:10 |
| order-9 A, w9:8:9 (delta = 9) | all ge6_4_6_n9, complemented | 9:8:9 |
| order-9 B, w9:9:10 (delta = 9) | all ge6_5_5_n9 | 9:9:10 |

The windows other than the row's own are for order 20 (no witness; not a result
of this paper) or are deletion screens. A graph pruned at 7:7:12 is pruned at
7:7:11, since [7,11] lies inside [7,12]. The order-10 B screen ran as `glue_mac
--omega 5 --alpha 6 --list-rows part | pool_filter --windows 8:8:10 --omega 5
--alpha 6 --node-limit 5000000` on four parts, which is the same computation.

The order-12 B pool was first screened by its one-vertex deletions: a graph is
kept only if every one of its deletions is in the order-11 set kept at 6:5:11,
the window relaxed by one (a graph that fits the split has every deletion
fitting it with the window relaxed by one) (`scripts/deletion_screen_parallel.sh
8 size_12.g6 pass_6_5_11.g6 survivors.g6`, `bin/deletion_screen`; test
`tests/test_deletion_screen.sh`).

**Gluing.** Every row is `glue_mac --compute-rows` of every A with every B at
the row's window, `--lo LO --hi HI`. For the rows run on several machines, each
batch of B graphs was glued against the whole A pool (the worker form `glue_mac
6 B_batch.g6 out --a-pool A.g6 ...`). For the rows marked "cover", `--parents
cover.txt` gives a covering of the A pool made by `scripts/parent_cover.py
--level 2:X --level 1:Y A.g6 cover.txt`:

| Row | Command (target; window; A side; B side) |
|---|---|
| Delta = 16, 15, 14 | `glue_mac --omega 6 --alpha 5 --lo 18-Delta --hi 16 --compute-rows Ap.g6 Bp.g6`: Ap = complemented ge6_5_5_n(18-Delta), Bp = complemented A pool |
| Delta = 13, both parts | `glue_mac --omega 6 --alpha 5 --lo 5 --hi 16 --compute-rows Ap.g6 Bp.g6` (Ap = complemented ge6_5_5_n5; the kappa' = 5 part in chunks of Bp) |
| delta = 2, 3, 4 | `glue_mac --omega 5 --alpha 6 --lo delta --hi 12 --compute-rows ge6_4_6_n<delta>.g6 B.g6` |
| delta = 5 | `glue_mac --omega 5 --alpha 6 --lo 5 --hi 12 --compute-rows --no-forward-check --no-bulk-triples ge6_4_6_n5.g6 B13_pool.g6` |
| Delta = 12 | `glue_mac 6 B_batch.g6 out --omega 6 --alpha 5 --a-pool B6_complements.g6 --no-forward-check --no-bulk-triples --lo 6 --hi 12 --compute-rows` (B: complemented A12 pool) |
| delta = 6 | `glue_mac 6 B_batch.g6 out --omega 5 --alpha 6 --a-pool ge6_4_6_n6.g6 --lo 6 --hi 11 --compute-rows` |
| Delta = 11 | `glue_mac 6 B_batch.g6 out --omega 6 --alpha 5 --a-pool B7_complements.g6 --parents cover.txt --lo 7 --hi 11 --compute-rows`; cover 2:36 / 1:5.8 |
| delta = 7 | `glue_mac 6 B_batch.g6 out --omega 5 --alpha 6 --a-pool ge6_4_6_n7.g6 --parents cover.txt --lo 7 --hi 10 --compute-rows`; cover 2:51 / 1:8.3 |
| delta = 8 | `glue_mac 6 B_batch.g6 out --omega 5 --alpha 6 --a-pool ge6_4_6_n8.g6 --parents cover.txt --lo 8 --hi 10 --compute-rows`; cover 2:51 / 1:8.3 |
| delta = 9 | `glue_mac --omega 5 --alpha 6 --lo 9 --hi 10 --compute-rows --parents cover.txt A9_pool.g6 B9_part.g6`; cover 2:40 / 1:6.4 |

`--no-forward-check --no-bulk-triples` only change the speed: the outputs agree
on samples (2026-10-16). Completions of the mirrored rows are complemented back,
then put in canonical form (nauty `labelg`) and compared with the 324.

## Theorem 7.1: the 151,306,305 order-18 (5,6)-graphs

Every order-18 witness falls in at least one class by its minimum degree delta
and maximum degree Delta (Table n18 of the paper). Each class is found
completely; the lists are disjoint after restricting each to its class, and
their union is the order-18 list (`ge6_5_6_n18.g6`, called
`ge6_5_6_n18_all_known_Csort.g6` in the run records; checked: each part sorted,
no line in two parts, the merged list equal to the union).

| Class | Method | Witnesses |
|---|---|---|
| delta <= 1 | construction: delta = 0: H + K1 for every order-17 (5,5)-graph H; delta = 1: every (order-16 (5,5)-graph B, admissible row) pair | 2,482,158 |
| delta >= 2, Delta = 14, 15, 16, 17 | split at a vertex of degree Delta, mirrored: A the order-Delta (4,6)-graphs with kappa'(A) >= 17 - Delta, every B of order 17 - Delta; `glue_mac` window [0, Delta] (in the complement [17 - Delta, 17]); for Delta = 17, B is empty and the witnesses are the 14 order-17 (4,6)-graphs with a vertex joined to all of them | 15,846,642 / 1,752,287 / 49,242 / 14 (with delta <= 1 included: 15,917,184 / 1,755,248 / 49,280 / 14) |
| delta >= 2, Delta = 13 | mirrored split at Delta: B side of order 4 (complemented), A = the order-13 neighbourhoods with kappa'(A) >= 4; window 4:4:15 | 49,262,597 |
| delta >= 2, Delta = 12 | the same with no kappa' screen: all order-12 A, B of order 5; window 5:5:15 | 62,771,378 |
| delta >= 2, Delta = 11 | the same with no kappa' screen: all order-11 A, B of order 6; window 6:6:15 | 18,761,313 |
| Delta <= 8 | Delta <= 5: extension with every degree capped at 5 dies at order 15; Delta = 6, 7, 8: split at Delta, every order-(17 - Delta) B through w Delta:2:Delta, survivors glued | 0 |
| delta = 2, 3, 4, 5, Delta <= 10 | split at delta: A = every order-delta (4,6)-graph, B of order 17 - delta grown with the window test from order 11 (`--window-from`), glued | 198,688 / 167,661 / 14,312 / 13 |
| delta = 6, Delta <= 10 | split at delta, window 6:6:10, glued against the order-6 A pool | 0 |
| delta = 7, 8, 9, Delta <= 10 | split at delta, window and gluing by `window_glue_step.sh` against the order-delta A pool | 0 |

Commands, per batch of side graphs. The step scripts (`scripts/*_step.sh`, each
with its test) take `<k> <batch.g6> <out_base>` and the options shown:
`window_glue_step.sh` runs the window test (`pool_filter`) and glues each
survivor (`glue_mac`) against the `--glue-pool`; `ext_window_step.sh` first
grows each batch graph to the side's order under the window test
(`--window-from` onwards), then does the same.

    # Delta = 14, 15, 16 (mirrored, target (6,5)): the complemented order-(17 - D) B with every complemented A
    # of order D, window [17 - D, 17] in the complement (= [0, D])
    bin/glue_mac --omega 6 --alpha 5 --lo 17-D --hi 17 --compute-rows Bc_17-D.g6 Ac_D_part.g6

    # Delta = 13 (the A pool screened by kappa' >= 4)
    scripts/window_glue_step.sh 6 batch.g6 out --omega 6 --alpha 5 --mu-window --demand-bounds --struct-root \
      --kappa-min 4 --glue-aut-break --window 4:4:15 --glue-lo 4 --glue-hi 15 --glue-pool b4c.g6
    # Delta = 12 and Delta = 11 (no kappa' screen)
    scripts/window_glue_step.sh 6 batch.g6 out --omega 6 --alpha 5 --node-limit 1000000 --mu-window --demand-bounds \
      --triple-prop --quad-window --window 5:5:15 --glue-lo 5 --glue-hi 15 --glue-pool b5c.g6
    scripts/window_glue_step.sh 6 batch.g6 out --omega 6 --alpha 5 --node-limit 1000000 --mu-window --demand-bounds \
      --triple-prop --quad-window --glue-aut-break --window 6:6:15 --glue-lo 6 --glue-hi 15 --glue-pool b6c.g6

    # Delta = 7 (Delta = 6, 8 alike)
    scripts/window_glue_step.sh 6 batch.g6 out --omega 5 --alpha 6 --node-limit 1000000 --mu-window \
      --demand-bounds --triple-prop --quad-window --a-degrees --struct-root-fast --window 7:2:7 \
      --glue-lo 2 --glue-hi 7 --glue-pool ge6_4_6_n7.g6

    # delta = 2 (3, 4, 5 alike: --case d, --window-from 13, 12, 11, the order-d A pool)
    scripts/ext_window_step.sh 6 batch.g6 out --omega 5 --alpha 6 --node-limit 1000000 --mu-window \
      --demand-bounds --triple-prop --quad-window --glue-aut-break --case 2 --target-order 18 --max-degree 10 \
      --window-from 14 --ext-omega 5 --ext-alpha 5 --glue-lo 2 --glue-hi 10 --glue-pool ge6_4_6_n2.g6

    # delta = 7: B = all 3,233,572 ge6_5_5_n10, A = all 620 ge6_4_6_n7
    scripts/window_glue_step.sh 6 batch.g6 out --omega 5 --alpha 6 --node-limit 1000000 --mu-window \
      --demand-bounds --struct-root --window-log --window 7:7:10 \
      --glue-pool apool7.g6 --glue-parents apool7.cov --glue-lo 7 --glue-hi 10

    # delta = 8 (B = 142,939 ge6_5_5_n9; A = 5,170 ge6_4_6_n8) and delta = 9 (B = 8,784 ge6_5_5_n8;
    # A = the 6,093 ge6_4_6_n9 whose complement passes 8:7:8): window d:d:10
    scripts/window_glue_step.sh 6 batch.g6 out --omega 5 --alpha 6 --node-limit 100000 --mu-window \
      --demand-bounds --triple-prop --quad-window --window-log --window 8:8:10 \
      --glue-pool apool8.g6 --glue-parents apool8.cov --glue-lo 8 --glue-hi 10

`apoolD.cov` is the parent cover of the A pool, `scripts/parent_cover.py --ratio
1 apoolD.g6 apoolD.cov`. The node limit only decides how much the window test
settles before gluing (an UNKNOWN B is glued): the runs adjusted it per batch
between 1e5 and 4e6 for speed. delta = 8's A pool is all of ge6_4_6_n8: its
window 9:7:9 keeps every graph.

The delta <= 1 class is built, not searched (`scripts/n18_delta01_build.py`,
test `tests/test_n18_delta01_build.sh`):

    python3 scripts/n18_delta01_build.py d0 ge6_5_5_n17.g6 17 > d0.g6          # u isolated
    glue_mac --omega 5 --alpha 6 --list-rows ge6_5_5_n16.g6 > rows16.txt
    python3 scripts/n18_delta01_build.py d1 rows16.txt 16 > d1.g6              # u of degree 1
    cat d0.g6 d1.g6 | labelg -q | LC_ALL=C sort -u > delta01.can                 # 2,482,158 graphs
    bin/check_clean delta01.can --k 6 --omega 5 --alpha 6                        # all clean

Each class's output was canonicalised (`labelg`), deduplicated, and checked with
`bin/check_clean --k 6 --omega 5 --alpha 6` (every graph is a witness).

Delta <= 5: the 311,490 order-10 (5,6)-graphs with maximum degree <= 5, extended
with every degree capped at 5 (the cap is hereditary, so this finds every
witness with Delta <= 5), give 1,025,696 graphs at order 11, 863,550 at 12,
42,818 at 13, 8 at 14 and none at 15 (43 s; rerun with the release build
2026-12-08, same counts):

    cut -d' ' -f1 ge6_5_6_n10.g6 | pickg -q -D0:5 > s10.g6
    bin/rangeki_avx2 6 s10.g6 out --omega 5 --alpha 6 --to 18 --max-deg 5 --max-nondeg 17 --skip-base-check

**Check: the list is closed under deleting a vertex and re-extending**
(2026-12-08; the closure check of McKay-Radziszowski). `scripts/closure_step.sh`
takes a slice of the list, deletes each vertex of each graph
(`scripts/g6_deletions.py`), canonicalises and deduplicates the order-17 graphs,
extends each by one vertex in every way with `rangeki_avx2 ...
--skip-canonical-parent --no-min-degree-filter` (no canonicity or degree
filter), and looks the order-18 children up in the whole list. Any child not in
the list is printed as `MISSING`. Any graph of the slice that is not among the
children is printed as `NOTREGEN`, which is a self-check. The list was run in
1,514 slices of 100,000 lines (estimated beforehand at about 1,300 core-hours),
with no `MISSING` and no `NOTREGEN` line. `closure_step.sh` needs
`rangeki_avx2`, `labelg` and `g6_deletions.py` in its own directory, and the
list sorted with `LC_ALL=C sort`:

    split -l 100000 -d -a 4 ge6_5_6_n18.g6 slice_
    for s in slice_*; do
      bash closure_step.sh 6 $s out_$s --omega 5 --alpha 6 --list ge6_5_6_n18.g6
    done
    cat out_slice_*.g6 | grep -c -E '^(MISSING|NOTREGEN)'    # 0

## Theorem 8.1 and Corollary 7.2: (6,6)-graphs of orders 20 and 21 with a vertex of degree 18 or 19

An order-21 (6,6)-graph with a vertex v of degree 18 has N(v) an order-18
(5,6)-graph H and a non-neighbourhood of order 2; one of order 20 with Delta =
18 or 19 has N(v) of order 18 or 19 and a non-neighbourhood of order 1 or 0. So
every such graph is an extension of some H (from the order-18 list, Theorem 7.1)
with a vertex 0 joined to all of H, by one or two vertices not joined to 0. The
runs were split by the maximum degree of H (14-17, 12-13, 11, <= 10 by minimum
degree), and each part used one of two equivalent routes:

    # route 1 (the earlier parts, Delta(H) 14-17 and the known graphs): the rows of each H, then glue the order-1 and order-2 sides (complemented targets)
    complg -q < H.g6 > Hc.g6                       # in the complement: v becomes a vertex of degree 0 or 1
    printf '@\n' > K1c.g6; printf 'A_\nA?\n' > B2c.g6  # every graph of order 1, and both graphs of order 2
    bin/glue_mac --omega 6 --alpha 6 --list-rows Hc.g6 > H.rows
    bin/glue_mac --omega 6 --alpha 6 --lo 1 --hi 19 K1c.g6 H.rows > n20.g6     # order 20
    bin/glue_mac --omega 6 --alpha 6 --lo 2 --hi 18 B2c.g6 H.rows > n21.g6     # order 21

    # route 2 (the rest): H with the universal vertex 0 first, extended with 0 kept non-adjacent to every new vertex
    python3 -I scripts/add_universal_first.py < H.g6 > H_plus_universal.g6     # test: tests/test_add_universal_first.sh
    bin/rangeki_hybrid_avx2 6 H_plus_universal.g6 out --threads 1 --to 21 --save-from 20 --omega 6 --alpha 6 --skip-base-check \
      --skip-canonical-parent --forbid-adj 0 --prefix-reuse --direct-ratio 128

Each route-2 part checked a spot sample against plain `rangeki_avx2` (output
restricted to the graphs with vertex 0 of degree 18 or 19); each route-1 part
included the known graphs as a control. The order-21 outputs are empty; the
order-20 outputs, canonicalised and deduplicated, are
`ge6_6_6_n20_maxdeg18_complete.g6` (127,740; the Delta = 19 graphs are the cones
over the 324: `ge6_6_6_n20_maxdeg19_complete.g6`). Route 1 covered Delta(H) = 14
to 17, Delta(H) = 12, the minimum degree <= 1 class and the known graphs; route
2 covered Delta(H) = 13 and 11 and the minimum degree 2 to 5 classes, every part
with the options above. The other classes of Theorem 7.1 are empty.

## Theorem 9.4: no (6,6)-graph of R_ge6 of order 29

The main command (complements of the order-11 (5,6)-graphs, extended to order 14
under the kappa threshold 14 and the window test for order 29) is in the README.
It ran as four quarters (`q00` .. `q03`). Graphs it could not refute within the
node limit were written to its window log and settled afterwards:

**Open end checks.** An order-12 graph whose case-16 end check was not decided
within the node limit (27,107 over the four quarters) went through
`scripts/t29_ladder.sh`. Each step runs on what the step before left, with the
rows from `glue_mac --omega 6 --alpha 6 --list-rows`:

    PF=bin/pool_filter_avx2 bash scripts/t29_ladder.sh open16.txt workdir 8
    # a: pool_filter --windows 16:11:17 --omega 6 --alpha 6 --mu-window --demand-bounds --triple-prop
    #    --struct-root-fast --node-limit 1e7
    # b: a + --a-degrees            (q03: skipped, SKIPB=1; on q01 / q02 step c refuted everything b refuted)
    # c: b + --quad-window --struct-test           (q03 also c2: c at node limit 1e8, NLC2=100000000)
    # d: the one-vertex deletions of what is left, at window 16:10:17, node limit 1e6, then 1e7 with c's options;
    #    a graph is closed when one of its deletions is PRUNE (heredity)

A graph or deletion without rows is closed. The last graph of q03
(`K?G[AEBOxXbw`) needed node limit 1e9 at step c's options (PRUNE). The runs
used `pool_filter3_avx2`, an earlier build of `src/pool_filter.c` (md5
965ef555).

**Graphs with a node-limited kappa search under rangekid7** (q00, q01; README,
"Program versions"): the 7 + 172 order-12 graphs saved without a record went
through the same ladder, and the 2 + 1 seeds without an order-11 record were
rerun alone with rangekid9 and the fleet's options. All were refuted.

**Checks of the record** (`scripts/verify_window_log.sh`, on the fleet as
`scripts/vwl_step.sh` batches with `scripts/vwl_central.sh` for what one batch
cannot settle): every one of the 174,423,753 record lines, with the rows
recomputed by `glue_mac` and every case re-decided by `pool_filter`:

    scripts/verify_window_log.sh record.log --order 29 --cases 14,16 --L 18 --node-limit 1e7 --triple \
      --struct-root-fast --mu-cap 14 --omega 6 --alpha 5 --require-d --require-closed

0 disagreements. 12 lines were UNKNOWN for `pool_filter` at 1e7 nodes; they were
PRUNE at 1e8 (11) and 1e9 (1). The 31,050 D codes (a one-vertex deletion
refuted) were each confirmed by finding the deletion's refuted line in the
record. A sample of 100 refuted order-11 lines was also re-decided without any
window code: a vertex-by-vertex search adding the vertices one at a time with
plain `rangeki_avx2`, keeping the graphs whose root has the right neighbourhood
(`bin/rootfilter`), de-duplicated with `labelg -fa`. None of the 100 has a
completion.

## Theorem 10.3: N_eq6(5,6) = 27 (no order-27 (5,6)-graph of R_eq6)

Every degree of an order-27 witness is in [10, 16]; the cases are a vertex of
degree 11, 12, ..., 16, and the 10-regular graphs. Each case is a window screen
of one side and, for the survivors, gluing or a vertex-by-vertex search.
Examples (the options as run):

    # degree 13 (complemented: A of order 13 as the B of the (6,5) target); rows, then the window screens
    scripts/window_rows_step.sh 6 batch.g6 out --merged --complement --require-sorted --omega 6 --alpha 5 \
      --maxreg 6 --node-limit 1000000 --mu-window --demand-bounds --triple-prop --window 13:11:16 --window 14:11:16
    # degree 14 (the B side one order above the stored catalogue: each batch holds its parents)
    scripts/parent_route_step.sh 6 batch.g6 out --require-sorted --omega 5 --alpha 6 --maxreg 6 --ext-max-k 6 \
      --node-limit 1000000 --mu-window --demand-bounds --triple-prop --window 14:10:15 --parent-window 14:9:15 ...
    # degree 16
    scripts/window_rows_step.sh 6 batch.g6 out --omega 6 --alpha 5 --maxreg 6 --mu-window --demand-bounds \
      --triple-prop --node-limit 100000 --window 9:9:16 --window 10:9:18

(`--maxreg 6` / `--max-k 6` select R_eq6.) The other cases:

| Case | Input | Screen | Left after retests | Settled by |
|---|---|---|---|---|
| degree 11 | all 17,042,043 eq6_4_6_n11, complemented | 15:11:16 | 4 PASS | vertex-by-vertex search of each: no completion |
| degree 12 | all 221,113,293 eq6_4_6_n12, complemented | 14:11:16 | 1 PASS | vertex-by-vertex search: no completion |
| degree 13 | all 1,544,187,827 eq6_4_6_n13, complemented | 13:11:16 (above) | 0 | -- |
| degree 14 | B side: all 88,912,774 eq6_5_5_n11 as parents | 14:9:15 parent, 14:10:15 (above) | 0 | retests and the degree set 14:10/13/14/15 |
| degree 15 | B side: all 88,912,774 eq6_5_5_n11 | 15:10:15 | 29, then 8 | degree sets 15:10/13/14/15 and 15:10/15; vertex-by-vertex searches of the 8 |
| degree 16 | all 87,371,120 eq6_4_6_n16, complemented | 10:9:18 (above) | 0 | -- |
| 10-regular | all 1,028,160 eq6_4_6_n10, complemented | 16:16:16 | 15 UNKNOWN | vertex-by-vertex search of each, every degree capped at 10: empty by level 21; also `edge_glue --mode regular`: all 15 die in round 1 |

Degrees 11 and 12 (complemented A, target (6,5)), rows and windows in one
process:

    complg -q < chunk.g6 | bin/pool_filter_avx2 --compute-rows --prefix-reuse --windows 15:11:16,16:11:16 \
      --omega 6 --alpha 5 --maxreg 6 --node-limit 1000000 --mu-window --demand-bounds --triple-prop
    # degree 12 ran as glue_mac --omega 6 --alpha 5 --maxreg 6 --list-rows | pool_filter (windows 14:11:16,15:11:16)

Graphs left open were retested at node limits 1e7 and 1e8 with the structure
tests:

    scripts/retest_open.sh --open open.txt --out DIR --windows 15:11:16,16:11:16 \
      --base "--omega 6 --alpha 5 --maxreg 6 --mu-window --demand-bounds --triple-prop" --limits 10000000,100000000
    # --extra defaults to --quad-window --a-degrees --struct-root --struct-test

Degree 15 (B side, target (5,6)): `pool_filter --compute-rows --omega 5 --alpha
6 --maxreg 6 --mu-window --demand-bounds --triple-prop --windows 15:10:15` at
1e6, retests at 1e7 / 1e8 / 1e9, then the degree sets `--windows
15:10/13/14/15,15:10/15` with `--quad-window --a-degrees --struct-root
--struct-test`. A degree set allows only the degrees listed: 15:10/15 needs
degrees 11 to 14 already excluded (the rows above).

10-regular: `window_rows_step.sh` with `--merged --complement --require-sorted
--omega 6 --alpha 5 --maxreg 6 --node-limit 1000000 --mu-window --demand-bounds
--triple-prop --window 16:16:16 --window 16:11:16`, then at 1e8 with
`--quad-window --a-degrees --struct-root --struct-test`. For each of the 15
left, the vertex-by-vertex search (below) from u + A at target (5,6), with every
degree capped at 10 (`--max-deg 10 --max-nondeg 16`; the cap is hereditary for a
10-regular graph), is empty by level 21. Independently, `bin/edge_glue --mode
regular --a r10.g6` closes all 15.

The vertex-by-vertex searches start from u + A (or u + the complement of B) with
u as vertex 0 and add the other side one vertex at a time with u kept
non-adjacent (target (6,5) in the complement, R_eq6):

    bin/rangeki_hybrid_avx2 6 level.g6 next --to n --save-from n --omega 6 --alpha 5 --max-k 6 --skip-base-check \
      --skip-canonical-parent --threads 1 --forbid-adj 0 --prefix-reuse --direct-ratio 128
    # degree 15 also --max-deg 16 --max-nondeg 15 (degrees in the complement frame)

After each level, `bin/rootfilter` keeps the graphs with a vertex of the right
degree whose neighbourhood is isomorphic to the starting side and moves it to
vertex 0; then `labelg -fa` (vertex 0 fixed) and `sort -u`. An empty level means
no completion. Every search ended with an empty level.

## Theorem 11.6: N_eq6(6,6) <= 52

An order-52 (6,6)-graph of R_eq6 has a vertex whose neighbourhood or
co-non-neighbourhood is an order-25 or order-26 (5,6)-graph of R_eq6 of a
restricted kind; the proof shows each kind is one of the known witnesses, and
those do not extend.

- **Order 25, few edges** (every order-25 witness with <= 143 edges is known):
  split at a vertex of minimum degree k. For k <= 5, glue every order-k
  (4,6)-graph A with the order-(24-k) (5,5)-graphs B (`glue_mac` / `glue`). For
  each larger k, the B sides are grown from the order-10 (5,5)-graphs under the
  window test (the k = 8 command is in the README; k = 9, 10, 11 alike with
  `--kappa-min k --kappa-cap k --window-prune k` and `--to 24-k`), then glued:

      bin/glue_mac --omega 5 --alpha 6 --maxreg 6 --lo k --hi 19 --compute-rows eq6_4_6_nk.g6 B.g6

  and, for the low-k cells, the window screen of the rows:

      bin/glue_mac --omega 5 --alpha 6 --maxreg 6 --list-rows --prefix-reuse B.g6 \
        | bin/pool_filter3_avx2 --windows k:k:19 --omega 5 --alpha 6 --maxreg 6 --node-limit 10000000 \
          --mu-window --demand-bounds --triple-prop

- **Order 26, few edges** (every order-26 witness with <= 156 edges is known):
  degrees 0-8 and 16 by window screens and the values of Theorem 10.3's lemma,
  degree 11 by a window screen and an edge search, minimum degrees 9 and 10 by
  growing the B side under the window test, as for order 25 (`--window-order
  26`), and the 12-regular case by a window screen (below).
- **The known graphs are not neighbourhoods**: every one-vertex extension of v +
  A, for A each of the 2 known order-26 and the 7 known order-25 graphs with <=
  143 edges, joins the new vertex to v (below).

**Order 25, the cells** (x of minimum degree k, A = N(x) any order-k (4,6)-graph
of R_eq6, B = the rest, order 24 - k; every degree in [k, 19]; k >= 12 gives at
least 150 edges):

| k | B side | Screen | Result |
|---|---|---|---|
| 0-5 | the complete eq6_5_5 catalogues of orders 24 down to 19 | rows, window k:k:19 at 1e7 (`pool_filter3_avx2`, as above) | the B that PASS glued exactly with every order-k A: only the 7 known graphs |
| 6 | order 18, the B that pass 6:6:19 | `glue 6 --omega 5 --alpha 6 --max-k 6 A.g6 B6_pass.g6 out` for each A | 0 completions |
| 7 | order 17 | `glue_mac --list-rows --prefix-reuse` piped into `pool_filter --windows 7:7:19` | all PRUNE |
| 8, 9 | grown from the order-10 eq6_5_5 graphs to order 16, 15 | under the window test (below) | no B |
| 10 | grown to order 14 | as k = 9 | 4 B; `glue_mac --lo 10 --hi 19` with every order-10 A: 0 completions |
| 11 | grown to order 13 | as k = 9 | 15 B; `glue_mac --lo 9 --hi 19` with all 64,532 order-9 A: 0 completions |

For k = 11 the A side is the order-9 catalogue: every order-11 A contains an
order-9 graph of the (hereditary) class, with degrees lower by at most 2, so
gluing with every order-9 A at [9, 19] covers it. The B sides of k = 8 to 11 are
grown with `rangekid11` (README; for each k):

    bin/rangekid11_avx2 6 batch.g6 out --omega 5 --alpha 5 --to T --save-from T --skip-base-check --max-k 6 \
      --prune-depth0 --kappa-min k --kappa-cap k --kappa-prune-from 11 --window-prune k --window-order 25 \
      --window-L 20 --window-lo k --window-prune-from 11 --window-node-limit 100000 --window-end-node-limit 1000000 \
      --window-row-order degree --window-struct-root-fast --window-triple --no-masks --window-log @out --window-log-compact
    # T = 24 - k: 16, 15, 14, 13 for k = 8, 9, 10, 11

**Order 26** (Lemma 11.3 of the paper: an unknown order-26 witness H with <= 156
edges does not exist). A vertex of degree d has A of order d and B of order 25 -
d. Degrees 0 and 2 give only the two known graphs, and degrees 4 and 6 are
excluded, by window screens with no degree bounds of every eq6_5_5 B of order 25 -
d (orders 23, 21, 19; order 25 is the single graph plus an isolated vertex),
gluing what passes to every order-d A:

    bin/glue_mac --omega 5 --alpha 6 --maxreg 6 --list-rows eq6_5_5_n21.g6 \
      | bin/pool_filter --windows 4:0:25 --omega 5 --alpha 6 --maxreg 6 --node-limit 10000000 --triple-prop
    bin/glue_mac --omega 5 --alpha 6 --maxreg 6 --lo 0 --hi 25 --compute-rows eq6_4_6_n4.g6 B21_pass.g6
    # degree 6: eq6_5_5_n19 at 6:0:25 (all PRUNE); degree 2: eq6_5_5_n23 at 2:0:25, glued: the known graph

Degrees 1, 3, 5, 7, 8 and 17-19 are excluded by the values of Theorem 10.3's
lemma, and degree 16 by the degree-16 screen of Theorem 10.3 (its window 9:9:16
is the order-26 one). Degree 11: all 17,042,043 complemented order-11 eq6_4_6
graphs through the window 14:9:16 (rows, then `pool_filter` as for Theorem
10.3's degree 11), with retests at larger node limits: 36 left. Each of the 36
is refuted by the window 14:10:16 followed by an exhaustive search over the
edges of B (`--edge-search`, a build of `pool_filter` with the edge layer
`src/prototypes/bside_pilot_20261029/edge_search.h`; test
`tests/test_bside_edge_search.sh`):

    P=src/prototypes/bside_pilot_20261029; gcc -O3 -march=x86-64-v2 -I$P -o bin/pf_edge $P/pool_filter.c
    bin/glue_mac --omega 6 --alpha 5 --maxreg 6 --list-rows A.g6 > A.rows      # one complemented A per run
    bin/pf_edge --omega 6 --alpha 5 --maxreg 6 --windows 14:10:16 --mu-window --demand-bounds --triple-prop --quad-window \
      --a-degrees --struct-root --struct-test --node-limit 1000000000000 --edge-search --edge-node-limit 1000000000000 < A.rows

The B sides of minimum degree 9 and 10 are grown in the same way as for order
25. Minimum degree 9 used `rangekid10`, and minimum degree 10 the build recorded
    in its run directory:

    # minimum degree 9: no order-16 B
    ... --to 16 --save-from 16 --kappa-min 9 --kappa-cap 9 --window-prune 9 --window-order 26 --window-L 17 --window-hi 15 ...
    # minimum degree 10: no order-15 B
    ... --to 15 --save-from 15 --kappa-min 10 --kappa-cap 10 --window-prune 10 --window-order 26 --window-L 16 --window-hi 15 ...

(the other options as for order 25, without `--window-lo`). 12-regular: every
order-12 eq6_4_6 graph, complemented, rows at (6,5) with `--maxreg 6` and the
window 13:13:13 with `--quad-window --a-degrees --struct-root --struct-test` at
1e6. 221,113,292 are PRUNE and 1 PASSES. A vertex-by-vertex search (as for
Theorem 10.3) of that one gives exactly the 2 known witnesses.

**The known graphs** (Lemma 11.5 of the paper). For each known order-26 graph,
and each of the 7 known order-25 graphs with <= 143 edges, a vertex v is joined
to all of it and the result is extended by one vertex in every way, with no
canonicity filter and no degree bounds:

    python3 -I scripts/add_universal_first.py < known.g6 > v_plus_A.g6
    bin/rangeki_avx2 6 v_plus_A.g6 ext --to N --omega 6 --alpha 6 --max-k 6 --skip-base-check --skip-canonical-parent
    # N = 28 for the order-26 graphs: no extension; N = 27 for the order-25 graphs: 6 extensions

For each of the 6 extensions, every vertex whose deletion gives back a v + A is
adjacent to that v (150 such pairs), so no known graph is the neighbourhood of a
vertex with a non-neighbour. A second check: the known graphs have no row at
order 52 (`glue_mac --list-rows` then `pool_filter --compute-rows`, windows
25:25:26 for the order-26 graphs and 26:25:26 for the order-25 ones, target
(6,6)).
