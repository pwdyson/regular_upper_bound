/* window_check.c -- an independent, plain re-implementation of the window test (2026-11-06, for the paper: a referee-
 * readable replication of the production pool_filter / window_core.h verdicts; shares no code with them).
 *
 * Setting. H = u + A + B, u adjacent to every vertex of A and to none of B. B is given; A has T vertices, each with a
 * row = its neighbourhood in B. A vertex set is FORBIDDEN if it is a clique of size OMEGA, an independent set of size
 * ALPHA, or induces a regular graph with MINREG <= size <= MAXREG (MAXREG 0 = no upper limit). H must contain no
 * forbidden set. Everything below is decided by is_forbidden() on explicit adjacency rows -- no patterns, no tables.
 *   row m (a subset of B) is VALID     iff B + u is clean and no S in B + u has S + a forbidden (a ~ u, a ~ m);
 *   rows (m1, m2) are COMPATIBLE       iff for some e in {0, 1} (the a1-a2 edge) no S in B + u has S + a1 + a2 forbidden;
 *                                         a repeated row (m1 = m2) is allowed only if it is compatible with itself;
 *   with --triples, rows (m1, m2, m3) are REALISABLE iff for some (e12, e13, e23) no S in B + u has a forbidden set
 *                                         S + {two or three of a1, a2, a3} (with those edges).
 * The WINDOW question for (T, LO, HI): is there a multiset of T valid rows, pairwise compatible (and with --triples
 * every three realisable), with LO <= deg_B(b) + c_b <= HI for every b in B (c_b = rows containing b) and the size total
 * sum |m| in [T LO - T - 2 EAMAX, T HI - T - 2 EAMIN] (EAMIN 0, EAMAX unlimited unless --eA)? PASS = one found, PRUNE =
 * none exists (exhaustive search over multisets in non-decreasing row order), UNKNOWN = node limit reached.
 * Only the speed-ups below are used, each a direct consequence of the definitions:
 *   - a set S + k added vertices can be regular of degree r only if every B vertex of S has degree in [r - k, r] within S,
 *     so only S whose B-degree spread is <= k (and whose size + k is a forbidden size) are tried;
 *   - in the search a column already at HI takes no row containing it; a column that cannot reach LO with the picks left,
 *     or a size total that cannot reach the range, ends the branch;
 *   - the search branches on the rows covering the neediest column (search_cd; complete, see its comment); --simple
 *     enumerates multisets in non-decreasing row order instead (the same question, slower; a cross-check of search_cd);
 *   - triple answers are cached per graph.
 * Usage: window_check --omega W --alpha A [--minreg K] [--maxreg M] --windows T:LO:HI[,...] [--triples]
 *                     [--eA EMIN EMAX] [--node-limit N] [--simple] [--list-rows] < B.g6
 *   input: one graph per line (g6, first field); the graph given is B as it is (complement it first for A-side use).
 *   output: "<g6> rows=<n> wT:LO:HI=PASS|PRUNE|UNKNOWN ... nodes=<n1>,<n2>,..."; with --list-rows "<g6> <m> <m> ..."
 *   (rows as integers, bit i = vertex i, ascending -- glue --depth0-list's format) and no window search.
 * Build: cc -O2 -o window_check window_check.c       Test: gluing/tests/test_window_check.sh */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

static int OMEGA, ALPHA, MINREG = 6, MAXREG = 0, TRIPLES = 0, LISTROWS = 0;
static long EAMIN = 0, EAMAX = 1L << 40, NODELIM = 100000000;
static int nb;                    /* |B|; vertices 0..nb-1 = B, nb = u, nb+1.. = A vertices */
static uint32_t G[32];            /* adjacency rows of B + u + up to three A vertices */

static int popc(uint32_t x) { return __builtin_popcount(x); }

/* is the vertex set S (bitmask over G) forbidden? */
static int is_forbidden(uint32_t S) {
    int s = popc(S); if (s == 0) return 0;
    int d0 = -1, regular = 1;
    for (uint32_t m = S; m; m &= m - 1) { int v = __builtin_ctz(m), d = popc(G[v] & S);
        if (d0 < 0) d0 = d; else if (d != d0) { regular = 0; break; } }
    if (!regular) return 0;
    if (s == OMEGA && d0 == s - 1) return 1;
    if (s == ALPHA && d0 == 0) return 1;
    return s >= MINREG && (MAXREG == 0 || s <= MAXREG);
}
static int forbidden_size(int s) { return s == OMEGA || s == ALPHA || (s >= MINREG && (MAXREG == 0 || s <= MAXREG)); }

