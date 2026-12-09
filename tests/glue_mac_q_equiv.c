/* tests/test_glue_mac.sh helper (2026-10-07): bad_with_set(adj, n, F) under the incremental test's condition -- a
 * forbidden REGULAR set must contain at least g_needQ vertices of g_Q (cliques and independent sets are unconditional,
 * as in inc_bad) -- against a brute-force enumeration of every vertex subset containing F. Random graphs on 6-15
 * vertices, densities 10-90%, F = one vertex, Q a random set of other vertices, needQ 1-3; targets ge (5,6), ge (6,5),
 * eq (5,6) with maxreg 6. Exercises reg_dfs's Q forcing and Q-first branching (2026-10-07). */
#define main glue_mac_main
#include GLUE_MAC_SRC   /* -DGLUE_MAC_SRC=\"path\" */
#undef main
static uint64_t st = 0x9E3779B97F4A7C15ULL;
static uint64_t rnd(void) { st ^= st << 13; st ^= st >> 7; st ^= st << 17; return st; }
/* the reference: some S containing F that is an OMEGA-clique, an ALPHA-independent set, or regular of size
 * MINREG..KMAXREG with at least needQ vertices of Q */
static int brute(const uint32_t *adj, int n, uint32_t F, uint32_t Q, int needQ) {
    for (uint32_t S = 0; S < (1u << n); S++) {
        if ((S & F) != F) continue;
        int s = __builtin_popcount(S), d0 = -1, reg = 1;
        for (uint32_t m = S; m; m &= m - 1) { int d = __builtin_popcount(adj[__builtin_ctz(m)] & S);
            if (d0 < 0) d0 = d; else if (d != d0) { reg = 0; break; } }
        if (!reg) continue;
        if (s == OMEGA && d0 == s - 1) return 1;
        if (s == ALPHA && d0 == 0) return 1;
        if (s >= MINREG && s <= KMAXREG && __builtin_popcount(S & Q) >= needQ) return 1;
    }
    return 0;
}
int main(int argc, char **argv) {
    long N = argc > 1 ? atol(argv[1]) : 20000, mism = 0, pos = 0;
    int targets[3][3] = {{5, 6, 1 << 20}, {6, 5, 1 << 20}, {5, 6, 6}};
    for (long t = 0; t < N; t++) {
        int *tg = targets[t % 3]; OMEGA = tg[0]; ALPHA = tg[1]; KMAXREG = tg[2]; MINREG = 6;
        int n = 6 + rnd() % 10, v = rnd() % n, dens = 10 + rnd() % 80; uint32_t adj[32] = {0};
        for (int j = 1; j < n; j++) for (int i = 0; i < j; i++) if ((int)(rnd() % 100) < dens) { adj[i] |= 1u << j; adj[j] |= 1u << i; }
        uint32_t F = 1u << v, Q = 0;
        for (int x = 0; x < n; x++) if (x != v && rnd() % 3 == 0) Q |= 1u << x;
        int need = 1 + rnd() % 3;
        g_Q = Q; g_needQ = need;
        int a = bad_with_set(adj, n, F);
        g_needQ = 0;
        int b = brute(adj, n, F, Q, need); pos += b;
        if (a != b) { mism++; if (mism < 5) fprintf(stderr, "mismatch n=%d v=%d Q=%x need=%d target %d,%d,%d fast %d brute %d\n",
                                                   n, v, Q, need, OMEGA, ALPHA, KMAXREG, a, b); }
    }
    /* fixed case (2026-10-14): a prism (3-regular, vertices 0-5, F = 0) that propagation completes by forcing alone,
     * beside a graph H on 6-13 (no edges between) with Q = {8, 10, 12}, need 2; brute force finds no forbidden set, so
     * the answer is 0 -- a search that accepted the forced prism without checking the Q condition says 1. Found by a
     * random search over such H (1M random graphs never produce this shape). */
    {
        OMEGA = 5; ALPHA = 6; KMAXREG = 1 << 20; MINREG = 6; uint32_t adj[32] = {0};
        int e[][2] = {{0,1},{1,2},{0,2},{3,4},{4,5},{3,5},{0,3},{1,4},{2,5},
                      {6,7},{6,9},{6,10},{6,11},{6,12},{6,13},{7,8},{7,9},{7,11},{7,12},{7,13},{8,9},{8,11},{8,13},
                      {9,10},{9,11},{9,12},{9,13},{10,11},{11,12},{11,13},{12,13}};
        for (int i = 0; i < (int)(sizeof e / sizeof e[0]); i++) { adj[e[i][0]] |= 1u << e[i][1]; adj[e[i][1]] |= 1u << e[i][0]; }
        g_Q = (1u << 8) | (1u << 10) | (1u << 12); g_needQ = 2;
        int a = bad_with_set(adj, 14, 1u), b = brute(adj, 14, 1u, g_Q, 2);
        g_needQ = 0;
        if (a != b || b != 0) { mism++; fprintf(stderr, "fixed prism case: fast %d brute %d (expected 0)\n", a, b); }
    }
    printf("%ld random cases + 1 fixed, %ld with a forbidden set, %ld mismatches\n", N, pos, mism);
    return mism != 0;
}
