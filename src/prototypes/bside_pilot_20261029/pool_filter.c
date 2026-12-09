/* bside_pilot_20261029 (the user, 2026-10-29) -- PROTOTYPE, not production:
 * bside_pilot_20261029 -- per-depth node counts of the window search (B-side search pilot)
 * 
 * Copies of src/pool_filter.c, window_core.h, kappa_core.h at 34cbe53 with one change: `--count-depth D` makes
 * search2 count the nodes it enters at each depth (0 = root) and never stop at a PASS, exploring the whole tree to
 * depth D (D = T: the whole tree; `complete=` = row multisets meeting every test). Output per graph:
 * `<g6> nodes=N d0=.. d1=.. ... complete=C t=..`. Without --count-depth it is pool_filter (same verdicts; tested).
 * 
 * Purpose (the user, 2026-10-29): size the B-side search for the eq N = 26 degree-11 graphs left at 14:10:14 -- the
 * row layer of that search is exactly this tree (B vertices' rows chosen one at a time under the window bounds,
 * triples, quads, struct tests); B's internal edges are a second layer per complete multiset.
 * 
 * --edge-search (2026-10-29, edge_search.h): at every complete multiset choose the pick-pick edges (pair table, degree
 * bounds, exact forbidden-set test per pick); per graph "result=REFUTED / WITNESS / UNKNOWN" and "WITNESS <g6>" lines.
 * Build: gcc -O3 -march=x86-64-v2 -I. -o pf_count pool_filter.c
 * Tests: tests/test_bside_pilot.sh (counting), tests/test_bside_edge_search.sh (the 2 known order-26 witnesses found)
 * How both layers work, in u / A / B terms: JOURNAL.md 2026-10-29 "How the B-side search works".
 */
/* pool_filter -- pilot: can a candidate non-neighbourhood B still occur in a witness?
 *
 * Setting (gluing at a vertex u of degree t): H = u + A + B, A = N(u) (t vertices), B = non-N(u).
 * Each A-vertex a has a row m_a = its neighbours in B. If H is clean then:
 *   (1) every row is a depth-0 mask of B (B + u + a clean)          -- input: glue --depth0-list
 *   (2) every pair of rows is compatible (B + u + a + a' clean for some a-a' adjacency)
 *   (3) column sums: b in B has final degree deg_B(b) + #{a : b in m_a} in [lo, hi]
 *   (4) total: sum |m_a| = sum_a (final degree of a) - t - 2 e(A), final degrees in [lo, hi],
 *       e(A) in [eAmin, eAmax]  ->  sum |m_a| in [t*lo - t - 2 eAmax, t*hi - t - 2 eAmin]
 * So B survives only if some multiset of t rows satisfies (1)-(4). Rows are chosen in
 * nondecreasing mask index (sound: sort A by row). PASS = such a multiset found;
 * PRUNE = search exhausted (B cannot be non-N(u) of a degree-t vertex in any order-N witness
 * with all degrees in [lo, hi]); UNKNOWN = node limit.
 *
 * Input lines: "<B g6> <mask> <mask> ..." (glue --depth0-list output; masks over B, bit i = vertex i).
 * --complement-input: complement the input graph and its masks first (A-side lists -> kappa').
 * Usage: pool_filter --t T --lo L --hi H --omega W --alpha A [--minreg 6] [--eA EMIN EMAX]
 *                    [--node-limit N] [--slow-compat] [--check-compat] < lists
 * --windows T:LO:HI[,T:LO:HI...] (2026-10-07): several window tests on each graph in one pass -- the pair table (98% of
 * the time) is built once, then the window search runs once per window; one line per graph,
 * "<g6> masks=N wT:LO:HI=PASS|PRUNE|UNKNOWN ... t=<seconds>" (replaces --t/--lo/--hi; node limit per window).
 * --no-prefilter (2026-10-16): window tests without the capacity pre-filter (see prefilter(); default on, decides many
 * graphs before the pair table is built; stderr reports how many window tests it decided).
 * --triple-memo-bits N (2026-10-27): the triple memo holds 2^N bitsets (default 18; memory ~8 * CW << N bytes). Exact at any
 * size -- only the time changes (fewer evictions, fewer refills); 21 for the post-pass on B with 1,000+ rows.
 * --colour-clique (with --kappa, 2026-10-15): kappa's clique by the colouring branch and bound (kappa_core.h KC_COLCLIQUE):
 * same kappa, different node counts.
 * --mu-window / --mu-window-cap C / --clique-bound / --demand-bounds (2026-10-16, window tests, opt-in): twin limits
 * as repeat caps; a weighted colouring bound on the remaining picks (and per column short of its lower bound); with
 * --demand-bounds also the minimum-coverage bound per column and incidence-total bounds on all columns and on the two
 * most deficient ones (chatgpt_ideas27). Each only removes multisets no real graph can give; tests/test_pool_filter_mu_window.sh.
 * --print-mu (2026-10-17): print each row's twin limit mu_of ("<g6> mu=m1,... cap=C"; C = the effective MUCAP), for checks.
 * --print-masks (with --kappa): append " masklist=m1,m2,..." (the input masks, before any
 * --complement-input) to every printed/reported line, so a combined run keeps the depth-0 lists.
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define KC_TLS                      /* single-threaded: plain globals */
#include "kappa_core.h"
#include "window_core.h"
static int QUADDUMP = 0;   /* --quad-dump (test only) */
#define MAXN KC_MAXN
#define T wc_T                      /* the current window, kept in window_core.h */
#define LO wc_LO
#define HI wc_HI