/* candidate sets S of B + u for k added vertices: |S| + k a forbidden size, B-degree spread within S <= k */
static uint32_t *CS[4]; static long NCS[4];
static void build_candidates(void) {
    uint32_t all = (1u << (nb + 1)) - 1, Bm = (1u << nb) - 1;
    for (int k = 1; k <= 3; k++) {
        long cap = 1024, n = 0; uint32_t *L = malloc(cap * 4);
        for (uint32_t S = 0; S <= all; S++) {
            if (!forbidden_size(popc(S) + k)) { if (S == all) break; continue; }
            int lo = 99, hi = -1;
            for (uint32_t m = S & Bm; m; m &= m - 1) { int v = __builtin_ctz(m), d = popc(G[v] & S & Bm); if (d < lo) lo = d; if (d > hi) hi = d; }
            if (hi < 0 || hi - lo <= k) { if (n == cap) { cap *= 2; L = realloc(L, cap * 4); } L[n++] = S; }
            if (S == all) break;
        }
        free(CS[k]); CS[k] = L; NCS[k] = n;
    }
}

/* put A vertex number j (0..2) with row m into G (adjacent to u and to m; no A-A edges yet) */
static void set_a(int j, uint32_t m) {
    int a = nb + 1 + j; uint32_t ab = 1u << a;
    for (int v = 0; v < nb + 4; v++) G[v] &= ~ab;
    G[a] = m | (1u << nb);
    for (uint32_t x = m; x; x &= x - 1) G[__builtin_ctz(x)] |= ab;
    G[nb] |= ab;
}
static void set_e(int i, int j, int e) {
    int a = nb + 1 + i, b = nb + 1 + j;
    if (e) { G[a] |= 1u << b; G[b] |= 1u << a; } else { G[a] &= ~(1u << b); G[b] &= ~(1u << a); }
}
static int clean_with(int k, uint32_t extra) {   /* no S in CS[k] with S + extra forbidden */
    for (long q = 0; q < NCS[k]; q++) if (is_forbidden(CS[k][q] | extra)) return 0;
    return 1;
}

