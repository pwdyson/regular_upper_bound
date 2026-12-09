/* g6_degree_filter -- keep the graph6 lines whose graphs have every vertex degree in [MIN, MAX] (2026-10-16).
 *
 *   g6_degree_filter MIN MAX [--skip-field] < in > out
 *
 * Reads one graph per line; the graph is the first whitespace-separated token, or the second with --skip-field (e.g.
 * extend_range_k_i output lines "12 <g6> ..."). Writes the graph6 token of each kept line (nothing else) to stdout, and
 * "g6_degree_filter: lines N kept K" to stderr at the end. Lines that are not a graph6 string of order 1-62 (e.g. COUNT,
 * DONE, STATS lines) are skipped and not counted. Streams with constant memory. Used for the (6,6) N = 20 maximum-degree
 * bounds (order-n graphs whose complements have maximum degree <= D, i.e. minimum degree >= n - 1 - D).
 *
 *   --gap GLO GHI (2026-11-04): also drop a graph with a vertex degree in [GLO, GHI] (a degree gap; GLO > GHI is an
 * empty gap). Used for the (6,6) N = 21 large-m cases: A = N(u) with every degree <= L or >= H, i.e. at order n of the
 * extension every degree <= L or >= H - (|A| - n). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int main(int argc, char **argv) {
    const char *use = "usage: g6_degree_filter MIN MAX [--skip-field] [--gap GLO GHI] < in > out\n";
    if (argc < 3) { fputs(use, stderr); return 2; }
    int lo = atoi(argv[1]), hi = atoi(argv[2]), skip = 0, glo = 1, ghi = 0;
    for (int a = 3; a < argc; a++) {
        if (!strcmp(argv[a], "--skip-field")) skip = 1;
        else if (!strcmp(argv[a], "--gap") && a + 2 < argc) { glo = atoi(argv[a + 1]); ghi = atoi(argv[a + 2]); a += 2; }
        else { fputs(use, stderr); return 2; }
    }
    static char line[1 << 16]; long tot = 0, kept = 0;
    while (fgets(line, sizeof line, stdin)) {
        char *p = line;
        while (*p == ' ' || *p == '\t') p++;
        if (skip) { while (*p && *p != ' ' && *p != '\t' && *p != '\n') p++; while (*p == ' ' || *p == '\t') p++; }
        char *e = p; while (*e && *e != ' ' && *e != '\t' && *e != '\n') e++;
        int n = *p - 63;
        if (e == p || n < 1 || n > 62) continue;
        long nbits = (long)n * (n - 1) / 2, nch = (nbits + 5) / 6;
        if (e - p != 1 + nch) continue;                    /* not a graph6 string of order n */
        int bad = 0; for (char *q = p + 1; q < e; q++) if (*q < 63 || *q > 126) { bad = 1; break; }
        if (bad) continue;
        tot++;
        int deg[64] = {0}; long k = 0;
        for (int j = 1; j < n; j++) for (int i = 0; i < j; i++, k++)
            if ((p[1 + k / 6] - 63) >> (5 - k % 6) & 1) { deg[i]++; deg[j]++; }
        int ok = 1; for (int i = 0; i < n; i++) if (deg[i] < lo || deg[i] > hi || (deg[i] >= glo && deg[i] <= ghi)) { ok = 0; break; }
        if (ok) { fwrite(p, 1, e - p, stdout); fputc('\n', stdout); kept++; }
    }
    fprintf(stderr, "g6_degree_filter: lines %ld kept %ld\n", tot, kept);
    return 0;
}
