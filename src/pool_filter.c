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
 * --classical (2026-12-01): classical Ramsey targets (no regular size forbidden); tests/test_pool_filter_classical.sh.
 * Usage: pool_filter --t T --lo L --hi H --omega W --alpha A [--minreg 6] [--eA EMIN EMAX]
 *                    [--node-limit N] [--slow-compat] [--check-compat] < lists
 * --windows T:LO:HI[,T:LO:HI...] (2026-10-07): several window tests on each graph in one pass -- the pair table (98% of
 * the time) is built once, then the window search runs once per window; one line per graph,
 * "<g6> masks=N wT:LO:HI=PASS|PRUNE|UNKNOWN ... t=<seconds>" (replaces --t/--lo/--hi; node limit per window).
 * A window T:D1/D2/... (2026-11-12) allows only the degrees in the set {D1, D2, ...} (window_core.h wc_DSET); its result
 * is labelled wT:D1/D2/...; an interval written as a set (15:10/11/12/13/14/15) gives the interval's verdicts.
 * --show-nodes (2026-10-30, with --windows; the user: print the node count so the right --node-limit is seen in one
 * run): " nodes=n1,n2,..." before " t=", the window search's node count per window (the counter --node-limit caps; 0
 * when the bounds or the pre-filter decide the window; > the limit means UNKNOWN by the limit).
 * --progress [--progress-probes P] (2026-11-21, with --windows; the user: "add the top-level progress report with the rough
 * estimate"): " prog=k0/n0:k1/n1" and " est=E" per window after nodes=, "-" for decided windows; for an UNKNOWN window, the
 * branch the search was in when it hit the limit (k of n candidate rows at depths 0 and 1) and Knuth's random-probe estimate
 * of the full search's node count (P probes, default 1000, fixed seed). " pest=Q" (the user, same day: "add the nodes / (k0/n0)
 * estimate too"): the nodes spent divided by the share k0 / n0 of depth-0 branches reached -- an overestimate when later
 * branches are smaller (they usually are). window_core.h (above search2) has the method. Verdicts
 * and node counts unchanged; probes cost ~1 s per graph on t29's case-16 end checks. tests/test_pool_filter_progress.sh.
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
 * --kappa-min K (2026-10-30, window tests; the user: the kappa' filter for N = 18 maximum degree 13 on the fleet): before
 * the window search, decide "kappa >= K?" (kappa_core.h decision mode KC_TARGET = K, the same compatibility and twin
 * weights as --kappa) and PRUNE every window of a graph with kappa < K -- the lemma |B| <= kappa(rows): a B of order T
 * gives T pairwise-compatible rows (twins up to their limit), so a window of T >= K rows needs kappa >= K. Needs
 * K <= every window's T and --mu-cap >= K (a capped twin weight is still >= K); a kappa search over the node limit
 * prunes nothing; K = 0 (default) is off. Output lines unchanged (nodes=0 for those windows); stderr: how many it pruned.
 * --print-mu (2026-10-17): print each row's twin limit mu_of ("<g6> mu=m1,... cap=C"; C = the effective MUCAP), for checks.
 * --print-masks (with --kappa): append " masklist=m1,m2,..." (the input masks, before any
 * --complement-input) to every printed/reported line, so a combined run keeps the depth-0 lists.
 * --compute-rows [--prefix-reuse] (2026-11-07, the user: one binary instead of glue_mac --list-rows | pool_filter):
 * input lines are plain g6 B (fields after the g6 ignored); the rows are computed here by glue_mac's code (rows_core.h
 * rows_incremental, --prefix-reuse as glue_mac's), and a B with no row prints nothing -- the same output as
 * "glue_mac --omega W --alpha A [--minreg/--maxreg] --list-rows | pool_filter ..." (tests/test_pool_filter_compute_rows.sh).
 * Not with --complement-input.
 * --complement-graph (2026-11-07, with --compute-rows; the fleet has no portable complg): each input graph is complemented
 * as read (nauty complg's map, same labelling) and its g6 rewritten, so the output equals "complg -q | pool_filter
 * --compute-rows ..." byte for byte (tests/test_pool_filter_compute_rows.sh).
 */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#define KC_TLS                      /* single-threaded: plain globals */
#include "kappa_core.h"
#include "window_core.h"
#include "rows_core.h"         /* --compute-rows: glue_mac's rows_incremental (+ --prefix-reuse) */
static int QUADDUMP = 0;   /* --quad-dump (test only) */
#define MAXN KC_MAXN
#define T wc_T                      /* the current window, kept in window_core.h */
#define LO wc_LO
#define HI wc_HI

static int COMPUTE_ROWS = 0, COMPLEMENT_GRAPH = 0;
static int KAPPA = 0, COMPLEMENT_INPUT = 0, PRINT_MASKS = 0, OLD_SEARCH = 0, PRINT_MU = 0;
static int RELABEL_ASC = 0;   /* --relabel-asc (2026-11-19, Fable prune review B2): B renumbered by ascending degree */
static int cmp_u32(const void *a, const void *b) { uint32_t x = *(const uint32_t *)a, y = *(const uint32_t *)b; return x < y ? -1 : x > y; }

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

/* --help (2026-11-03): every option, one line each (the header comment above has the details); tests/test_option_docs.sh
 * checks that every option parsed in main() appears here. */
static const char *PF_HELP =
    "usage: pool_filter --t T --lo L --hi H --omega W --alpha A [options] < lists      (one window)\n"
    "       pool_filter --windows T:LO:HI[,...] --omega W --alpha A [options] < lists  (several windows per graph)\n"
    "       pool_filter --kappa --omega W --alpha A [options] < lists                  (kappa of each B)\n"
    "       pool_filter <k> <input> <output_base> --kappa [--report-min R] ...         (worker form)\n"
    "  --t T --lo L --hi H: one window (T rows, final B degrees in [L, H]); --windows T:LO:HI,...: several;\n"
    "           a window T:D1/D2/... allows only the degrees D1, D2, ... (a degree set, e.g. 15:10/13/14/15)\n"
    "  --omega W --alpha A: the target; --minreg R / --maxreg M: forbidden regular sizes; --eA EMIN EMAX: e(A) bounds\n"
    "  --classical: classical Ramsey (no regular size forbidden, only K_W and I_A; the structure test uses R(s,t));\n"
    "           twin limits are then large and their search slow: give --mu-cap C (kappa needs C >= its threshold)\n"
    "           with --kappa, and --mu-window-cap C with --mu-window (the default cap 18 can run for hours)\n"
    "  --node-limit N: search node limit (over it = UNKNOWN); --show-nodes: node count per window (with --windows)\n"
    "  --progress [--progress-probes P]: with --windows, per window \" prog=k0/n0:k1/n1\" (where an UNKNOWN search stopped:\n"
    "           branch k of n at depths 0 and 1) and \" est=E\" (random-probe estimate of its full node count, P probes,\n"
    "           default 1000) and \" pest=Q\" (nodes / (k0 / n0)); \"-\" for decided windows\n"
    "  --no-prefilter: no capacity pre-filter before the pair table\n"
    "  --mu-window / --mu-window-cap C: twin limits as repeat caps; --clique-bound: colouring bound;\n"
    "  --demand-bounds: coverage and incidence-total bounds (implies --clique-bound)\n"
    "  --triple-window / --triple-prop: every triple of chosen rows jointly clean (prop: restrict candidates too);\n"
    "  --quad-window: every 4 chosen rows; --a-degrees: A-vertex degree bounds; --struct-test: the K_s / I_t A must hold;\n"
    "  --pos-degrees: deg_A of each position in [T - N(s-1,t-1), N(s-2,t) - 1] (the family's N, else classical R): row\n"
    "           sizes, size totals and (with --a-degrees) the A-degree checks; stderr: rows cut by the size range\n"
    "  --a-degrees-future: --a-degrees with the remaining picks' adjacency read from the candidate set (needs the triple tables)\n"
    "  --struct-root / --struct-root-fast: the structure test on all candidates first; --struct-root-stats: its statistics\n"
    "  --triple-memo-bits N: triple memo size 2^N (10..26, default 18; time only)\n"
    "  --kappa-min K: prune every window of a graph with kappa < K first (needs K <= every T, --mu-cap >= K)\n"
    "  --kappa: compute kappa (twin-weighted compatible rows); --mu-cap C: twin weight cap; --colour-clique: kappa's\n"
    "           clique by colouring branch and bound; --report-min R (worker form): full lines for kappa >= R\n"
    "  --complement-input: complement each graph and its masks first (A-side lists)\n"
    "  --relabel-asc: renumber B by ascending degree before the search (same verdicts; time / node counts only)\n"
    "  --compute-rows: input is plain g6 B; compute the rows here (as glue_mac --list-rows; no row: no line);\n"
    "  --prefix-reuse (with --compute-rows): reuse row levels across consecutive B with shared leading vertices\n"
    "  --complement-graph (with --compute-rows): complement each input graph first (as nauty complg; the output key\n"
    "           is the complement's g6) -- A-side screens without a complg process\n"
    "  --print-mu: each row's twin limit; --print-masks (with --kappa): append the input masks\n"
    "  --old-search: the pre-2026-10-06 row search; --slow-compat / --no-bulk-compat: older pair-table paths;\n"
    "  --check-compat: compare the pair table with the slow test (exit 3); --quad-dump: quad test per 4-set (tests)\n"
    "  --help / -h: this text\n";
int main(int argc, char **argv) {
    for (int i = 1; i < argc; i++) if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) { fputs(PF_HELP, stdout); return 0; }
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
    int nwin = 0, WT[64], WLO[64], WHI[64], SHOWNODES = 0; uint64_t WSET[64] = {0}; char WLAB[64][96];
    int WCOL[64]; uint64_t WCSET[64] = {0}; for (int w = 0; w < 64; w++) WCOL[w] = -1;   /* @c=E1/E2/...: column c's own set */ int KMIN = 0; long kmin_pruned = 0, kmin_tests = 0;
    for (int i = first; i < argc; i++) {
        if (!strcmp(argv[i], "--t")) T = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--lo")) LO = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--hi")) HI = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--omega")) OMEGA = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--alpha")) ALPHA = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--minreg")) MINREG = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--maxreg")) KMAXREG = atoi(argv[++i]);
        /* --classical (2026-12-01, the R(4,6) / R(5,5) pilots, TODO): no regular size is forbidden, so only the
         * OMEGA-clique and the ALPHA-independent set count -- every size test is (k >= MINREG && k <= KMAXREG) ||
         * k == OMEGA || k == ALPHA, and graphs have at most 32 vertices; the order-6 relaxation (sf_order6) is off and
         * thr() falls back to its classical Ramsey table. Same as --minreg 1048576; a later --minreg overrides it.
         * Twin limits (mu_of) are no longer cut by regular sets: at the default --mu-cap 18 the target (4,5) on the
         * B + u clean graphs of orders 3-6 ran > 35 min without finishing (cap 4 / 8: < 0.1 s for 121 graphs), so pass a cap; a capped mu is a lower bound (kappa needs
         * cap >= its threshold, --kappa-min checks that), as a window repeat cap it counts as unlimited (sound). */
        else if (!strcmp(argv[i], "--classical")) MINREG = 1 << 20;
        else if (!strcmp(argv[i], "--eA")) { EAMIN = atoi(argv[++i]); EAMAX = atoi(argv[++i]); }
        else if (!strcmp(argv[i], "--node-limit")) NODE_LIMIT = atol(argv[++i]);
        else if (!strcmp(argv[i], "--show-nodes")) SHOWNODES = 1;
        else if (!strcmp(argv[i], "--progress")) wc_progress = 1;
        else if (!strcmp(argv[i], "--progress-probes") && i + 1 < argc) { wc_progress = 1; wc_probes = atol(argv[++i]); }
        else if (!strcmp(argv[i], "--kappa")) KAPPA = 1;
        else if (!strcmp(argv[i], "--print-mu")) { PRINT_MU = 1; KAPPA = 1; }   /* twin limit of every row (MUCAP = --mu-cap) */
        else if (!strcmp(argv[i], "--colour-clique")) KC_COLCLIQUE = 1;
        else if (!strcmp(argv[i], "--triple-memo-bits") && i + 1 < argc) { TRI_BITS = atoi(argv[++i]); if (TRI_BITS < 10 || TRI_BITS > 26) { fprintf(stderr, "--triple-memo-bits: 10..26\n"); return 1; } }
        else if (!strcmp(argv[i], "--complement-input")) COMPLEMENT_INPUT = 1;
        else if (!strcmp(argv[i], "--relabel-asc")) RELABEL_ASC = 1;
        else if (!strcmp(argv[i], "--compute-rows")) COMPUTE_ROWS = 1;
        else if (!strcmp(argv[i], "--complement-graph")) COMPLEMENT_GRAPH = 1;
        else if (!strcmp(argv[i], "--prefix-reuse")) g_prefix = 1;
        else if (!strcmp(argv[i], "--mu-cap")) MUCAP = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--mu-window")) MUWIN = 1;
        else if (!strcmp(argv[i], "--mu-window-cap") && i + 1 < argc) MUWCAP = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--clique-bound")) CLIQUEB = 1;
        else if (!strcmp(argv[i], "--demand-bounds")) { DEMANDB = 1; CLIQUEB = 1; }
        else if (!strcmp(argv[i], "--triple-window")) TRIW = 1;
        else if (!strcmp(argv[i], "--triple-prop")) TRIW = TRIPROP = 1;
        else if (!strcmp(argv[i], "--a-degrees")) DEGA = 1;
        else if (!strcmp(argv[i], "--pos-degrees")) POSDEG = 1;   /* window_core.h POSDEG (2026-12-01) */
        else if (!strcmp(argv[i], "--a-degrees-future")) { DEGA = 1; DGE = 1; }   /* (2026-11-19) implies --a-degrees */
        else if (!strcmp(argv[i], "--quad-window")) QUADW = TRIW = 1;   /* window_core.h: every 4 chosen rows realisable */
        else if (!strcmp(argv[i], "--struct-test")) STRUCTT = TRIW = 1; /* window_core.h: the K_s / I_t that A must contain */
        else if (!strcmp(argv[i], "--struct-root-stats")) SRSTATS = 1;  /* statistics only; needs a --triple-* option */
        else if (!strcmp(argv[i], "--struct-root")) STRUCTROOT = TRIW = 1; /* window_core.h: structure test on all candidates */
        else if (!strcmp(argv[i], "--struct-root-fast")) STRUCTROOT = TRIW = SRFAST = 1; /* the same, bitset search + relaxed first pass */
        else if (!strcmp(argv[i], "--quad-dump")) QUADDUMP = QUADW = TRIW = 1, PREFILTER = 0;   /* test only: quad_ok per 4-set */
        else if (!strcmp(argv[i], "--report-min")) report_min = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--slow-compat")) FASTCOMPAT = 0;
        else if (!strcmp(argv[i], "--print-masks")) PRINT_MASKS = 1;
        else if (!strcmp(argv[i], "--old-search")) OLD_SEARCH = 1;
        else if (!strcmp(argv[i], "--check-compat")) CHECKCOMPAT = 1;
        else if (!strcmp(argv[i], "--no-bulk-compat")) BULKCOMPAT = 0;
        else if (!strcmp(argv[i], "--no-prefilter")) PREFILTER = 0;
        else if (!strcmp(argv[i], "--kappa-min")) KMIN = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--windows") && i + 1 < argc) {
            for (char *q = strtok(argv[++i], ","); q; q = strtok(NULL, ",")) {
                if (nwin == 64) { fprintf(stderr, "bad --windows entry %s\n", q); return 1; }
                char *at = strchr(q, '@');   /* T:D1/D2/...@c=E1/E2/... (2026-11-16): column c's degree also in {E1, E2, ...} */
                if (at) {
                    char *e, *p; *at = 0; long cc = strtol(at + 1, &e, 10);
                    if (!strchr(q, '/') || e == at + 1 || cc < 0 || cc >= KC_MAXN || *e != '=') {
                        fprintf(stderr, "bad --windows entry %s@%s (@c=E1/E2/... needs a degree-set window T:D1/D2/...)\n", q, at + 1); return 1; }
                    WCOL[nwin] = (int)cc; WCSET[nwin] = 0;
                    for (p = e + 1; *p; ) { char *f; long d = strtol(p, &f, 10);
                        if (f == p || d < 0 || d > 63 || (*f && *f != '/')) { fprintf(stderr, "bad --windows column set %s (degrees 0..63, / between)\n", at + 1); return 1; }
                        WCSET[nwin] |= 1ULL << d; p = *f ? f + 1 : f; }
                    if (!WCSET[nwin]) { fprintf(stderr, "bad --windows column set %s (empty)\n", at + 1); return 1; }
                }
                if (strchr(q, '/')) {   /* T:D1/D2/... (2026-11-12): every degree of H in the set {D1, D2, ...} */
                    char *c = strchr(q, ':'); WSET[nwin] = 0;
                    if (!c || sscanf(q, "%d", &WT[nwin]) != 1 || WT[nwin] < 1) { fprintf(stderr, "bad --windows entry %s\n", q); return 1; }
                    for (char *p = c + 1; *p; ) { char *e; long d = strtol(p, &e, 10);
                        if (e == p || d < 0 || d > 63 || (*e && *e != '/')) { fprintf(stderr, "bad --windows entry %s (degrees 0..63, / between)\n", q); return 1; }
                        WSET[nwin] |= 1ULL << d; p = *e ? e + 1 : e; }
                    WLO[nwin] = __builtin_ctzll(WSET[nwin]); WHI[nwin] = 63 - __builtin_clzll(WSET[nwin]);
                    int L = snprintf(WLAB[nwin], sizeof WLAB[nwin], "%d:", WT[nwin]);
                    for (int d = 0; d < 64; d++) if (WSET[nwin] >> d & 1) L += snprintf(WLAB[nwin] + L, sizeof WLAB[nwin] - L, "%s%d", WLAB[nwin][L - 1] == ':' ? "" : "/", d);
                    if (WCOL[nwin] >= 0) { L += snprintf(WLAB[nwin] + L, sizeof WLAB[nwin] - L, "@%d=", WCOL[nwin]);
                        for (int d = 0; d < 64; d++) if (WCSET[nwin] >> d & 1) L += snprintf(WLAB[nwin] + L, sizeof WLAB[nwin] - L, "%s%d", WLAB[nwin][L - 1] == '=' ? "" : "/", d); }
                } else {
                    if (sscanf(q, "%d:%d:%d", &WT[nwin], &WLO[nwin], &WHI[nwin]) != 3 || WT[nwin] < 1) {
                        fprintf(stderr, "bad --windows entry %s\n", q); return 1; }
                    snprintf(WLAB[nwin], sizeof WLAB[nwin], "%d:%d:%d", WT[nwin], WLO[nwin], WHI[nwin]);
                }
                nwin++; }
            if (!nwin) { fprintf(stderr, "empty --windows\n"); return 1; } }
        else { fprintf(stderr, "bad arg %s\n", argv[i]); return 1; }
    }
    if (COMPUTE_ROWS && COMPLEMENT_INPUT) { fprintf(stderr, "--compute-rows is not for --complement-input\n"); return 1; }
    if (RELABEL_ASC) for (int w = 0; w < nwin; w++) if (WCOL[w] >= 0) {   /* a column set names a B vertex by its input number */
        fprintf(stderr, "--relabel-asc is not for column-set windows (@c=)\n"); return 1; }
    if (g_prefix && !COMPUTE_ROWS) { fprintf(stderr, "--prefix-reuse needs --compute-rows\n"); return 1; }
    if (COMPLEMENT_GRAPH && !COMPUTE_ROWS) { fprintf(stderr, "--complement-graph needs --compute-rows\n"); return 1; }
    if (worker && !KAPPA) { fprintf(stderr, "worker mode supports --kappa only\n"); return 1; }
    if (nwin && (worker || KAPPA || OLD_SEARCH || T || HI)) {
        fprintf(stderr, "--windows replaces --t/--lo/--hi; not with --kappa, --old-search or the worker form\n"); return 1; }
    if (KMIN) {
        if (KAPPA || KMIN < 1) { fprintf(stderr, "--kappa-min K: K >= 1, window tests only (not with --kappa)\n"); return 1; }
        int tmin = nwin ? WT[0] : T; for (int w = 1; w < nwin; w++) if (WT[w] < tmin) tmin = WT[w];
        if (KMIN > tmin) { fprintf(stderr, "--kappa-min %d exceeds a window's T (%d): unsound\n", KMIN, tmin); return 1; }
        if (MUCAP < KMIN) { fprintf(stderr, "--kappa-min %d needs --mu-cap >= %d\n", KMIN, KMIN); return 1; }
    }
    if (nwin) { T = WT[0]; HI = WHI[0]; }   /* only to pass the check below */
    if (KAPPA) { if (!T) T = 1; if (!HI) HI = 1; }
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
        if (COMPLEMENT_GRAPH) {   /* as nauty complg: every non-edge an edge and back; the key becomes the complement's g6 */
            uint32_t full = (nb == 32) ? 0xffffffffu : ((1u << nb) - 1);
            for (int v = 0; v < nb; v++) Bg[v] = ~Bg[v] & full & ~(1u << v);
            wr(Bg, nb, g6);   /* rows_core.h (glue_mac's g6 writer); nb <= KC_MAXN = 24, so <= 47 characters */
        }
        int cap = 1024; mk = malloc(sizeof(uint32_t) * cap); nm = 0;
        if (COMPUTE_ROWS) {   /* rows here, as glue_mac --list-rows (which writes no line for a B without rows) */
            nm = rows_incremental(&mk, &cap, 0);
            if (nm == 0) { free(mk); continue; }
        } else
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
        if (RELABEL_ASC) {   /* B renumbered by ascending degree (ties by input number), every row remapped and the rows
                              * re-sorted: an isomorphic copy of (B, rows), so PRUNE / PASS are unchanged; only the search
                              * order (node counts, UNKNOWNs at a node limit) can change. The printed key stays the input g6. */
            int ord[32], inv[32], q = 0;
            for (int d = 0; d <= nb; d++) for (int v = 0; v < nb; v++) if (__builtin_popcount(Bg[v]) == d) ord[q++] = v;
            for (int i = 0; i < nb; i++) inv[ord[i]] = i;
            uint32_t ng[32];
            for (int i = 0; i < nb; i++) { uint32_t x = Bg[ord[i]], y = 0; while (x) { int v = __builtin_ctz(x); x &= x - 1; y |= 1u << inv[v]; } ng[i] = y; }
            memcpy(Bg, ng, sizeof(uint32_t) * nb);
            for (int r = 0; r < nm; r++) { uint32_t x = mk[r], y = 0; while (x) { int v = __builtin_ctz(x); x &= x - 1; y |= 1u << inv[v]; } mk[r] = y; }
            qsort(mk, nm, sizeof(uint32_t), cmp_u32);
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
        for (int w = 0; w < nwin; w++) if (WCOL[w] >= nb) {   /* a column set on a column the graph lacks: an error, never a no-op */
            fprintf(stderr, "window %s: column %d, but %s has %d columns\n", WLAB[w], WCOL[w], g6, nb); return 1; }
        if (!KAPPA) {   /* new graph for the window tests: twin limits (window_core.h) */
            int tmax = T; for (int w = 0; w < nwin; w++) if (WT[w] > tmax) tmax = WT[w];
            wc_begin(tmax);
        }
        if (PREFILTER && !KAPPA) {
            int nw = nwin ? nwin : 1; predone = 1;
            int T0 = T, LO0 = LO, HI0 = HI;
            for (int w = 0; w < nw; w++) {
                if (nwin) { T = WT[w]; LO = WLO[w]; HI = WHI[w]; wc_DSET = WSET[w]; wc_CCOL = WCOL[w]; wc_CSET = WCSET[w]; }
                int inf = wc_bounds(T, LO, HI);   /* (as written out here before 2026-11-12; the same bounds, + degree sets) */
                wc_DSET = 0; wc_CCOL = -1;
                if (!inf) { pre_tests++; if (prefilter()) { prew[w] = 1; pre_pruned++; } else predone = 0; }
            }
            T = T0; LO = LO0; HI = HI0;
            for (int b = 0; b < nb; b++) {   /* restore the single-window bounds computed above */
                int d = __builtin_popcount(Bg[b]);
                cmin[b] = LO - d < 0 ? 0 : LO - d; cmax[b] = HI - d > T ? T : HI - d; col[b] = 0;
            }
            SMIN = T * LO - T - 2 * EAMAX; SMAX = T * HI - T - 2 * EAMIN;
        }
        if (FASTCOMPAT && BULKCOMPAT && !predone) { if ((TRIW || DEGA) && !KAPPA) KC_KEEP_PLANES = &wc_planes; fill_pairs_bulk(); KC_KEEP_PLANES = 0; }
        int *cand = malloc(sizeof(int) * (size_t)(nm > 0 ? nm : 1)); for (int i = 0; i < nm; i++) cand[i] = i;
        if (KMIN && !predone && !infeasible) {   /* --kappa-min: kappa < K prunes every window (see the header) */
            int so, k; nodes = 0; KC_TARGET = KMIN; k = kappa(&so); KC_TARGET = 0; kmin_tests++;
            if (k < KMIN && nodes <= NODE_LIMIT) { for (int w = 0; w < (nwin ? nwin : 1); w++) prew[w] = 1; kmin_pruned++; }
        }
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
            static char res[64 * 32], nres[64 * 24], pres[64 * 64], eres[64 * 24], qres[64 * 24];
            int pos = 0, npos = 0, ppos = 0, epos = 0, qpos = 0; res[0] = nres[0] = pres[0] = eres[0] = qres[0] = 0; char sr[65];
            for (int w = 0; w < nwin; w++) {
                wc_sr_char = '-'; nodes = 0;
                wc_DSET = WSET[w]; wc_CCOL = WCOL[w]; wc_CSET = WCSET[w];
                int rw = prew[w] ? 0 : wc_window(WT[w], WLO[w], WHI[w], 0);
                wc_DSET = 0; wc_CCOL = -1;
                if (SHOWNODES) npos += snprintf(nres + npos, sizeof nres - npos, "%s%ld", w ? "," : " nodes=", nodes);
                if (wc_progress) {   /* --progress: where an UNKNOWN search stopped, and its estimated full size */
                    if (rw == -1) {
                        ppos += snprintf(pres + ppos, sizeof pres - ppos, "%s%ld/%ld:%ld/%ld", w ? "," : " prog=", wc_pg_k[0], wc_pg_n[0], wc_pg_k[1], wc_pg_n[1]);
                        epos += snprintf(eres + epos, sizeof eres - epos, "%s%.3g", w ? "," : " est=", wc_est_last);
                        /* pest: nodes / (k0 / n0) -- the spent nodes scaled by the share of depth-0 branches reached */
                        if (wc_pg_k[0] > 0) qpos += snprintf(qres + qpos, sizeof qres - qpos, "%s%.3g", w ? "," : " pest=", (double)nodes * wc_pg_n[0] / wc_pg_k[0]);
                        else qpos += snprintf(qres + qpos, sizeof qres - qpos, "%s-", w ? "," : " pest=");
                    } else {
                        ppos += snprintf(pres + ppos, sizeof pres - ppos, "%s-", w ? "," : " prog=");
                        epos += snprintf(eres + epos, sizeof eres - epos, "%s-", w ? "," : " est=");
                        qpos += snprintf(qres + qpos, sizeof qres - qpos, "%s-", w ? "," : " pest=");
                    }
                }
                sr[w] = wc_sr_char;
                pos += snprintf(res + pos, sizeof res - pos, " w%s=%s", WLAB[w], rw == 1 ? "PASS" : rw == 0 ? "PRUNE" : "UNKNOWN");
            }
            sr[nwin] = 0;
            if (SRSTATS) pos += snprintf(res + pos, sizeof res - pos, " sroot=%s", sr);   /* per window: F . ? - */
            wc_end();
            printf("%s masks=%d%s%s%s%s%s t=%.3f\n", g6, nm, res, nres, pres, eres, qres, (double)(clock() - c0) / CLOCKS_PER_SEC);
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
    if (g_prefix) fprintf(stderr, "pool_filter: prefix-reuse: %ld graphs, %ld of %ld levels reused\n", pf_graphs, pf_levels_reused, pf_levels_total);
    if (KMIN) fprintf(stderr, "pool_filter: --kappa-min %d pruned %ld of %ld graphs tested\n", KMIN, kmin_pruned, kmin_tests);
    if (DGE) fprintf(stderr, "pool_filter: --a-degrees-future rejected %ld picks\n", dge_pruned);
    if (POSDEG) fprintf(stderr, "pool_filter: --pos-degrees: %ld rows outside the size range over %ld window searches\n", pd_rows_cut, pd_windows);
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
