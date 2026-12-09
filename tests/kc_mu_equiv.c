/* tests/test_kc_mu.sh helper (2026-10-15): kappa_core.h's targeted kc_bad_with against the exhaustive bad_containing, and
 * mu_of on random B graphs and masks -- the program prints one "mu" line per case, so a build with -DKC_OLD_MU (the old
 * DFS with bad_containing) and the default build can be compared line by line. Targets ge (6,6), (5,6), (6,5), (5,5),
 * eq (5,6) with maxreg 6, and (5,7) (alpha > minreg: regular sets of degree 0 are searched); B of 4-13 vertices, densities 15-85%; every mask, or random ones for larger B; MUCAP 3-7.
 * Usage: kc_mu_equiv <cases> [seed] */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define KC_TLS
#include "kappa_core.h"
static uint64_t st;
static uint64_t rnd(void) { st ^= st << 13; st ^= st >> 7; st ^= st << 17; return st; }
int main(int argc, char **argv) {
    long N = argc > 1 ? atol(argv[1]) : 2000; st = argc > 2 ? strtoull(argv[2], 0, 10) : 0x9E3779B97F4A7C15ULL;
    int tg[6][4] = {{6, 6, 6, 1 << 20}, {5, 6, 6, 1 << 20}, {6, 5, 6, 1 << 20}, {5, 5, 6, 1 << 20}, {5, 6, 6, 6}, {5, 7, 6, 1 << 20}};
    long bmis = 0, bpos = 0, btot = 0, mucases = 0;
    for (long t = 0; t < N; t++) {
        int *x = tg[t % 6]; OMEGA = x[0]; ALPHA = x[1]; MINREG = x[2]; KMAXREG = x[3];
        /* kc_bad_with vs bad_containing on a random graph, F = 1-3 random vertices */
        { int n = 6 + rnd() % 12, dens = 10 + rnd() % 80; uint32_t adj[32] = {0};
          for (int j = 1; j < n; j++) for (int i = 0; i < j; i++) if ((int)(rnd() % 100) < dens) { adj[i] |= 1u << j; adj[j] |= 1u << i; }
          uint32_t F = 0; int f = 1 + rnd() % 3; while (__builtin_popcount(F) < f) F |= 1u << (rnd() % n);
          int a = kc_bad_with(adj, n, F), b = bad_containing(adj, n, F); btot++; bpos += b;
          if (a != b) { bmis++; if (bmis < 5) fprintf(stderr, "bad mismatch n=%d F=%x target %d,%d,%d,%d: targeted %d exhaustive %d\n", n, F, OMEGA, ALPHA, MINREG, KMAXREG, a, b); } }
        /* mu_of on a random B (must be clean; skipped otherwise) and a mask */
        nb = 4 + rnd() % 10; int dens = 15 + rnd() % 70; memset(Bg, 0, sizeof Bg);
        for (int j = 1; j < nb; j++) for (int i = 0; i < j; i++) if ((int)(rnd() % 100) < dens) { Bg[i] |= 1u << j; Bg[j] |= 1u << i; }
        int clean = 1; for (int v = 0; v < nb && clean; v++) if (bad_containing(Bg, v + 1, 1u << v)) clean = 0;
        if (!clean) continue;
        int nmask = nb <= 7 ? (1 << nb) : 24;
        for (int k = 0; k < nmask; k++) {
            uint32_t m = nb <= 7 ? (uint32_t)k : (uint32_t)(rnd() & ((1u << nb) - 1));
            MUCAP = 3 + (int)(rnd() % 5);   /* 3-7: larger caps make the both-choices DFS (old and new) exponential */
            printf("mu %ld %d %x %d %d\n", t, nb, m, MUCAP, mu_of(m)); mucases++;
        }
    }
    fprintf(stderr, "kc_bad_with: %ld random cases, %ld with a forbidden set, %ld mismatches; %ld mu cases\n", btot, bpos, bmis, mucases);
    return bmis != 0;
}
