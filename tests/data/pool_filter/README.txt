Fixtures for tests/test_pool_filter.sh (2026-10-05). Mask-list lines "<g6> <mask> ..."; .expected = "<kappa> <self_compatible> <maxmu>" per line.
ge6_4_6_n13_a.m/.expected  37 lines of data/ge6_4_6/preprocess/ge6_5_6/ge6_4_6_n13_a_depth0_masks_ge5.txt (A side,
                           --complement-input --omega 6 --alpha 5 --mu-cap 14): lines 1-30 and the lines with kappa' 12, 14, 14, 43;
                           expected = the aligned ge6_4_6_n13_a_kappa_ge5.txt columns (order-13 fleet run 2026-10-05, generator
                           kappa_core build; transfer recheck by pool_filter).
eq6_5_5_n20_b.m/.expected  all 331 lines of data/eq6_5_5/preprocess/eq6_5_6/eq6_5_5_n20_b_depth0_masks.txt (B side, eq:
                           --maxreg 6 --mu-cap 20 --omega 5 --alpha 6); expected = eq6_5_5_n20_b_kappa.txt (kappa 1:151 2:167 3:4 4:9;
                           max 4 confirmed by plain glue (5,20), 0 completions).
Also uses ../triple_kappa/ge6_4_6_n14_witness_nbhds.m (true non-neighbour count 4) and g65_n3_target66.m.
ge6_5_5_n10_b_window.m     100 spread order-10 ge6_5_5 B lists (every 3rd line of a 300-graph spread sample, 2026-10-06), for the
                           window search (--t 9 --lo 9 --hi 10: the N = 20 minimum-degree split delta = 9): the column-driven search
                           and --old-search must never disagree on a decided graph.

ge6_4_6_n9_a_window_hard.m (2026-10-06): 12 depth-0 lists of complemented ge6_4_6 order-9 graphs (the A side of the
N = 20 delta = 9 split, mirrored: --t 10 --lo 9 --hi 10 --omega 6 --alpha 5), picked from the 189 the macOS host's pass 1 left
UNKNOWN: the 4 fastest PASS and 4 fastest PRUNE of both builds, 3 that the old search left UNKNOWN at 1e9 nodes and
the new one PRUNEs, 1 that it PASSes. Expected (in order): PASS x4, PRUNE x7, PASS.