static uint32_t *ROWS; static int NR;
static uint8_t *PAIR;            /* PAIR[i*NR+j] bit e set iff (i, j) clean with a1-a2 edge e */
static int base_clean(void) {    /* B + u itself (u is isolated in B + u) */
    uint32_t all = (1u << (nb + 1)) - 1;
    for (uint32_t S = 1; S <= all; S++) { if (is_forbidden(S)) return 0; if (S == all) break; }
    return 1;
}
static void compute_rows(void) {
    free(ROWS); NR = 0; ROWS = malloc(sizeof(uint32_t) * (1u << nb));
    if (!base_clean()) return;
    uint32_t a = 1u << (nb + 1);
    for (uint32_t m = 0; m < (1u << nb); m++) { set_a(0, m); if (clean_with(1, a)) ROWS[NR++] = m; }
}
static void compute_pairs(void) {
    size_t np = (size_t)NR * NR; free(PAIR); PAIR = calloc(np ? np : 1, 1);
    uint32_t a1 = 1u << (nb + 1), a2 = 1u << (nb + 2);
    for (int i = 0; i < NR; i++) for (int j = i; j < NR; j++) {
        set_a(0, ROWS[i]); set_a(1, ROWS[j]); uint8_t bits = 0;
        for (int e = 0; e < 2; e++) { set_e(0, 1, e); if (clean_with(2, a1 | a2)) bits |= 1 << e; }
        PAIR[i * NR + j] = PAIR[j * NR + i] = bits;
    }
}
/* triple answers cached per graph (a plain hash table keyed by the sorted triple; only saves repeated work) */
#define TM_BITS 22
static uint64_t *TM_KEY; static uint8_t *TM_VAL; static uint32_t *TM_GEN; static uint32_t TM_G = 0;
static int triple_ok_raw(int i, int j, int l);
static int triple_ok(int i, int j, int l) {
    int x[3] = { i, j, l }, t;
    if (x[0] > x[1]) { t = x[0]; x[0] = x[1]; x[1] = t; } if (x[1] > x[2]) { t = x[1]; x[1] = x[2]; x[2] = t; }
    if (x[0] > x[1]) { t = x[0]; x[0] = x[1]; x[1] = t; }
    if (!TM_KEY) { TM_KEY = malloc(8UL << TM_BITS); TM_VAL = malloc(1UL << TM_BITS); TM_GEN = calloc(1UL << TM_BITS, 4); }
    uint64_t key = ((uint64_t)x[0] << 42) | ((uint64_t)x[1] << 21) | (uint64_t)x[2];
    uint64_t h = key * 0x9E3779B97F4A7C15ULL; uint32_t s = (uint32_t)(h >> (64 - TM_BITS));
    for (int probe = 0; probe < 64; probe++, s = (s + 1) & ((1u << TM_BITS) - 1)) {
        if (TM_GEN[s] != TM_G) { int v = triple_ok_raw(x[0], x[1], x[2]); TM_GEN[s] = TM_G; TM_KEY[s] = key; TM_VAL[s] = (uint8_t)v; return v; }
        if (TM_KEY[s] == key) return TM_VAL[s];
    }
    return triple_ok_raw(x[0], x[1], x[2]);   /* table crowded here: compute without caching */
}
static int triple_ok_raw(int i, int j, int l) {   /* rows i, j, l (repeats allowed) realisable together */
    uint32_t a1 = 1u << (nb + 1), a2 = 1u << (nb + 2), a3 = 1u << (nb + 3);
    set_a(0, ROWS[i]); set_a(1, ROWS[j]); set_a(2, ROWS[l]);
    for (int e = 0; e < 8; e++) {
        int e12 = e & 1, e13 = (e >> 1) & 1, e23 = (e >> 2) & 1;
        if (!(PAIR[i * NR + j] >> e12 & 1) || !(PAIR[i * NR + l] >> e13 & 1) || !(PAIR[j * NR + l] >> e23 & 1)) continue;
        set_e(0, 1, e12); set_e(0, 2, e13); set_e(1, 2, e23);
        /* sets through exactly two of the three: those A vertices plus S, the third absent */
        if (clean_with(2, a1 | a2) && clean_with(2, a1 | a3) && clean_with(2, a2 | a3) && clean_with(3, a1 | a2 | a3)) return 1;
    }
    return 0;
}

/* window search */
static int WT, WLO, WHI; static long SMIN, SMAX, nodes; static int degB[32], cnt[32], pick[64], npick; static long sumsz;
static int minsz, maxsz;
static int search(int from) {
    if (++nodes > NODELIM) return -1;
    int left = WT - npick;
    if (left == 0) {
        for (int b = 0; b < nb; b++) if (degB[b] + cnt[b] < WLO) return 0;
        return sumsz >= SMIN && sumsz <= SMAX;
    }
    for (int b = 0; b < nb; b++) if (degB[b] + cnt[b] + left < WLO) return 0;
    if (sumsz + (long)left * minsz > SMAX || sumsz + (long)left * maxsz < SMIN) return 0;
    for (int r = from; r < NR; r++) {
        uint32_t m = ROWS[r]; int ok = 1;
        for (uint32_t x = m; x; x &= x - 1) if (degB[__builtin_ctz(x)] + cnt[__builtin_ctz(x)] >= WHI) { ok = 0; break; }
        for (int q = 0; ok && q < npick; q++) if (!PAIR[r * NR + pick[q]]) ok = 0;   /* includes r == pick[q]: self */
        if (ok && TRIPLES)
            for (int p = 0; ok && p < npick; p++) for (int q = p + 1; ok && q < npick; q++) if (!triple_ok(pick[p], pick[q], r)) ok = 0;
        if (!ok) continue;
        pick[npick++] = r; sumsz += popc(m); for (uint32_t x = m; x; x &= x - 1) cnt[__builtin_ctz(x)]++;
        int res = search(r);
        npick--; sumsz -= popc(m); for (uint32_t x = m; x; x &= x - 1) cnt[__builtin_ctz(x)]--;
        if (res) return res;
    }
    return 0;
}

/* The default search (column-driven; --simple uses search() above, the same question by plain enumeration). State: C =
 * the rows still allowed for the remaining picks: compatible with every row chosen so far (a chosen row stays allowed
 * only if self-compatible), containing no column already at HI, and not excluded by an earlier branch. If some column
 * still needs coverage (deg_B(b) + c_b < LO), take the one with the fewest allowed covering rows r1 < r2 < ...: every
 * solution uses at least one of them, so branch i picks r_i and EXCLUDES r1..r_(i-1) from its subtree -- each solution
 * lies in exactly one branch (the one of the lowest-index covering row it uses), so the search is complete. If no column
 * needs coverage, the same scheme runs over all allowed rows. Triples (--triples) are checked when a row is picked. */
