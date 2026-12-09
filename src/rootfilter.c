/* rootfilter.c (2026-11-10) -- replaces reroot.py + the first labelg + the awk filter of search.sh / search2.sh.
 * rangeki writes its outputs in canonical form, so the root u (a vertex of degree D whose neighbourhood is isomorphic to A) is no
 * longer vertex 0. For every input graph (g6, first field) and every vertex v of degree D whose induced neighbourhood is isomorphic
 * to A, write the graph with v moved to position 0 and the other vertices in their order (as reroot.py does), one g6 per line.
 * Isomorphism: nauty canonical forms (densenauty, getcanon) of N(v) and of A, computed in this process the same way, are equal;
 * a sorted-degree-sequence check comes first. The true u is always among the output (keeping other roots is sound, as before).
 *   rootfilter D A.g6 < graphs.g6 > rooted.g6       stderr: "rootfilter: graphs G, degree-D vertices C, degree sequence ok S, rooted R"
 * Build: gcc -O3 -march=native -I$HOME/nauty2_9_3 -o bin/rootfilter rootfilter.c $HOME/nauty2_9_3/nauty.a */
#include "gtools.h"

static void enc(FILE *f, int n, const int *ord, graph *g, int m) {
    char out[256]; int k = 0, acc = 0, nb = 0;
    out[k++] = (char)(n + 63);
    for (int j = 1; j < n; j++)
        for (int i = 0; i < j; i++) {
            acc = (acc << 1) | (ISELEMENT(GRAPHROW(g, ord[i], m), ord[j]) ? 1 : 0);
            if (++nb == 6) { out[k++] = (char)(acc + 63); acc = 0; nb = 0; }
        }
    if (nb) out[k++] = (char)((acc << (6 - nb)) + 63);
    out[k++] = '\n'; fwrite(out, 1, (size_t)k, f);
}
static int cmpint(const void *a, const void *b) { return *(const int *)a - *(const int *)b; }
/* the subgraph of g (n, m) induced by vs[0..d-1] into h (d vertices, m1 words), its sorted degrees into ds */
static void build_sub(graph *g, int m, const int *vs, int d, graph *h, int m1, int *ds) {
    EMPTYGRAPH(h, m1, d);
    for (int i = 0; i < d; i++) for (int j = i + 1; j < d; j++)
        if (ISELEMENT(GRAPHROW(g, vs[i], m), vs[j])) { ADDONEEDGE(h, i, j, m1); }
    for (int i = 0; i < d; i++) { int c = 0; for (int w = 0; w < m1; w++) c += POPCOUNT(h[(size_t)i * m1 + w]); ds[i] = c; }
    qsort(ds, (size_t)d, sizeof(int), cmpint);
}
/* its canonical form into cg (densenauty with getcanon; h is changed) */
static void canon(graph *h, int d, int m1, graph *cg) {
    int lab[64], ptn[64], orb[64]; DEFAULTOPTIONS_GRAPH(opt); statsblk st; opt.getcanon = TRUE;
    densenauty(h, lab, ptn, orb, &opt, &st, m1, d, cg);
}
int main(int argc, char **argv) {
    if (argc != 3) { fprintf(stderr, "usage: rootfilter D A.g6 < graphs.g6 > rooted.g6\n"); return 2; }
    int D = atoi(argv[1]); FILE *fa = fopen(argv[2], "r"); char *line = NULL; size_t cap = 0;
    if (D < 1 || D > 60 || !fa) { fprintf(stderr, "rootfilter: bad D or cannot open %s\n", argv[2]); return 2; }
    if (getline(&line, &cap, fa) < 0) { fprintf(stderr, "rootfilter: empty %s\n", argv[2]); return 2; }
    line[strcspn(line, " \t\r\n")] = 0; fclose(fa);
    int na = graphsize(line); if (na != D) { fprintf(stderr, "rootfilter: A has order %d, D = %d\n", na, D); return 2; }
    int m1 = SETWORDSNEEDED(D); graph ga[64 * 2], h[64 * 2], cga[64 * 2], cgv[64 * 2]; int vs[64], dsa[64], dsv[64];
    stringtograph(line, ga, m1);
    for (int i = 0; i < D; i++) vs[i] = i;
    build_sub(ga, m1, vs, D, h, m1, dsa); canon(h, D, m1, cga);
    long G = 0, C = 0, S = 0, R = 0; graph g[64 * 2]; int ord[64];
    while (getline(&line, &cap, stdin) >= 0) {
        line[strcspn(line, " \t\r\n")] = 0; if (!line[0]) continue;
        int n = graphsize(line); if (n > 64 || n < 1) { fprintf(stderr, "rootfilter: order %d not supported\n", n); return 1; }
        int m = SETWORDSNEEDED(n); stringtograph(line, g, m); G++;
        for (int v = 0; v < n; v++) {
            int d = 0; for (int w = 0; w < n; w++) if (w != v && ISELEMENT(GRAPHROW(g, v, m), w)) vs[d++] = w;
            if (d != D) continue;
            C++;
            build_sub(g, m, vs, D, h, m1, dsv);
            if (memcmp(dsv, dsa, sizeof(int) * (size_t)D)) continue;
            S++;
            canon(h, D, m1, cgv);
            if (memcmp(cgv, cga, sizeof(graph) * (size_t)m1 * (size_t)D)) continue;
            int k = 0; ord[k++] = v; for (int w = 0; w < n; w++) if (w != v) ord[k++] = w;
            enc(stdout, n, ord, g, m); R++;
        }
    }
    if (fflush(stdout) || ferror(stdout)) { fprintf(stderr, "rootfilter: write error\n"); return 1; }
    fprintf(stderr, "rootfilter: graphs %ld, degree-%d vertices %ld, degree sequence ok %ld, rooted %ld\n", G, D, C, S, R);
    free(line); return 0;
}
