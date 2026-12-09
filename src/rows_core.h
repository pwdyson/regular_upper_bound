/* rows_core.h -- depth-0 rows of a graph B and the targeted forbidden-set test (2026-11-07: moved out of glue_mac.c so
 * glue_mac and pool_filter --compute-rows share one copy; the code is unchanged). Include after kappa_core.h (it uses
 * nb, Bg, OMEGA, ALPHA, MINREG, KMAXREG). rows_incremental(&mk, &cap, brute) writes B's rows; --prefix-reuse sets
 * g_prefix. Tests: tests/test_glue_mac.sh, tests/test_glue_mac_prefix_reuse.sh, tests/test_pool_filter_compute_rows.sh. */
#ifndef ROWS_CORE_H
#define ROWS_CORE_H
/* g6 of a graph (glue_mac's writer, moved here 2026-11-07 so pool_filter --complement-graph shares it): nauty's encoding,
 * the upper triangle column by column, 6 bits per character; out needs 2 + n(n-1)/12 bytes */
static void wr(const uint32_t *adj, int n, char *out) {
    int bp = 0, k = 1, cur = 0; out[0] = 63 + n;
    for (int j = 1; j < n; j++) for (int i = 0; i < j; i++) {
        cur = cur << 1 | (adj[i] >> j & 1); if (++bp % 6 == 0) { out[k++] = 63 + cur; cur = 0; } }
    if (bp % 6) { cur <<= 6 - bp % 6; out[k++] = 63 + cur; }
    out[k] = 0;
}
/* bad_with(adj, n, v) == bad_containing(adj, n, 1 << v), but by targeted searches instead of enumerating all 2^(n-1)
 * subsets (2026-10-06): a regular set S containing v of size MINREG..KMAXREG, a clique of size OMEGA, or an independent
 * set of size ALPHA. Regular sets: for each degree r, an include/exclude search over the other vertices with degree
 * propagation. --check-inc compares it with bad_containing on every call.
 * Propagation (2026-10-14: the propagation counter's loop, include/prune_regular.h prune_rec, with an early stop and
 * the g_Q condition; 1.25-1.3x on D11's tests, JOURNAL.md), repeated until nothing changes: a member with r neighbours
 * in S puts its candidate neighbours out; a member that needs all its candidate neighbours puts them in; a candidate
 * with more than r neighbours in S, or fewer than r in S + the candidates, is dropped; a member over r or unable to
 * reach r, or sizes out of reach, end the branch; with g_needQ, too few Q vertices left ends it and exactly enough
 * puts them all in. Then: every member at r with the size and Q conditions met is a set (the candidates left out);
 * else branch on a candidate neighbour of the member below r with the fewest candidate neighbours (any candidate if
 * none), restricted to Q candidates while S is short of g_needQ of them (Q candidates among those, else any). */