static int KAPPA = 0, COMPLEMENT_INPUT = 0, PRINT_MASKS = 0, OLD_SEARCH = 0, PRINT_MU = 0;

static int chosen[64], nch;
static int search(int *cand, int nc, int left, int sumsz) {
    if (left == 0) {
        if (sumsz < SMIN || sumsz > SMAX) return 0;
        for (int b = 0; b < nb; b++) if (col[b] < cmin[b] || col[b] > cmax[b]) return 0;
        return 1;
    }
    if (++nodes > NODE_LIMIT) return -1;
    for (int b = 0; b < nb; b++) if (cmin[b] - col[b] > left) return 0;     /* cannot reach column min */
    /* look-ahead (2026-10-06; only cuts branches with no solution): every remaining pick is one of cand (rows are
     * chosen in nondecreasing order), so the size total stays within left * [min, max] candidate size, every column
     * that still needs neighbours must lie in some candidate, and the total still needed must fit in left picks */
    if (nc == 0) return 0;
    {   int smin = 99, smax = -1; uint32_t cover = 0;
        for (int ci = 0; ci < nc; ci++) { uint32_t m = mk[cand[ci]]; int z = __builtin_popcount(m); cover |= m;
            if (z < smin) smin = z; if (z > smax) smax = z; }
        if (sumsz + left * smin > SMAX || sumsz + left * smax < SMIN) return 0;
        int need = 0;
        for (int b = 0; b < nb; b++) { int d = cmin[b] - col[b]; if (d > 0) { if (!(cover >> b & 1)) return 0; need += d; } }
        if (need > left * smax) return 0;
    }
    int *nxt = malloc(sizeof(int) * (nc ? nc : 1));
    for (int ci = 0; ci < nc; ci++) {
        int c = cand[ci]; uint32_t m = mk[c];
        int sz = __builtin_popcount(m), okc = 1;
        for (int b = 0; b < nb && okc; b++) if ((m >> b & 1) && col[b] + 1 > cmax[b]) okc = 0;
        if (!okc) continue;
        if (nch && chosen[nch - 1] == c && !compat(c, c)) continue;
        int nn = 0;
        for (int di = ci; di < nc; di++) { int d = cand[di]; if (d == c ? compat(c, c) : compat(c, d)) nxt[nn++] = d; }
        if (nn == 0 && left > 1) continue;
        for (int b = 0; b < nb; b++) if (m >> b & 1) col[b]++;
        chosen[nch++] = c;
        int r = search(nxt, nn, left - 1, sumsz + sz);
        nch--;
        for (int b = 0; b < nb; b++) if (m >> b & 1) col[b]--;
        if (r != 0) { free(nxt); return r; }
    }
    free(nxt);
    return 0;
}