static int W;                      /* words per row bitset */
static uint64_t *COMPAT, *RB, *CST; /* COMPAT[r]: rows compatible with r (r itself iff self-compatible); RB[b]: rows with b */
static int SIMPLE = 0;
static void build_bitsets(void) {
    W = (NR + 63) / 64; if (W == 0) W = 1;
    free(COMPAT); free(RB); free(CST);
    COMPAT = calloc((size_t)NR * W, 8); RB = calloc((size_t)nb * W, 8); CST = calloc((size_t)65 * W, 8);
    for (int r = 0; r < NR; r++) {
        for (int s = 0; s < NR; s++) if (PAIR[r * NR + s]) COMPAT[(size_t)r * W + s / 64] |= 1ULL << (s % 64);
        for (uint32_t x = ROWS[r]; x; x &= x - 1) RB[(size_t)__builtin_ctz(x) * W + r / 64] |= 1ULL << (r % 64);
    }
}
static int search_cd(int depth) {
    if (++nodes > NODELIM) return -1;
    uint64_t *C = CST + (size_t)depth * W; int left = WT - npick;
    if (left == 0) {
        for (int b = 0; b < nb; b++) if (degB[b] + cnt[b] < WLO) return 0;
        return sumsz >= SMIN && sumsz <= SMAX;
    }
    if (sumsz + (long)left * minsz > SMAX || sumsz + (long)left * maxsz < SMIN) return 0;
    int best = -1, bestn = 1 << 30;
    for (int b = 0; b < nb; b++) {
        int need = WLO - degB[b] - cnt[b]; if (need <= 0) continue;
        if (need > left) return 0;
        int n = 0; for (int w = 0; w < W; w++) n += __builtin_popcountll(C[w] & RB[(size_t)b * W + w]);
        if (n == 0) return 0;
        if (n < bestn) { bestn = n; best = b; }
    }
    uint64_t branch[W]; for (int w = 0; w < W; w++) branch[w] = best >= 0 ? C[w] & RB[(size_t)best * W + w] : C[w];
    uint64_t excl[W]; memset(excl, 0, sizeof excl);
    for (int w = 0; w < W; w++) for (uint64_t x = branch[w]; x; x &= x - 1) {
        int r = w * 64 + __builtin_ctzll(x); uint32_t m = ROWS[r]; int ok = 1;
        if (TRIPLES) for (int p = 0; ok && p < npick; p++) for (int q = p + 1; ok && q < npick; q++) if (!triple_ok(pick[p], pick[q], r)) ok = 0;
        if (ok) {
            pick[npick++] = r; sumsz += popc(m); for (uint32_t y = m; y; y &= y - 1) cnt[__builtin_ctz(y)]++;
            uint64_t *N = CST + (size_t)(depth + 1) * W;
            for (int v = 0; v < W; v++) N[v] = C[v] & ~excl[v] & COMPAT[(size_t)r * W + v];
            for (int b = 0; b < nb; b++) if (degB[b] + cnt[b] >= WHI) for (int v = 0; v < W; v++) N[v] &= ~RB[(size_t)b * W + v];
            int res = search_cd(depth + 1);
            npick--; sumsz -= popc(m); for (uint32_t y = m; y; y &= y - 1) cnt[__builtin_ctz(y)]--;
            if (res) return res;
        }
        excl[r / 64] |= 1ULL << (r % 64);   /* later branches exclude r */
    }
    return 0;
}

static int decode_g6(const char *s, uint32_t *adj) {
    int n = s[0] - 63; if (n < 1 || n > 28) return -1;
    int need = (n * (n - 1) / 2 + 5) / 6; if ((int)strlen(s) != 1 + need) return -1;
    memset(adj, 0, sizeof(uint32_t) * 32);
    int k = 0;
    for (int j = 1; j < n; j++) for (int i = 0; i < j; i++, k++) {
        int c = s[1 + k / 6] - 63; if (c < 0 || c > 63) return -1;
        if (c >> (5 - k % 6) & 1) { adj[i] |= 1u << j; adj[j] |= 1u << i; }
    }
    return n;
}

