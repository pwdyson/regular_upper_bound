/* prune646.c -- geng PRUNE hook for eq6_4_6 (D14, 2026-12-02): no K4 and no induced regular subgraph on exactly 6
 * vertices (an I6 is 0-regular). Brute force, no project code (independent of rangeki / glue_mac / window code, as
 * src/refclean.c): geng adds vertices in order and the graph on n - 1 vertices already passed, so only sets containing
 * the newest vertex v = n - 1 are tested: K4 = a triangle in N(v); every 6-set = v plus a 5-subset of the others
 * (Gosper's hack), regular when all six degrees inside it are equal. The property is hereditary, so pruning is exact.
 * nauty format with WORDSIZE 32 (vertex j = bit 31 - j), converted to LSB rows. n <= 32.
 * Build: gcc -O3 -march=native -DMAXN=WORDSIZE -DWORDSIZE=32 -DPRUNE=prune646 -I$NA -o geng646 $NA/geng.c prune646.c
 *        $NA/{gtoolsW,nautyW1,nautilW1,naugraphW1,schreierW,naurng}.o
 */
#include "gtools.h"
#include <stdint.h>
static inline uint32_t rev32(uint32_t x) {
    x = ((x >> 1) & 0x55555555u) | ((x & 0x55555555u) << 1); x = ((x >> 2) & 0x33333333u) | ((x & 0x33333333u) << 2);
    x = ((x >> 4) & 0x0f0f0f0fu) | ((x & 0x0f0f0f0fu) << 4); return __builtin_bswap32(x);
}
int prune646(graph *g, int n, int maxn) {
    (void)maxn;
    if (n < 4) return 0;
    uint32_t adj[32]; for (int i = 0; i < n; i++) adj[i] = rev32((uint32_t)g[i]);
    int v = n - 1; uint32_t N = adj[v], F = 1u << v;
    for (uint32_t m = N; m; m &= m - 1) {                       /* K4 through v: an edge xy in N(v) with a common */
        int x = __builtin_ctz(m);                               /* neighbour z in N(v) */
        for (uint32_t m2 = N & adj[x] & ~((2u << x) - 1); m2; m2 &= m2 - 1) {
            int y = __builtin_ctz(m2);
            if (N & adj[x] & adj[y]) return 1;
        }
    }
    if (n < 6) return 0;
    uint32_t lim = 1u << (n - 1);
    for (uint32_t s = 31u; s < lim; ) {
        uint32_t S = s | F; int d = __builtin_popcount(adj[v] & S), ok = 1;
        for (uint32_t m = s; m; m &= m - 1) if (__builtin_popcount(adj[__builtin_ctz(m)] & S) != d) { ok = 0; break; }
        if (ok) return 1;
        uint32_t c = s & -s, r = s + c; s = (((r ^ s) >> 2) / c) | r;   /* next 5-subset */
    }
    return 0;
}