static int read_g6(const char *s, uint32_t *adj) {
    int n = s[0] - 63; memset(adj, 0, sizeof(uint32_t) * MAXN);
    int bp = 0; const char *p = s + 1;
    for (int j = 1; j < n; j++) for (int i = 0; i < j; i++) {
        if (((p[bp / 6] - 63) >> (5 - bp % 6)) & 1) { adj[i] |= 1u << j; adj[j] |= 1u << i; }
        bp++;
    }
    return n;
}

int main(int argc, char **argv) {
    /* Worker mode (coord.py/worker.py convention, --kappa only):
     *   pool_filter <k> <input> <output_base> --kappa [options] [--report-min R]
     * input = mask-list lines; writes <output_base>.g6 with one "HIST <order> <kappa>:<count> ..."
     * line for the batch (always), full lines only for graphs with kappa >= R or that hit the
     * node limit ("<g6> masks=.. kappa=..[+] ..."), then COUNT <order> <lines> and DONE <graphs>.
     * <k> sets --minreg. */
    int first = 1, worker = 0, report_min = 1 << 30; FILE *in = stdin, *out = stdout; char outpath[4096];
    if (argc >= 4 && argv[1][0] >= '0' && argv[1][0] <= '9' && argv[2][0] != '-' && argv[3][0] != '-') {
        worker = 1; MINREG = atoi(argv[1]);
        in = fopen(argv[2], "r"); if (!in) { fprintf(stderr, "cannot open %s\n", argv[2]); return 1; }
        snprintf(outpath, sizeof outpath, "%s.g6", argv[3]);
        out = fopen(outpath, "w"); if (!out) { fprintf(stderr, "cannot write %s\n", outpath); return 1; }
        first = 4;
    }
    long hist[64] = {0}; long processed = 0, written = 0; int horder = 0;
    int nwin = 0, WT[64], WLO[64], WHI[64];
    for (int i = first; i < argc; i++) {
        if (!strcmp(argv[i], "--t")) T = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--lo")) LO = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--hi")) HI = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--omega")) OMEGA = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--alpha")) ALPHA = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--minreg")) MINREG = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--maxreg")) KMAXREG = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--eA")) { EAMIN = atoi(argv[++i]); EAMAX = atoi(argv[++i]); }
        else if (!strcmp(argv[i], "--node-limit")) NODE_LIMIT = atol(argv[++i]);
        else if (!strcmp(argv[i], "--kappa")) KAPPA = 1;
        else if (!strcmp(argv[i], "--print-mu")) { PRINT_MU = 1; KAPPA = 1; }   /* twin limit of every row (MUCAP = --mu-cap) */
        else if (!strcmp(argv[i], "--colour-clique")) KC_COLCLIQUE = 1;
        else if (!strcmp(argv[i], "--triple-memo-bits") && i + 1 < argc) { TRI_BITS = atoi(argv[++i]); if (TRI_BITS < 10 || TRI_BITS > 26) { fprintf(stderr, "--triple-memo-bits: 10..26\n"); return 1; } }
        else if (!strcmp(argv[i], "--complement-input")) COMPLEMENT_INPUT = 1;
        else if (!strcmp(argv[i], "--mu-cap")) MUCAP = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--mu-window")) MUWIN = 1;
        else if (!strcmp(argv[i], "--mu-window-cap") && i + 1 < argc) MUWCAP = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--clique-bound")) CLIQUEB = 1;
        else if (!strcmp(argv[i], "--demand-bounds")) { DEMANDB = 1; CLIQUEB = 1; }
        else if (!strcmp(argv[i], "--triple-window")) TRIW = 1;
        else if (!strcmp(argv[i], "--triple-prop")) TRIW = TRIPROP = 1;
        else if (!strcmp(argv[i], "--a-degrees")) DEGA = 1;
        else if (!strcmp(argv[i], "--quad-window")) QUADW = TRIW = 1;   /* window_core.h: every 4 chosen rows realisable */
        else if (!strcmp(argv[i], "--struct-test")) STRUCTT = TRIW = 1; /* window_core.h: the K_s / I_t that A must contain */
        else if (!strcmp(argv[i], "--struct-root-stats")) SRSTATS = 1;  /* statistics only; needs a --triple-* option */
        else if (!strcmp(argv[i], "--struct-root")) STRUCTROOT = TRIW = 1; /* window_core.h: structure test on all candidates */
        else if (!strcmp(argv[i], "--struct-root-fast")) STRUCTROOT = TRIW = SRFAST = 1; /* the same, bitset search + relaxed first pass */
        else if (!strcmp(argv[i], "--quad-dump")) QUADDUMP = QUADW = TRIW = 1, PREFILTER = 0;   /* test only: quad_ok per 4-set */
        else if (!strcmp(argv[i], "--report-min")) report_min = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--slow-compat")) FASTCOMPAT = 0;
        else if (!strcmp(argv[i], "--print-masks")) PRINT_MASKS = 1;
        else if (!strcmp(argv[i], "--count-depth") && i + 1 < argc) CNTD = atoi(argv[++i]);   /* bside pilot */
        else if (!strcmp(argv[i], "--edge-search")) EDGES = 1;   /* bside pilot: the B-edge layer at every leaf */
        else if (!strcmp(argv[i], "--edge-node-limit") && i + 1 < argc) ES_NODE_LIMIT = atol(argv[++i]);
        else if (!strcmp(argv[i], "--old-search")) OLD_SEARCH = 1;
        else if (!strcmp(argv[i], "--check-compat")) CHECKCOMPAT = 1;
        else if (!strcmp(argv[i], "--no-bulk-compat")) BULKCOMPAT = 0;
        else if (!strcmp(argv[i], "--no-prefilter")) PREFILTER = 0;
        else if (!strcmp(argv[i], "--windows") && i + 1 < argc) {
            for (char *q = strtok(argv[++i], ","); q; q = strtok(NULL, ",")) {
                if (nwin == 64 || sscanf(q, "%d:%d:%d", &WT[nwin], &WLO[nwin], &WHI[nwin]) != 3 || WT[nwin] < 1) {
                    fprintf(stderr, "bad --windows entry %s\n", q); return 1; }
                nwin++; }
            if (!nwin) { fprintf(stderr, "empty --windows\n"); return 1; } }
        else { fprintf(stderr, "bad arg %s\n", argv[i]); return 1; }
    }
    if (worker && !KAPPA) { fprintf(stderr, "worker mode supports --kappa only\n"); return 1; }
    if (nwin && (worker || KAPPA || OLD_SEARCH || T || HI)) {
        fprintf(stderr, "--windows replaces --t/--lo/--hi; not with --kappa, --old-search or the worker form\n"); return 1; }
    if (nwin) { T = WT[0]; HI = WHI[0]; }   /* only to pass the check below */
    if (KAPPA) { if (!T) T = 1; if (!HI) HI = 1; }
    if (EDGES && !TRIW) { fprintf(stderr, "--edge-search needs a triple option (--triple-prop / --triple-window): it reads the rows from TSTK\n"); return 1; }
    if (EDGES && nwin != 1) { fprintf(stderr, "--edge-search needs exactly one --windows window\n"); return 1; }
    if (!T || !HI || !OMEGA || !ALPHA) { fprintf(stderr, "need --t --lo --hi --omega --alpha\n"); return 1; }
    static char line[1 << 20]; long lineno = 0;
    while (fgets(line, sizeof line, in)) {
        lineno++;
        if (!strncmp(line, "COUNT", 5) || !strncmp(line, "DONE", 4)) continue;
        char *tok = strtok(line, " \n"); if (!tok) continue;
        { const char *why; if (g6_check(tok, MAXN, &why) < 0) {
            fprintf(stderr, "pool_filter: input line %ld: bad g6 '%.80s': %s\n", lineno, tok, why); return 1; } }
        char g6[64]; strncpy(g6, tok, 63); g6[63] = 0;
        nb = read_g6(g6, Bg);
        if (nb + 3 > 31) { fprintf(stderr, "too large\n"); return 1; }
        int cap = 1024; mk = malloc(sizeof(uint32_t) * cap); nm = 0;
        while ((tok = strtok(NULL, " \n"))) { if (nm == cap) { cap *= 2; mk = realloc(mk, sizeof(uint32_t) * cap); } mk[nm++] = (uint32_t)strtoul(tok, 0, 10); }
        static char maskstr[1 << 20]; maskstr[0] = 0;
        if (PRINT_MASKS) {   /* the input masks as given (before any --complement-input) */
            int pos = snprintf(maskstr, sizeof maskstr, " masklist=");
            for (int q = 0; q < nm && pos < (int)sizeof maskstr - 16; q++)
                pos += snprintf(maskstr + pos, sizeof maskstr - pos, q ? ",%u" : "%u", mk[q]);
        }
        if (COMPLEMENT_INPUT) {
            /* A-side depth-0 lists ("<A g6> <column mask> ..."): complement A and every mask,
             * so the columns become rows of the complement (target swaps, e.g. (5,6) -> (6,5));
             * the printed key stays the original g6. */
            uint32_t full = (nb == 32) ? 0xffffffffu : ((1u << nb) - 1);
            for (int v = 0; v < nb; v++) Bg[v] = ~Bg[v] & full & ~(1u << v);
            for (int q = 0; q < nm; q++) mk[q] = ~mk[q] & full;
        }
        clock_t c0 = clock();
        for (int b = 0; b < nb; b++) {
            int d = __builtin_popcount(Bg[b]);
            cmin[b] = LO - d < 0 ? 0 : LO - d; cmax[b] = HI - d > T ? T : HI - d; col[b] = 0;
        }
        SMIN = T * LO - T - 2 * EAMAX; SMAX = T * HI - T - 2 * EAMIN;
        int infeasible = 0;
        for (int b = 0; b < nb; b++) if (cmax[b] < cmin[b] || cmax[b] < 0) infeasible = 1;
        long id_n = (long)nm * nm; pl = malloc(id_n ? id_n : 1); memset(pl, 0xFF, id_n ? id_n : 1); built = 0;
        int prew[64] = {0}, predone = 0;   /* prew[w] = 1: window w (or the single window) pruned by the pre-filter */
        if (!KAPPA) {   /* new graph for the window tests: twin limits (window_core.h) */
            int tmax = T; for (int w = 0; w < nwin; w++) if (WT[w] > tmax) tmax = WT[w];
            wc_begin(tmax);
        }
        if (PREFILTER && !KAPPA) {
            int nw = nwin ? nwin : 1; predone = 1;
            int T0 = T, LO0 = LO, HI0 = HI;
            for (int w = 0; w < nw; w++) {
                if (nwin) { T = WT[w]; LO = WLO[w]; HI = WHI[w]; }
                int inf = 0;
                for (int b = 0; b < nb; b++) {
                    int d = __builtin_popcount(Bg[b]);
                    cmin[b] = LO - d < 0 ? 0 : LO - d; cmax[b] = HI - d > T ? T : HI - d;
                    if (cmax[b] < cmin[b] || cmax[b] < 0) inf = 1;
                }
                SMIN = T * LO - T - 2 * EAMAX; SMAX = T * HI - T - 2 * EAMIN;
                if (!inf) { pre_tests++; if (prefilter()) { prew[w] = 1; pre_pruned++; } else predone = 0; }
            }
            T = T0; LO = LO0; HI = HI0;
            for (int b = 0; b < nb; b++) {   /* restore the single-window bounds computed above */
                int d = __builtin_popcount(Bg[b]);
                cmin[b] = LO - d < 0 ? 0 : LO - d; cmax[b] = HI - d > T ? T : HI - d; col[b] = 0;
            }
            SMIN = T * LO - T - 2 * EAMAX; SMAX = T * HI - T - 2 * EAMIN;
        }
        if (FASTCOMPAT && BULKCOMPAT && !predone) { if ((TRIW || DEGA) && !KAPPA) KC_KEEP_BAD = &wc_pairbad; fill_pairs_bulk(); KC_KEEP_BAD = 0; }
        int *cand = malloc(sizeof(int) * (size_t)(nm > 0 ? nm : 1)); for (int i = 0; i < nm; i++) cand[i] = i;
        nodes = 0; nch = 0;
        if (PRINT_MU) {   /* "<g6> mu=m1,m2,..." in row order: the twin limit mu_of (a value equal to MUCAP is a lower bound) */
            printf("%s mu=", g6); for (int q = 0; q < nm; q++) printf(q ? ",%d" : "%d", mu_of(mk[q])); printf(" cap=%d\n", MUCAP);
            free(cand); free(pl); free(mk); continue;
        }
        if (KAPPA) {
            int so; int k = kappa(&so);
            if (!worker) {
                printf("%s masks=%d kappa=%d%s self_compatible=%d maxmu=%d nodes=%ld%s\n", g6, nm, k, nodes > NODE_LIMIT ? "+" : "", so, maxmu, nodes, maskstr);
                fflush(stdout);
            } else {
                processed++; horder = nb; hist[k < 63 ? k : 63]++;
                if (k >= report_min || nodes > NODE_LIMIT) {
                    fprintf(out, "%s masks=%d kappa=%d%s self_compatible=%d maxmu=%d nodes=%ld%s\n", g6, nm, k, nodes > NODE_LIMIT ? "+" : "", so, maxmu, nodes, maskstr);
                    written++;
                }
            } free(cand); free(pl); free(mk); continue;
        }
        if (QUADDUMP) {   /* "<g6> i.j.k.l=0|1 ..." for every sorted 4-multiset with all pairs compatible and all four
                           * triples passing triple_ok (tests/test_window_core_quad.sh); "<g6> notri" without triple tables */
            if (!wc_tbl) wc_tables();
            printf("%s", g6);
            if (!wc_tri_on) printf(" notri");
            else for (int a = 0; a < nm; a++) for (int b = a; b < nm; b++) for (int c = b; c < nm; c++) for (int d = c; d < nm; d++) {
                int r4[4] = {a, b, c, d}, ok = 1;
                for (int x = 0; x < 4 && ok; x++) for (int y = x + 1; y < 4 && ok; y++) ok = CB[(long)r4[x] * CW + r4[y] / 64] >> (r4[y] % 64) & 1;
                for (int z = 0; z < 4 && ok; z++) { int t3[3], q = 0; for (int x = 0; x < 4; x++) if (x != z) t3[q++] = r4[x];
                    ok = triple_ok(t3[0], t3[1], t3[2]); }
                if (ok) printf(" %d.%d.%d.%d=%d", a, b, c, d, quad_ok(d, b, a, c));
            }
            printf("\n"); fflush(stdout);
            wc_end(); free(cand); free(pl); free(mk); continue;
        }
        if (nwin) {   /* several windows: pair table once, search per window */
            static char res[64 * 32]; int pos = 0; res[0] = 0; char sr[65];
            for (int w = 0; w < nwin; w++) {
                wc_sr_char = '-';
                int rw = prew[w] ? 0 : wc_window(WT[w], WLO[w], WHI[w], 0);
                sr[w] = wc_sr_char;
                pos += snprintf(res + pos, sizeof res - pos, " w%d:%d:%d=%s", WT[w], WLO[w], WHI[w], rw == 1 ? "PASS" : rw == 0 ? "PRUNE" : "UNKNOWN");
            }
            sr[nwin] = 0;
            if (SRSTATS) pos += snprintf(res + pos, sizeof res - pos, " sroot=%s", sr);   /* per window: F . ? - */
            wc_end();
            if (EDGES) {  /* bside pilot: the whole row tree, the edge search at every leaf */
                printf("%s masks=%d window_nodes=%ld%s complete=%ld edge_nodes=%ld%s completions=%ld result=%s t=%.3f\n", g6, nm,
                       nodes, nodes > NODE_LIMIT ? "(limit)" : "", CNT_LEAF, ES_NODES, ES_HIT ? "(limit)" : "", ES_WIT,
                       (nodes > NODE_LIMIT || ES_HIT) ? "UNKNOWN" : ES_WIT ? "WITNESS" : "REFUTED", (double)(clock() - c0) / CLOCKS_PER_SEC);
                CNT_LEAF = ES_LEAVES = ES_NODES = ES_WIT = 0; ES_HIT = 0; memset(CNT, 0, sizeof CNT);
            } else
            if (CNTD) {   /* bside pilot: per-depth node counts of the (last) window's search */
                printf("%s masks=%d count-depth=%d nodes=%ld%s", g6, nm, CNTD, nodes, nodes > NODE_LIMIT ? "(limit)" : "");
                for (int d = 0; d <= CNTD && d < 64; d++) printf(" d%d=%ld", d, CNT[d]);
                printf(" complete=%ld t=%.3f\n", CNT_LEAF, (double)(clock() - c0) / CLOCKS_PER_SEC);
                memset(CNT, 0, sizeof CNT); CNT_LEAF = 0;
            } else
            printf("%s masks=%d%s t=%.3f\n", g6, nm, res, (double)(clock() - c0) / CLOCKS_PER_SEC);
            fflush(stdout);
            free(cand); free(pl); free(mk); continue;
        }
        int r;
        if (infeasible || prew[0]) r = 0;
        else if (OLD_SEARCH) r = search(cand, nm, T, 0);
        else { int T1 = T, L1 = LO, H1 = HI; r = wc_window(T1, L1, H1, 0); }
        wc_end();
        double tt = (double)(clock() - c0) / CLOCKS_PER_SEC;
        printf("%s masks=%d result=%s nodes=%ld t=%.3f\n", g6, nm, r == 1 ? "PASS" : r == 0 ? "PRUNE" : "UNKNOWN", nodes, tt);
        fflush(stdout);
        free(cand); free(pl); free(mk);
    }
    if (SRSTATS || STRUCTROOT) fprintf(stderr, "pool_filter: struct root: %ld windows, %ld would be refuted before the search, %ld over the step budget;"
                         " leaf struct tests %ld, rejected %ld; quad tests %ld (memo hits %ld), unrealisable %ld\n",
                         sr_windows, sr_fail, sr_budget, struct_tests, struct_rej, quad_tests, quad_hits, quad_bad);
    if (PREFILTER && pre_tests) fprintf(stderr, "pool_filter: pre-filter decided %ld of %ld window tests before the pair table\n", pre_pruned, pre_tests);
    if (TRIW) fprintf(stderr, "pool_filter: triple memo 2^%d slots: %ld fills, %ld evictions\n", TRI_BITS, tri_fills_n, tri_evict);
    if (worker) {
        fprintf(out, "HIST %d", horder);
        for (int k = 0; k < 64; k++) if (hist[k]) fprintf(out, " %d:%ld", k, hist[k]);
        fprintf(out, "\n"); written++;
        fprintf(out, "COUNT %d %ld\n", horder, written);
        fprintf(out, "DONE %ld\n", processed);
        fclose(out); fclose(in);
    }
    return 0;
}