int main(int argc, char **argv) {
    int nw = 0, WTs[64], WLOs[64], WHIs[64];
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--omega") && i + 1 < argc) OMEGA = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--alpha") && i + 1 < argc) ALPHA = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--minreg") && i + 1 < argc) MINREG = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--maxreg") && i + 1 < argc) MAXREG = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--triples")) TRIPLES = 1;
        else if (!strcmp(argv[i], "--list-rows")) LISTROWS = 1;
        else if (!strcmp(argv[i], "--simple")) SIMPLE = 1;
        else if (!strcmp(argv[i], "--node-limit") && i + 1 < argc) NODELIM = atol(argv[++i]);
        else if (!strcmp(argv[i], "--eA") && i + 2 < argc) { EAMIN = atol(argv[++i]); EAMAX = atol(argv[++i]); }
        else if (!strcmp(argv[i], "--windows") && i + 1 < argc) {
            for (char *q = strtok(argv[++i], ","); q; q = strtok(NULL, ",")) {
                if (nw == 64 || sscanf(q, "%d:%d:%d", &WTs[nw], &WLOs[nw], &WHIs[nw]) != 3 || WTs[nw] < 1 || WTs[nw] > 64) {
                    fprintf(stderr, "bad window %s\n", q); return 2; }
                nw++; } }
        else { fprintf(stderr, "bad argument %s (see the header of window_check.c)\n", argv[i]); return 2; }
    }
    if (OMEGA < 2 || ALPHA < 2 || (!nw && !LISTROWS)) {
        fprintf(stderr, "usage: window_check --omega W --alpha A [--minreg K] [--maxreg M] --windows T:LO:HI[,...] "
                        "[--triples] [--eA EMIN EMAX] [--node-limit N] [--list-rows] < B.g6\n"); return 2; }
    char line[4096]; long ngraphs = 0;
    while (fgets(line, sizeof line, stdin)) {
        char g6[256]; if (sscanf(line, "%255s", g6) != 1) continue;
        nb = decode_g6(g6, G); if (nb < 0 || nb > 28) { fprintf(stderr, "skipping %s: not g6 of order 1..28\n", g6); continue; }
        ngraphs++;
        build_candidates(); compute_rows();
        if (LISTROWS) { if (NR) { fputs(g6, stdout); for (int r = 0; r < NR; r++) printf(" %u", ROWS[r]); putchar('\n'); } continue; }
        if (!NR) continue;   /* no valid row: every window is refuted (as glue_mac writes no line) */
        compute_pairs(); build_bitsets(); TM_G++;   /* new graph: forget cached triples */
        for (int b = 0; b < nb; b++) degB[b] = popc(G[b] & ((1u << nb) - 1));
        minsz = 99; maxsz = 0; for (int r = 0; r < NR; r++) { int s = popc(ROWS[r]); if (s < minsz) minsz = s; if (s > maxsz) maxsz = s; }
        printf("%s rows=%d", g6, NR); char nbuf[1024] = ""; size_t nl = 0;
        for (int w = 0; w < nw; w++) {
            WT = WTs[w]; WLO = WLOs[w]; WHI = WHIs[w];
            SMIN = (long)WT * WLO - WT - 2 * EAMAX; SMAX = (long)WT * WHI - WT - 2 * EAMIN;
            nodes = 0; npick = 0; sumsz = 0; memset(cnt, 0, sizeof cnt);
            int res;
            if (SIMPLE) res = search(0);
            else {
                for (int v = 0; v < W; v++) CST[v] = 0;
                for (int r = 0; r < NR; r++) CST[r / 64] |= 1ULL << (r % 64);
                for (int b = 0; b < nb; b++) if (degB[b] >= WHI) for (int v = 0; v < W; v++) CST[v] &= ~RB[(size_t)b * W + v];
                res = search_cd(0);
            }
            printf(" w%d:%d:%d=%s", WT, WLO, WHI, res > 0 ? "PASS" : res == 0 ? "PRUNE" : "UNKNOWN");
            nl += snprintf(nbuf + nl, sizeof nbuf - nl, "%s%ld", w ? "," : "", nodes);
        }
        printf(" nodes=%s\n", nbuf); fflush(stdout);
    }
    fprintf(stderr, "window_check: %ld graphs\n", ngraphs);
    return 0;
}