static uint32_t g_Q; static int g_needQ;   /* the set must contain >= g_needQ vertices of g_Q (0: no condition) */
static int reg_dfs(const uint32_t *adj, uint32_t S, uint32_t rem, int r) {
    for (;;) {
        int nS = __builtin_popcount(S);
        if (nS > KMAXREG || nS + __builtin_popcount(rem) < MINREG) return 0;
        if (g_needQ) {
            int qi = __builtin_popcount(S & g_Q), qa = __builtin_popcount(rem & g_Q);
            if (qi + qa < g_needQ) return 0;
            if (qi < g_needQ && qa && qi + qa == g_needQ) { S |= rem & g_Q; rem &= ~g_Q; continue; }
        }
        uint32_t rem0 = rem;
        for (uint32_t m = S; m; m &= m - 1) {
            int x = __builtin_ctz(m), d = __builtin_popcount(adj[x] & S), c = __builtin_popcount(adj[x] & rem);
            if (d > r || d + c < r) return 0;
            if (c == 0) continue;
            if (d == r) rem &= ~adj[x];
            else if (d + c == r) { S |= adj[x] & rem; rem &= ~adj[x]; }
        }
        for (uint32_t m = rem; m; m &= m - 1) {
            int c = __builtin_ctz(m), d = __builtin_popcount(adj[c] & S);
            if (d > r || d + __builtin_popcount(adj[c] & rem) < r) rem &= ~(1u << c);
        }
        if (rem == rem0) break;
    }
    int nS = __builtin_popcount(S), all_eq = 1, best_x = -1, best_c = 99;
    for (uint32_t m = S; m; m &= m - 1) {
        int x = __builtin_ctz(m), d = __builtin_popcount(adj[x] & S);
        if (d != r) { all_eq = 0; int c = __builtin_popcount(adj[x] & rem); if (c && c < best_c) { best_c = c; best_x = x; } }
    }
    if (all_eq && nS >= MINREG && nS <= KMAXREG && (!g_needQ || __builtin_popcount(S & g_Q) >= g_needQ)) return 1;
    if (!rem) return 0;
    uint32_t pick = best_x >= 0 ? (adj[best_x] & rem) : rem;
    if (g_needQ && __builtin_popcount(S & g_Q) < g_needQ) { uint32_t pq = pick & g_Q; pick = pq ? pq : (rem & g_Q); }
    uint32_t b = pick & -pick;
    if (reg_dfs(adj, S | b, rem & ~b, r)) return 1;
    return reg_dfs(adj, S, rem & ~b, r);
}
static int clique_dfs(const uint32_t *adj, uint32_t cand, int need) {   /* a clique of `need` vertices inside cand */
    if (need == 0) return 1;
    if (__builtin_popcount(cand) < need) return 0;
    for (uint32_t m = cand; m; m &= m - 1) {
        int x = __builtin_ctz(m); cand &= ~(1u << x);
        if (clique_dfs(adj, cand & adj[x], need - 1)) return 1;
        if (__builtin_popcount(cand) < need) return 0;
    }
    return 0;
}
/* bad_with_set(adj, n, F) == bad_containing(adj, n, F): a forbidden set containing every vertex of F */
static int bad_with_set(const uint32_t *adj, int n, uint32_t F) {
    uint32_t all = (n >= 32) ? 0xffffffffu : ((1u << n) - 1), others = all & ~F; int f = __builtin_popcount(F);
    uint32_t cn = others, ci = others; int isK = 1, isI = 1;   /* common (non-)neighbours; is F a clique / independent */
    uint32_t cadj[32]; for (int x = 0; x < n; x++) cadj[x] = ~adj[x] & all & ~(1u << x);
    for (uint32_t m = F; m; m &= m - 1) { int x = __builtin_ctz(m); cn &= adj[x]; ci &= cadj[x];
        if ((adj[x] & F) != (F & ~(1u << x))) isK = 0; if (adj[x] & F) isI = 0; }
    if (OMEGA >= f && isK && clique_dfs(adj, cn, OMEGA - f)) return 1;
    if (ALPHA >= f && isI && clique_dfs(cadj, ci, ALPHA - f)) return 1;
    int dmin = 99; for (uint32_t m = F; m; m &= m - 1) { int d = __builtin_popcount(adj[__builtin_ctz(m)] & all); if (d < dmin) dmin = d; }
    /* r = 0 is an independent set of >= MINREG vertices containing F: it contains an I_ALPHA through F when
     * ALPHA <= MINREG, which the (unconditional) check above already looked for */
    /* degree order 3, 2, 1, 4, 5, ...: on the N = 20 delta splits a forbidden set is found at r = 3 about twice as often
     * as at r = 2 and seven times as often as at r = 1, so the common case stops early (every r is still tried) */
    static const int rord[] = { 3, 2, 1, 0, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25,
                                26, 27, 28, 29, 30, 31 };
    int r0 = (ALPHA <= MINREG && ALPHA >= f) ? 1 : 0;
    for (int k = 0; k < 32; k++) {
        int r = rord[k];
        if (r < r0 || r >= n || r > dmin) continue;
        uint32_t rem = 0;   /* candidates: vertices with at least r neighbours overall */
        for (uint32_t m = others; m; m &= m - 1) { int x = __builtin_ctz(m); if (__builtin_popcount(adj[x] & all) >= r) rem |= 1u << x; }
        if (reg_dfs(adj, F, rem, r)) return 1;
    }
    return 0;
}
static int bad_with(const uint32_t *adj, int n, int v) { return bad_with_set(adj, n, 1u << v); }
/* Depth-0 rows along the vertex order (2026-10-16; --rows-brute: the 2^nb loop). R_j = rows of B[0..j] (masks m with
 * B[0..j] + u + a clean, a adjacent to u and m). A forbidden set of B[0..j] + u + a containing a either avoids vertex j
 * (then it lies in B[0..j-1] + u + a with mask m minus j, so m minus j is in R_(j-1)) or contains a and j. So
 * R_j = { m, m + j : m in R_(j-1) } minus those with a forbidden set through both a and j, and only those sets are
 * searched; R_(-1) = {0} if u + a is clean. Ascending order is kept (the masks without j, then with j). Writes the
 * rows to *pmk (capacity *pcap, grown as needed) and returns their number; the same list as the brute loop. */
