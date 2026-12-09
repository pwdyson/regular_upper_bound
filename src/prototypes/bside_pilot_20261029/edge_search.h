/* edge_search.h (2026-10-29, prototype; the user: "build the edge search with that test") -- the second layer of the
 * B-side search: at every complete row multiset of the window search (search2's leaf), choose the edges among the T
 * picks so that the whole graph is clean with every degree in [wc_LO, wc_HI].
 *
 * Frame (pool_filter's): G = B (vertices 0..nb-1, adjacency Bg) + u (vertex nb) + the T picks (vertex nb+1+k for pick
 * k); u is adjacent to every pick and to no B vertex; pick k's B-neighbours are its row mk[TSTK[k]]. Unknown: the
 * T(T-1)/2 pick-pick edges. Search: picks k = 1..T-1 in turn, the pairs (i, k), i < k, in order; an edge choice e is
 * allowed only if the pair table allows it (PB bit e: bit 1 = edge, bit 0 = non-edge; the pair test is exact for
 * B + u + two picks); each pick's P-degree stays able to reach [wc_LO - 1 - |row|, wc_HI - 1 - |row|]; after pick k's
 * last pair, the exact test kc_bad_with(G restricted to vertices 0..nb+1+k, {pick k}) -- every forbidden set is
 * caught at its highest pick, sets inside B + u + one pick are excluded by the rows being depth-0 rows. A leaf
 * (k = T) is a clean graph with all degrees in the window: printed as "WITNESS <g6 of G>" (G in this frame: for
 * mirrored runs the witness is its complement). No symmetry breaking between equal rows (each completion may be
 * printed more than once; counts are of completions found, not classes).
 * Counters: ES_LEAVES (row multisets handed to the edge search), ES_NODES (edge decisions), ES_WIT (completions);
 * ES_NODE_LIMIT caps ES_NODES per graph (then ES_HIT is set and the graph's result is UNKNOWN).
 * Plain description of both layers (the row search and this edge search), in u / A / B terms: JOURNAL.md
 * 2026-10-29 "How the B-side search works". */
#ifndef EDGE_SEARCH_H
#define EDGE_SEARCH_H
static int EDGES = 0;
static long ES_LEAVES, ES_NODES, ES_WIT, ES_NODE_LIMIT = 4000000000L; static int ES_HIT;
static uint32_t es_adj[32]; static int es_T, es_lo[64], es_hi[64], es_deg[64], es_und[64];

static void es_write(void) {   /* g6 of G (nb + 1 + T vertices) */
    int n = nb + 1 + es_T, bp = 0, k = 1, cur = 0; char out[200]; out[0] = 63 + n;
    for (int j = 1; j < n; j++) for (int i = 0; i < j; i++) {
        cur = cur << 1 | (es_adj[i] >> j & 1); if (++bp % 6 == 0) { out[k++] = 63 + cur; cur = 0; } }
    if (bp % 6) { cur <<= 6 - bp % 6; out[k++] = 63 + cur; }
    out[k] = 0; printf("WITNESS %s\n", out);
}
static int es_ok(int x) { return es_deg[x] <= es_hi[x] && es_deg[x] + es_und[x] >= es_lo[x]; }
static void es_dfs(int k, int i) {
    if (ES_HIT) return;
    if (k == es_T) {   /* every pair decided, every pick checked */
        for (int b = 0; b < nb + 1 + es_T; b++) {   /* final degrees (B's are fixed by the column sums; checked anyway) */
            int d = __builtin_popcount(es_adj[b]); if (b != nb && (d < wc_LO || d > wc_HI)) return; }
        ES_WIT++; es_write(); return;
    }
    if (i == k) {      /* pick k's pairs all decided: exact test through pick k, then the next pick */
        int v = nb + 1 + k;
        if (kc_bad_with(es_adj, v + 1, 1u << v)) return;
        es_dfs(k + 1, 0); return;
    }
    if (++ES_NODES > ES_NODE_LIMIT) { ES_HIT = 1; return; }
    int bits = pbits(TSTK[i], TSTK[k]), vi = nb + 1 + i, vk = nb + 1 + k;
    es_und[i]--; es_und[k]--;
    for (int e = 0; e < 2; e++) {
        if (!(bits >> e & 1)) continue;
        if (e) { es_adj[vi] |= 1u << vk; es_adj[vk] |= 1u << vi; es_deg[i]++; es_deg[k]++; }
        if (es_ok(i) && es_ok(k)) es_dfs(k, i + 1);
        if (e) { es_adj[vi] &= ~(1u << vk); es_adj[vk] &= ~(1u << vi); es_deg[i]--; es_deg[k]--; }
        if (ES_HIT) break;
    }
    es_und[i]++; es_und[k]++;
}
/* called at search2's leaf: TSTK[0..T-1] = the multiset's rows */
static void es_leaf(void) {
    ES_LEAVES++; es_T = wc_T;
    int n = nb + 1 + es_T;
    for (int x = 0; x < nb; x++) es_adj[x] = Bg[x];
    es_adj[nb] = 0;
    for (int k = 0; k < es_T; k++) {
        int v = nb + 1 + k; uint32_t r = mk[TSTK[k]];
        es_adj[v] = r | (1u << nb); es_adj[nb] |= 1u << v;
        for (uint32_t m = r; m; m &= m - 1) es_adj[__builtin_ctz(m)] |= 1u << v;
        int sz = __builtin_popcount(r);
        es_lo[k] = wc_LO - 1 - sz < 0 ? 0 : wc_LO - 1 - sz; es_hi[k] = wc_HI - 1 - sz; es_deg[k] = 0; es_und[k] = es_T - 1;
        if (es_hi[k] < es_lo[k]) return;
    }
    (void)n;
    es_dfs(1, 0);
}
#endif
