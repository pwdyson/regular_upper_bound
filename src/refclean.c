/* refclean.c -- independent reference filter for the small seed catalogues (Fable T3 check G11, 2026-11-15).
 * No project headers, no nauty: reads g6 graphs (order <= 16) on stdin, and for each of five families
 *   eq6_4_6, eq6_5_5 (no induced regular subgraph on exactly 6 vertices), ge6_5_6, ge6_5_5, ge6_4_6 (none on >= 6 vertices),
 * name eqK_W_A / geK_W_A = no K_W, no independent set of size A,
 * checks every vertex subset S by bitmask: clique (each v in S adjacent to all of S - v), independent (no edge inside S),
 * regular (popcount(adj[v] & S) equal for all v in S). Prints "COUNT <family> <clean> of <graphs>" per family at the end.
 * --write FAMILY: also print the clean graphs of FAMILY (input lines unchanged) on stdout, counts then on stderr.
 * Usage: geng -q 10 | refclean [--write eq6_4_6]
 */
#include <stdio.h>
#include <string.h>

enum { NF = 5 };
static const char *name[NF] = { "eq6_4_6", "eq6_5_5", "ge6_5_6", "ge6_5_5", "ge6_4_6" };
static const int W[NF] = { 4, 5, 5, 5, 4 }, A[NF] = { 6, 5, 6, 5, 6 }, GE[NF] = { 0, 0, 1, 1, 1 };

int main(int argc, char **argv) {
    int wr = -1;
    if (argc == 3 && !strcmp(argv[1], "--write")) {
        for (int f = 0; f < NF; f++) if (!strcmp(argv[2], name[f])) wr = f;
        if (wr < 0) { fprintf(stderr, "unknown family %s\n", argv[2]); return 2; }
    } else if (argc != 1) { fprintf(stderr, "usage: refclean [--write FAMILY]\n"); return 2; }
    static char line[256];
    long long total = 0, clean[NF] = { 0 };
    while (fgets(line, sizeof line, stdin)) {
        int n = line[0] - 63;
        if (n < 1 || n > 16) { fprintf(stderr, "bad line (order %d)\n", n); return 1; }
        unsigned adj[16] = { 0 };
        int k = 0;   /* g6 upper triangle, column by column: bit for (i, j), i < j */
        for (int j = 1; j < n; j++)
            for (int i = 0; i < j; i++, k++) {
                int c = line[1 + k / 6] - 63;
                if ((c >> (5 - k % 6)) & 1) { adj[i] |= 1u << j; adj[j] |= 1u << i; }
            }
        total++;
        int bad[NF] = { 0 };
        for (unsigned S = 1; S < (1u << n); S++) {
            int s = __builtin_popcount(S);
            if (s < 4) continue;
            int clq = 1, ind = 1, reg = 1, d0 = -1;
            for (int v = 0; v < n; v++) {
                if (!((S >> v) & 1)) continue;
                int d = __builtin_popcount(adj[v] & S);
                if (d != s - 1) clq = 0;
                if (d != 0) ind = 0;
                if (d0 < 0) d0 = d; else if (d != d0) reg = 0;
            }
            for (int f = 0; f < NF; f++) {
                if (clq && s == W[f]) bad[f] = 1;
                if (ind && s == A[f]) bad[f] = 1;
                if (reg && (GE[f] ? s >= 6 : s == 6)) bad[f] = 1;
            }
        }
        for (int f = 0; f < NF; f++) if (!bad[f]) { clean[f]++; if (f == wr) fputs(line, stdout); }
    }
    FILE *out = wr >= 0 ? stderr : stdout;
    for (int f = 0; f < NF; f++) fprintf(out, "COUNT %s %lld of %lld\n", name[f], clean[f], total);
    return 0;
}