/* --prefix-reuse (2026-11-02 prototype src/prototypes/rows_prefix_20261102/, into glue_mac 2026-11-07): R_j depends only on
 * the induced subgraph on vertices 0..j, so when the next B has the same order and the same adjacency among its first s
 * vertices as the previous one (consecutive lines of a sorted g6 file often do: g6 is column-wise), R_(s-1) is reused and
 * only the levels from s on are computed. Same rows; stderr reports the levels reused. Pays on sorted input only
 * (2026-11-07: 20,000 sorted order-13 eq A 67.6 s against 84.8 s; in catalogue order no gain). */
static int g_prefix, pf_nb = -1, pf_valid = -1, pf_cnt[32], pf_capl[32]; static uint32_t pf_Bg[32], *pf_lvl[32];
static long pf_graphs, pf_levels_reused, pf_levels_total;
static void pf_store(int j, const uint32_t *v, int n) {
    if (pf_capl[j] < n || !pf_lvl[j]) { pf_capl[j] = n > 16 ? n : 16; pf_lvl[j] = realloc(pf_lvl[j], sizeof(uint32_t) * pf_capl[j]); }
    memcpy(pf_lvl[j], v, sizeof(uint32_t) * n); pf_cnt[j] = n;
}
static int rows_incremental(uint32_t **pmk, int *pcap, int brute) {
    uint32_t *mk_ = *pmk; int cap = *pcap, n0 = 0;
    if (brute) {
        int u = nb, a = nb + 1;
        for (uint32_t m = 0; m < (1u << nb); m++) {
            uint32_t g[32] = {0}; for (int v = 0; v < nb; v++) g[v] = Bg[v] | ((m >> v & 1) ? 1u << a : 0);
            g[u] = 1u << a; g[a] = m | (1u << u);
            if (!bad_with_set(g, nb + 2, 1u << a)) { if (n0 == cap) { cap *= 2; mk_ = realloc(mk_, sizeof(uint32_t) * cap); } mk_[n0++] = m; }
        }
        *pmk = mk_; *pcap = cap; return n0;
    }
    { uint32_t g[32] = {0}; g[0] = 2; g[1] = 1; if (bad_with_set(g, 2, 2)) return 0; }   /* u + a */
    uint32_t *cur = malloc(sizeof(uint32_t) * cap), *nxt = malloc(sizeof(uint32_t) * cap); int ccap = cap;
    cur[0] = 0; n0 = 1;
    int j0 = 0;
    if (g_prefix) {   /* shared leading vertices with the previous B: same order, same adjacency among them */
        pf_graphs++; pf_levels_total += nb;
        if (pf_nb == nb) {
            int sh = 0; while (sh < nb && sh <= pf_valid && ((Bg[sh] ^ pf_Bg[sh]) & ((1u << sh) - 1)) == 0) sh++;
            if (sh > 0) {   /* R_(sh-1) is this graph's too */
                j0 = sh; n0 = pf_cnt[sh - 1]; pf_levels_reused += sh;
                if (n0 > ccap) { ccap = n0; cur = realloc(cur, sizeof(uint32_t) * ccap); nxt = realloc(nxt, sizeof(uint32_t) * ccap); }
                memcpy(cur, pf_lvl[sh - 1], sizeof(uint32_t) * n0);
            }
        }
        pf_valid = j0 - 1; memcpy(pf_Bg, Bg, sizeof(uint32_t) * nb); pf_nb = nb;
    }
    for (int j = j0; j < nb && n0; j++) {
        if (2 * n0 > ccap) { ccap = 2 * n0; cur = realloc(cur, sizeof(uint32_t) * ccap); nxt = realloc(nxt, sizeof(uint32_t) * ccap); }
        int u = j + 1, a = j + 2, n1 = 0; uint32_t low = (j == 31) ? 0xffffffffu : ((1u << (j + 1)) - 1);
        for (int with = 0; with < 2; with++) for (int i = 0; i < n0; i++) {
            uint32_t m = cur[i] | (with ? 1u << j : 0), g[32] = {0};
            for (int v = 0; v <= j; v++) g[v] = (Bg[v] & low) | ((m >> v & 1) ? 1u << a : 0);
            g[u] = 1u << a; g[a] = m | (1u << u);
            if (!bad_with_set(g, j + 3, (1u << a) | (1u << j))) nxt[n1++] = m;
        }
        uint32_t *t = cur; cur = nxt; nxt = t; n0 = n1;
        if (g_prefix) { pf_store(j, cur, n0); pf_valid = j; }
    }
    if (n0 > cap) { cap = n0; mk_ = realloc(mk_, sizeof(uint32_t) * cap); }
    memcpy(mk_, cur, sizeof(uint32_t) * n0); free(cur); free(nxt);
    *pmk = mk_; *pcap = cap; return n0;
}
#endif
