/* tests/test_glue_mac.sh helper (2026-10-06): bad_with_set(adj, n, F) must equal bad_containing(adj, n, F) on random
 * graphs (6-20 vertices, densities 10-90%, F = one or two vertices; targets ge (5,6), ge (6,5), eq (5,6) with maxreg 6). */
#define main glue_mac_main
#include GLUE_MAC_SRC   /* -DGLUE_MAC_SRC=\"path\" */
#undef main
#include <time.h>
static uint64_t st = 88172645463325252ULL;
static uint64_t rnd(void) { st ^= st << 13; st ^= st >> 7; st ^= st << 17; return st; }
int main(int argc, char **argv) {
    long N = argc > 1 ? atol(argv[1]) : 100000, mism = 0, pos = 0;
    int targets[3][3] = {{5, 6, 1 << 20}, {6, 5, 1 << 20}, {5, 6, 6}};
    for (long t = 0; t < N; t++) {
        int *tg = targets[t % 3]; OMEGA = tg[0]; ALPHA = tg[1]; KMAXREG = tg[2]; MINREG = 6;
        int n = 6 + rnd() % 15, v = rnd() % n, dens = 10 + rnd() % 80; uint32_t adj[32] = {0};
        for (int j = 1; j < n; j++) for (int i = 0; i < j; i++) if ((int)(rnd() % 100) < dens) { adj[i] |= 1u << j; adj[j] |= 1u << i; }
        uint32_t F = 1u << v; if (rnd() % 2) { int w = rnd() % n; F |= 1u << w; }
        int a = bad_with_set(adj, n, F), b = bad_containing(adj, n, F); pos += b;
        if (a != b) { mism++; if (mism < 5) fprintf(stderr, "mismatch n=%d v=%d target %d,%d,%d new %d old %d\n", n, v, OMEGA, ALPHA, KMAXREG, a, b); }
    }
    printf("%ld random cases, %ld with a forbidden set, %ld mismatches\n", N, pos, mism);
    return mism != 0;
}
