/* geng PRUNE/PREPRUNE hook for ge6_5_6 (2026-10-14): reject a graph if its newest vertex v = n - 1 lies in a K5 or in a
 * regular induced subgraph on >= 6 vertices (an I6 is 0-regular). geng adds vertices in order and the graph on n - 1
 * vertices already passed, so only sets containing v need testing. Regular sets: glue_mac's reg_dfs (propagation loop,
 * 2026-10-14) without the Q condition. nauty format with WORDSIZE 32 (vertex j = bit 31 - j); converted to LSB rows. */
#include "gtools.h"
#include <stdint.h>
#define MINREG 6
static int g_kmax;
static int reg_dfs(const uint32_t *adj, uint32_t S, uint32_t rem, int r) {
    for (;;) {
        int nS = __builtin_popcount(S);
        if (nS > g_kmax || nS + __builtin_popcount(rem) < MINREG) return 0;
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
    if (all_eq && nS >= MINREG && nS <= g_kmax) return 1;
    if (!rem) return 0;
    uint32_t pick = best_x >= 0 ? (adj[best_x] & rem) : rem, b = pick & -pick;
    if (reg_dfs(adj, S | b, rem & ~b, r)) return 1;
    return reg_dfs(adj, S, rem & ~b, r);
}
static int has_clique(const uint32_t *adj, uint32_t cand, int need) {
    if (need == 0) return 1;
    if (__builtin_popcount(cand) < need) return 0;
    for (uint32_t m = cand; m; m &= m - 1) {
        int x = __builtin_ctz(m); cand &= ~(1u << x);
        if (has_clique(adj, cand & adj[x], need - 1)) return 1;
        if (__builtin_popcount(cand) < need) return 0;
    }
    return 0;
}
static inline uint32_t rev32(uint32_t x) {
    x = ((x >> 1) & 0x55555555u) | ((x & 0x55555555u) << 1); x = ((x >> 2) & 0x33333333u) | ((x & 0x33333333u) << 2);
    x = ((x >> 4) & 0x0f0f0f0fu) | ((x & 0x0f0f0f0fu) << 4); return __builtin_bswap32(x);
}
int prune656(graph *g, int n, int maxn) {
    (void)maxn;
    if (n < 5) return 0;
    uint32_t adj[32]; for (int i = 0; i < n; i++) adj[i] = rev32((uint32_t)g[i]);
    int v = n - 1; uint32_t all = (n >= 32) ? 0xffffffffu : ((1u << n) - 1), F = 1u << v, others = all & ~F;
    if (has_clique(adj, adj[v], 4)) return 1;                          /* K5 through v */
    if (n < MINREG) return 0;
    g_kmax = n;
    int dv = __builtin_popcount(adj[v]);
    for (int r = 0; r <= dv && r < n; r++) {
        uint32_t rem = 0;
        for (uint32_t m = others; m; m &= m - 1) { int x = __builtin_ctz(m); if (__builtin_popcount(adj[x]) >= r) rem |= 1u << x; }
        if (reg_dfs(adj, F, rem, r)) return 1;
    }
    return 0;
}
