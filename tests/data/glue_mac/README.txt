Fixtures for tests/test_glue_mac.sh (2026-10-06).
witness_splits_n19.txt  the 185 order-19 ge6_5_6 witnesses (data/ge6_5_6/ge6_5_6_n19_remove_vertex_witness_only.g6), each split
                        at its first maximum-degree vertex u: "<A = N(u) g6> <B = non-N(u) g6> <min degree> <max degree>
                        <rows: each A vertex's neighbours in B as a mask in B's labelling, A order> <mirrored rows: each B vertex's NON-neighbours in A, as a mask in A's labelling, B order -- the rows of the complemented split> <witness g6>".
                        g6 strings can contain backslashes: read with `read -r`.

delta8_a.g6, delta8_b.m (2026-10-06): the delta=8 split sample for N = 20, target (5,6), window [8,10]: 50 A8 graphs
(ge6_4_6 order 8) and 4 B11 window survivors (ge6_5_5 order 11, depth-0 mask lists). glue_mac finds 200 pairs,
164 AC survivors, 0 completions, 54,875 search nodes; test 7 pins these so weakened pruning is noticed.
