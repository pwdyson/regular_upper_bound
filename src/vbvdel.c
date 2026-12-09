/* vbvdel.c (2026-11-19) -- helper for vbv_checks.sh (the Fable T3 V2 / V3 checks of the vertex-by-vertex searches).
 * Streams graph6 lines (orders 1..62) from stdin; plain C, no nauty, so it builds the same on Linux and macOS.
 *   vbvdel del        for each graph (root = vertex 0): print G - v for every vertex v != 0 not adjacent to 0, in vertex order
 *                     (the one-co-A-vertex deletions; the root stays vertex 0). Lines with a second field: only the first is read.
 *   vbvdel caps D ND  print the graphs whose every vertex has degree <= D and non-degree (n - 1 - degree) <= ND (the
 *                     searches' --max-deg D --max-nondeg ND, a hereditary cap).
 * Exit 2 on a bad line or a bad usage. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

static int dec(const char *s, uint64_t *adj) {
    int n = s[0] - 63; if (n < 1 || n > 62) return -1;
    size_t need = 1 + ((size_t)n * (n - 1) / 2 + 5) / 6; if (strlen(s) < need) return -1;
    for (int i = 0; i < n; i++) adj[i] = 0;
    int p = 0;
    for (int j = 1; j < n; j++) for (int i = 0; i < j; i++, p++) {
        int c = s[1 + p / 6] - 63; if (c < 0 || c > 63) return -1;
        if (c >> (5 - p % 6) & 1) { adj[i] |= 1ULL << j; adj[j] |= 1ULL << i; }
    }
    return n;
}
static void enc(const uint64_t *adj, const int *vs, int n, char *out) {
    out[0] = (char)(63 + n); int p = 0, k = 1, acc = 0;
    for (int j = 1; j < n; j++) for (int i = 0; i < j; i++, p++) {
        acc = acc << 1 | (int)(adj[vs[i]] >> vs[j] & 1);
        if (p % 6 == 5) { out[k++] = (char)(63 + acc); acc = 0; }
    }
    if (p % 6) { acc <<= 6 - p % 6; out[k++] = (char)(63 + acc); }
    out[k] = 0;
}
int main(int argc, char **argv) {
    int mode = argc >= 2 && !strcmp(argv[1], "del") ? 1 : argc == 4 && !strcmp(argv[1], "caps") ? 2 : 0;
    if (!mode) { fprintf(stderr, "usage: vbvdel del | vbvdel caps D ND  (graph6 on stdin)\n"); return 2; }
    int D = mode == 2 ? atoi(argv[2]) : 0, ND = mode == 2 ? atoi(argv[3]) : 0;
    static char line[1 << 16]; char out[1024]; uint64_t adj[64]; int vs[64]; long ln = 0;
    while (fgets(line, sizeof line, stdin)) {
        ln++; line[strcspn(line, " \t\r\n")] = 0; if (!line[0]) continue;
        int n = dec(line, adj); if (n < 0) { fprintf(stderr, "vbvdel: bad graph6 at line %ld\n", ln); return 2; }
        if (mode == 1) {
            for (int v = 1; v < n; v++) {
                if (adj[0] >> v & 1) continue;
                int m = 0; for (int x = 0; x < n; x++) if (x != v) vs[m++] = x;
                enc(adj, vs, m, out); puts(out);
            }
        } else {
            int ok = 1;
            for (int v = 0; v < n && ok; v++) { int d = __builtin_popcountll(adj[v]); if (d > D || n - 1 - d > ND) ok = 0; }
            if (ok) puts(line);
        }
    }
    return 0;
}
