/* glue_mac -- gluing by search with maintained arc consistency (MAC), 2026-10-06.
 *
 * Split at a vertex u: H = u + A + B, A = N(u), B = non-N(u). A and B are fixed graphs; the unknowns are the A-B edges:
 * one ROW per A vertex a = its neighbours in B, which must be a depth-0 mask of B (B + u + a clean, input lists from
 * `glue --depth0-list`). For each B, two compatibility tables are built once and shared by every A graph:
 *     C_e[i][j] = 1  iff  B + u + a1 + a2 is clean when a1, a2 get rows i, j and the a1-a2 adjacency is e (0 or 1).
 * For each pair (A, B):
 *   domains: every A vertex a gets the rows whose size fits the degree window (deg(a) = degA(a) + 1 + |row| in
 *            [lo, hi]; no window: all rows);
 *   arc consistency (using A's actual adjacencies) -- an empty domain proves the pair impossible;
 *   search: branch on the A vertex with the smallest domain, re-establish arc consistency after every choice, keep
 *            B-vertex degree bounds (deg(w) = degB(w) + column(w) in [lo, hi]), and run the EXACT incremental test:
 *            no forbidden set (regular of size MINREG..MAXREG, K_omega, I_alpha) containing the newly assigned A vertex
 *            in the graph on B, u and the A vertices assigned so far. Every forbidden set of a complete H is caught
 *            when its last A vertex is assigned; sets inside B + u are excluded once per B (B + u must be clean --
 *            checked, the run stops otherwise); so complete assignments are true completions.
 * The search branches over A, so A should be the SMALLER side: for |A| > |B| mirror as glue does (A pool =
 * complements of the B graphs, B lists = depth-0 lists of the complemented A graphs, omega <-> alpha, window
 * [n-1-hi, n-1-lo]); tests/test_glue_mac.sh checks that this gives the same completions.
 *
 * Parent sharing (--parents P, 2026-10-06): removing d A vertices from a completion leaves a completion of the
 * order-(|A|-d) induced subgraph ("parent") with every degree lowered by at most d (forbidden-set freeness is
 * hereditary). P lists parents as "<parent g6> <child line index> ..." (0-based lines of A_pool; any order below |A|,
 * e.g. grandparents first, then parents; scripts/parent_cover.py writes it; every parent is checked to be an induced
 * subgraph of each child). Per B, parents are searched in file order with window [lo - d, hi] (--parent-lo L: the
 * lower end for d = 1, L - d + 1 in general), stopping at the first completion and printing none; a parent whose
 * children are all cleared already is not run; children of a parent with no completion are skipped, everything else
 * is run as usual. Output is the same as without --parents.
 *
 * Rows (2026-10-06): --compute-rows ignores any masks on the B lines and computes the depth-0 rows itself (masks m with
 * B + u + a clean, a adjacent to u and m: exactly glue --depth0-list's list, 2-5x faster), so B input can be plain g6
 * (trailing non-numeric fields are ignored); a B with no row has no completion (counted, not searched). --list-rows
 * prints those rows in glue --depth0-list's format and searches nothing (B file only). Rows are built along the vertex
 * order from the rows of B[0..j-1] (2026-10-16, rows_incremental; --rows-brute: the old 2^nb loop, same list).
 * Worker form (worker.py runs "<binary> <k> <input> <output_base> extra..."): glue_mac <k> <B batch> <output base>
 * --a-pool A_pool.g6 [options]; k sets the smallest forbidden regular size (MINREG), output goes to <output base>.g6.
 *
 * Triple memo and forward checking (2026-10-15, default; --no-forward-check, --no-triple-memo turn them off): see the
 * triple memo above inc_bad; bulk triples (2026-10-15, --no-bulk-triples off) above bt_test; --ac-small (default 4)
 * above ac_q. Same completions.
 *
 * Symmetry breaking (--aut-break, 2026-10-31): permuting the rows of a completion by an automorphism sigma of the A
 * graph gives another completion with an isomorphic H (B and u are untouched), so each H appears once per orbit
 * member. With --aut-break only the lex-least member of each orbit is kept (rows compared as mask indices, A vertices
 * in order 0, 1, ...): during the search, twins i < j of A (the transposition (i j) is an automorphism) must have
 * row(i) <= row(j), which prunes domains; at a complete assignment the tuple is dropped if some automorphism maps it
 * to a lex-smaller one. Aut(A) is computed once per A-pool graph (at most AUT_CAP elements kept; a truncated group
 * only keeps more tuples, never fewer). Output: the same H up to isomorphism, one line per orbit; COUNT counts the
 * kept lines; stderr adds aut_dropped= (complete tuples dropped at the leaf check). The parent stage (--parents) runs
 * without it. Not with --force. In the mirrored form used for N = 18 (A pool = complemented order-6 graphs) the A
 * graph is the project's B = non-N(u).
 * Usage: glue_mac --omega W --alpha A [--maxreg M] [--lo L --hi H] [--max-completions N] [--rows] [--force r1,r2,...]
 *                 [--parents P [--parent-lo L]] [--aut-break] [--compute-rows] [--rows-brute] [--no-triple-memo] [--no-forward-check]
 *                 [--no-bulk-triples] [--check-bulk] [--ac-small K] A_pool.g6 B_lists.m
 *        glue_mac --omega W --alpha A [--maxreg M] --list-rows B.g6
 *        glue_mac <k> <B batch> <output base> --a-pool A_pool.g6 --omega W --alpha A [options]
 * stdout: one line per completion: g6 of H on n = |B| + 1 + |A| vertices (B = 0..b-1, u = b, A = b+1..), with
 *         --rows also " rows=r1,r2,..." (rows in A order, masks in B's labelling); then "COUNT <n> <completions>" and
 *         "DONE <pairs>". stderr: one statistics line per B (with --parents also parents=, parent_hits=,
 *         parents_run=, parent_nodes=, skipped=; with the triple memo triple_lookups=, triple_tests=). --force: try only the given rows (soundness tests; not with --parents).
 * Limits: |B| + 1 + |A| <= 31; at most 4096 masks per B. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#define KC_TLS
#include "kappa_core.h"

#define MAXW 64                  /* 64 x 64 bits = 4096 masks */
static int g_na, g_W, g_lo, g_hi, g_win, g_rows_out, g_force;
static uint32_t g_frow[32], g_Aadj[32];
static uint64_t *g_C[2];
static uint64_t g_RW[32][MAXW];   /* g_RW[w]: the rows (mask indices) that contain B vertex w */
static int g_bdeg[32], g_rows[32], g_asg[32];
static long g_nodes, g_comp, g_maxcomp = -1;
/* --aut-break: per A-pool graph x, its automorphisms (perm, g_autn[x] of them, identity first) and twins */
#define AUT_CAP 20000
static int g_autb, g_cur = -1, g_autcap;
static uint8_t (**g_autp)[32]; static int *g_autn;
static uint32_t (*g_twhi)[32], (*g_twlo)[32];   /* twins j > v, j < v of vertex v */
static long g_autdrop;
static void aut_dfs(const uint32_t *a, int n, uint8_t *pm, int k, uint32_t used, int x, int *cap) {
    if (k == n) {
        if (g_autn[x] == *cap) { if (*cap == AUT_CAP) { g_autcap = 1; return; } *cap = *cap * 2 > AUT_CAP ? AUT_CAP : *cap * 2; g_autp[x] = realloc(g_autp[x], sizeof **g_autp * *cap); }
        memcpy(g_autp[x][g_autn[x]++], pm, 32); return;
    }
    for (int j = 0; j < n; j++) if (!(used >> j & 1) && __builtin_popcount(a[j]) == __builtin_popcount(a[k])) {
        int ok = 1;
        for (int i = 0; i < k && ok; i++) if ((a[k] >> i & 1) != (a[j] >> pm[i] & 1)) ok = 0;
        if (ok) { pm[k] = j; aut_dfs(a, n, pm, k + 1, used | 1u << j, x, cap); if (g_autcap && g_autn[x] == AUT_CAP) return; }
    }
}
/* is the complete tuple g_rows lex-least in its orbit under the current A graph's automorphisms? */
static int aut_least(void) {
    int x = g_cur; if (x < 0) return 1;
    for (int s = 1; s < g_autn[x]; s++) {
        const uint8_t *pm = g_autp[x][s]; int img[32];
        for (int v = 0; v < g_na; v++) img[pm[v]] = g_rows[v];
        for (int v = 0; v < g_na; v++) { if (img[v] < g_rows[v]) return 0; if (img[v] > g_rows[v]) break; }
    }
    return 1;
}

static int rd(const char *s, uint32_t *adj) {
    int n = s[0] - 63, bp = 0; memset(adj, 0, sizeof(uint32_t) * 32);
    for (int j = 1; j < n; j++) for (int i = 0; i < j; i++) {
        if (((s[1 + bp / 6] - 63) >> (5 - bp % 6)) & 1) { adj[i] |= 1u << j; adj[j] |= 1u << i; } bp++; }
    return n;
}
static int bad_with_set(const uint32_t *adj, int n, uint32_t F);
static int compat_e(int i, int j, int e) {      /* B + u + a1 + a2 clean with rows i, j and a1-a2 adjacency e */
    int u = nb, a1 = nb + 1, a2 = nb + 2; uint32_t g[KC_MAXN + 8]; memcpy(g, Bg, sizeof(uint32_t) * nb);
    g[u] = (1u << a1) | (1u << a2); g[a1] = mk[i] | (1u << u); g[a2] = mk[j] | (1u << u);
    for (int v = 0; v < nb; v++) { if (mk[i] >> v & 1) g[v] |= 1u << a1; if (mk[j] >> v & 1) g[v] |= 1u << a2; }
    if (e) { g[a1] |= 1u << a2; g[a2] |= 1u << a1; }
    return !bad_with_set(g, nb + 3, (1u << a1) | (1u << a2));
}
static void build(uint32_t *g, int *n, int newa, int newrow, int *idx) {  /* B, u, assigned A (+ newa) */
    *n = nb + 1; memset(g, 0, sizeof(uint32_t) * 32); for (int v = 0; v < nb; v++) g[v] = Bg[v];
    for (int a = 0; a < g_na; a++) idx[a] = (g_asg[a] || a == newa) ? (*n)++ : -1;
    for (int a = 0; a < g_na; a++) if (idx[a] >= 0) {
        uint32_t r = a == newa ? mk[newrow] : mk[g_rows[a]];
        g[idx[a]] |= r | (1u << nb); g[nb] |= 1u << idx[a];
        for (int v = 0; v < nb; v++) if (r >> v & 1) g[v] |= 1u << idx[a];
        for (int b = 0; b < g_na; b++) if (idx[b] >= 0 && (g_Aadj[a] >> b & 1)) g[idx[a]] |= 1u << idx[b];
    }
}
#include "rows_core.h"   /* bad_with_set, reg_dfs, clique_dfs, rows_incremental, --prefix-reuse (2026-11-07: shared with pool_filter) */
static int g_check_inc, g_rows_brute;
/* Triple memo (2026-10-15). Every forbidden set caught by inc_bad has >= 2 other A vertices, and on N = 18 delta = 7
 * 98.7% of the rejected rows already have one with exactly 2: the new row and two assigned rows. Whether B + u + three
 * A vertices with rows r, rj, rk and A adjacencies has a forbidden set containing all three depends on nothing else,
 * so per B it is computed once (inc_bad_q with only j, k assigned) and reused by every later test, in every A graph.
 * Stored as row bitsets: per key (rj, rk, ejk, eaj, eak) -- two rows, their adjacency, and a third vertex a's
 * adjacencies to them -- known[W] (rows r of a tested) and bad[W] (caught). inc_bad checks each pair of assigned rows
 * by the memo and, with >= 3 assigned and no triple caught, searches only sets with >= 3 other A vertices. Same
 * answers (a set with exactly 2 is the triple's). Forward checking (fc, default): after an assignment, every
 * unassigned domain loses its rows caught by a triple with the new row and an earlier one (word operations on the
 * bitsets, testing only rows not yet known), then one arc-consistency pass from the new vertex and every changed one.
 * --no-forward-check: the memo only (the previous search tree); --no-triple-memo: neither (one search per test).
 * The index and the bitset pool grow as needed; past TMEMO_BYTES both are cleared (a cache: answers unchanged). */
static int g_tmemo = 1, g_fc = 1;
#ifndef TMEMO_BYTES
#define TMEMO_BYTES (96L << 20)
#endif
static uint64_t *g_bk; static int *g_bi; static long g_bcap, g_bn;   /* index: key + 1 (0 empty) -> pool entry */
static uint64_t *g_pool; static long g_pn, g_pcap;                     /* entries of 2 * g_W words */
static long g_tlook, g_tmiss;
static long bhash(uint64_t key) { return (long)((key * 0x9E3779B97F4A7C15ULL) >> 24) & (g_bcap - 1); }
static void tmemo_clear(void) {                        /* per B (g_W may change), and when full */
    if (!g_bk) { g_bcap = 1L << 12; g_bk = calloc(g_bcap, 8); g_bi = malloc(g_bcap * sizeof(int)); }
    else memset(g_bk, 0, g_bcap * 8);
    g_bn = 0; g_pn = 0;
}
static int tmemo_room(void) {                          /* room for one more entry; 0 if the memo was cleared */
    long need = (g_pn + 1) * 2 * g_W;
    if ((g_bn + 1) * 2 > g_bcap) {
        if ((g_bcap * 2) * 12 + g_pcap * 8 > TMEMO_BYTES) { tmemo_clear(); return 0; }
        long oc = g_bcap; uint64_t *ok = g_bk; int *oi = g_bi;
        g_bcap *= 2; g_bk = calloc(g_bcap, 8); g_bi = malloc(g_bcap * sizeof(int));
        for (long x = 0; x < oc; x++) if (ok[x]) {
            long h = bhash(ok[x]); while (g_bk[h]) h = (h + 1) & (g_bcap - 1);
            g_bk[h] = ok[x]; g_bi[h] = oi[x];
        }
        free(ok); free(oi);
    }
    if (need > g_pcap) {
        long nc = g_pcap ? 2 * g_pcap : 1L << 14; while (nc < need) nc *= 2;
        if (g_bcap * 12 + nc * 8 > TMEMO_BYTES) { tmemo_clear(); return 0; }
        g_pool = realloc(g_pool, nc * 8); g_pcap = nc;
    }
    return 1;
}
/* the bitsets for rows rj, rk (adjacency ejk) and a third vertex adjacent to them by eaj, eak (rows 12 bits each: at
 * most 4096 masks per B). The pointer stays valid until the next bentry call. */
static uint64_t *bentry(int rj, int rk, int ejk, int eaj, int eak) {
    if (rj > rk || (rj == rk && eaj > eak)) { int t = rj; rj = rk; rk = t; t = eaj; eaj = eak; eak = t; }
    uint64_t key = ((((uint64_t)rj << 12 | (uint64_t)rk) << 3) | (uint64_t)(ejk << 2 | eaj << 1 | eak)) + 1;
    long h = bhash(key);
    while (g_bk[h]) { if (g_bk[h] == key) return g_pool + (long)g_bi[h] * 2 * g_W; h = (h + 1) & (g_bcap - 1); }
    if (!tmemo_room()) h = bhash(key);
    else if (g_bk[h]) { h = bhash(key); while (g_bk[h]) h = (h + 1) & (g_bcap - 1); }   /* index was rehashed */
    g_bk[h] = key; g_bi[h] = (int)g_pn; g_bn++;
    uint64_t *e = g_pool + g_pn * 2 * g_W; g_pn++; memset(e, 0, 16 * (size_t)g_W);
    return e;
}
static int inc_bad_q(int newa, int row, int needq);
/* Bulk triples (2026-10-15, `gemini_ideas10.txt`; default when |B| + 1 <= 14, --no-bulk-triples turns it off): a memo
 * miss fills a key's bitsets for EVERY third row at once instead of searching for the one row asked. Per B, list the
 * subsets S of B + u with |S| + 3 an admissible size (regular MINREG..KMAXREG, OMEGA, ALPHA) and degree spread <= 3
 * (each A vertex adds 0 or 1 to a degree), with their degrees. A forbidden set containing all three A vertices (rows rj,
 * rk, r; adjacencies ejk, eaj, eak) is T = S + the three: the degrees of the j and k vertices in T fix d (they must be
 * equal; d = k - 1 for a clique size, 0 for an independent-set size, as in build_entries), every v in S needs
 * deg_S(v) + [v in rj] + [v in rk] in {d - 1, d}, and the third row must contain exactly the S vertices at d - 1 (u,
 * adjacent to every A vertex, must be one of them) and have degree d. The rows doing so are an AND of g_RW masks.
 * Answers equal the per-row search (inc_bad_q with j, k assigned) for every row the search asks about: those rows are
 * pair-compatible with rj and rk (arc-consistent domains), where both mean a forbidden set through all three. */
static uint32_t *g_LS; static uint8_t (*g_LD)[32]; static long g_LN; static int g_bulk, g_bulk_on = 1;
/* Mask form of the S list (2026-10-16): per S, its B vertices grouped by their degree in S as g_LM[q][x] = {v in S - u :
 * deg_S(v) = g_Lmn[q] + x}, x = 0..3. A query's two rows split S - u into T2 (in both rows), T1 (in one), T0 (in neither);
 * a vertex of degree mn + x in class t needs mn + x + t in {d - 1, d}, so the per-vertex loop becomes a few mask tests,
 * and the third row's required trace is the union of the classes at d - 1. --bulk-loop keeps the old per-vertex loop. */
static uint32_t (*g_LM)[4]; static uint8_t *g_Lmn; static int g_bulk_loop;
/* Per-row sub-lists (2026-10-16): with row r_j fixed, every v in S - u has deg_S(v) + [v in r_j] in {d - 2, d - 1, d}
 * (the other row adds 0 or 1), so over S - u its spread is <= 2, and with u in S (d = 3, u counts 2) every v needs
 * deg_S(v) + [v in r_j] in {1, 2, 3}. g_RL[r] lists the S passing that for row r (built on first use, freed per B); a
 * query scans the shorter of its two rows' lists. --bulk-loop: the full list and the per-vertex loop. */
static int **g_RL, *g_RLn;
static void bulk_prep(void) {
    if (g_RL) { for (int i = 0; i < 4096; i++) free(g_RL[i]); free(g_RL); free(g_RLn); g_RL = NULL; g_RLn = NULL; }
    free(g_LS); free(g_LD); free(g_LM); free(g_Lmn); g_LS = NULL; g_LD = NULL; g_LM = NULL; g_Lmn = NULL; g_LN = 0; g_bulk = 0;
    if (!g_bulk_on || nb + 1 > 14) return;
    int n0 = nb + 1; long cap = 1024; g_LS = malloc(cap * 4); g_LD = malloc(cap * 32); g_LM = malloc(cap * 16); g_Lmn = malloc(cap);
    for (uint32_t S = 0; S < (1u << n0); S++) {
        int k = __builtin_popcount(S) + 3;
        if (!((k >= MINREG && k <= KMAXREG) || k == OMEGA || k == ALPHA)) continue;
        uint8_t dg[32] = {0}; int mn = 99, mx = 0;
        for (uint32_t m = S; m; m &= m - 1) {
            int v = __builtin_ctz(m), d = v < nb ? __builtin_popcount(Bg[v] & S) : 0;
            dg[v] = (uint8_t)d; if (d < mn) mn = d; if (d > mx) mx = d;
        }
        if (S && mx - mn > 3) continue;
        if (g_LN == cap) { cap *= 2; g_LS = realloc(g_LS, cap * 4); g_LD = realloc(g_LD, cap * 32); g_LM = realloc(g_LM, cap * 16); g_Lmn = realloc(g_Lmn, cap); }
        g_LS[g_LN] = S; memcpy(g_LD[g_LN], dg, 32);
        {   int bmn = 99; for (uint32_t m = S & ((1u << nb) - 1); m; m &= m - 1) { int v = __builtin_ctz(m); if (dg[v] < bmn) bmn = dg[v]; }
            if (bmn == 99) bmn = 0;
            g_Lmn[g_LN] = (uint8_t)bmn; memset(g_LM[g_LN], 0, 16);
            for (uint32_t m = S & ((1u << nb) - 1); m; m &= m - 1) { int v = __builtin_ctz(m); g_LM[g_LN][dg[v] - bmn] |= 1u << v; } }
        g_LN++;
    }
    g_bulk = 1;
}
static const int *row_list(int r, int *n) {
    if (!g_RL) { g_RL = calloc(4096, sizeof(int *)); g_RLn = calloc(4096, sizeof(int)); }
    if (!g_RL[r]) {
        uint32_t m = mk[r], ub = 1u << nb; int *L = malloc(sizeof(int) * (g_LN ? g_LN : 1)), c = 0;
        for (long q = 0; q < g_LN; q++) {
            uint32_t S = g_LS[q], SB = S & ~ub; int lo = 99, hi = -1;
            for (int x = 0; x < 4; x++) { uint32_t D = g_LM[q][x]; if (!D) continue; int b = g_Lmn[q] + x;
                if (D & ~m) { if (b < lo) lo = b; if (b > hi) hi = b; }
                if (D & m) { if (b + 1 < lo) lo = b + 1; if (b + 1 > hi) hi = b + 1; } }
            if (SB && hi - lo > 2) continue;
            if ((S & ub) && SB && (lo < 1 || hi > 3)) continue;
            L[c++] = (int)q;
        }
        g_RL[r] = realloc(L, sizeof(int) * (c ? c : 1)); g_RLn[r] = c;
    }
    *n = g_RLn[r]; return g_RL[r];
}
static void bulk_fill(uint64_t *e, int rj, int rk, int ejk, int eaj, int eak) {
    uint32_t mj = mk[rj], mq = mk[rk], ub = 1u << nb; int W = g_W;
    uint64_t valid[MAXW], bad[MAXW];
    for (int w = 0; w < W; w++) { int lo = w * 64; valid[w] = nm >= lo + 64 ? ~0ULL : (nm > lo ? (1ULL << (nm - lo)) - 1 : 0); bad[w] = 0; }
    int nlj, nlk; const int *lj = 0, *lk = 0, *ql = 0; long nq = g_LN;
    if (!g_bulk_loop) { lj = row_list(rj, &nlj); lk = row_list(rk, &nlk); if (nlj <= nlk) { ql = lj; nq = nlj; } else { ql = lk; nq = nlk; } }
    for (long qi = 0; qi < nq; qi++) { long q = ql ? ql[qi] : qi;
        uint32_t S = g_LS[q], SB = S & ~ub; int hu = (S >> nb) & 1, k = __builtin_popcount(S) + 3;
        int d = __builtin_popcount(mj & SB) + hu + ejk + eaj;
        if (d != __builtin_popcount(mq & SB) + hu + ejk + eak) continue;
        if (!((k >= MINREG && k <= KMAXREG) || (k == OMEGA && d == k - 1) || (k == ALPHA && d == 0))) continue;
        uint32_t req = 0; int ok = 1;
        if (g_bulk_loop) {
            const uint8_t *dg = g_LD[q];
            for (uint32_t m = S; m; m &= m - 1) {
                int v = __builtin_ctz(m), base = v < nb ? dg[v] + (int)(mj >> v & 1) + (int)(mq >> v & 1) : 2;
                if (base == d - 1) req |= 1u << v; else if (base != d) { ok = 0; break; }
            }
        } else {
            if (hu && d != 3) continue;                      /* u: degree 2 in S + the j, k vertices, must be d - 1 */
            uint32_t T[3] = { SB & ~(mj | mq), SB & (mj ^ mq), SB & mj & mq };
            int mn = g_Lmn[q]; const uint32_t *L = g_LM[q];
            for (int x = 0; x < 4 && ok; x++) { if (!L[x]) continue;
                for (int t = 0; t < 3; t++) { uint32_t c = L[x] & T[t]; if (!c) continue;
                    int b = mn + x + t; if (b == d - 1) req |= c; else if (b != d) { ok = 0; break; } } }
            if (hu) req |= ub;
        }
        if (!ok || (hu && !(req & ub))) continue;
        if (__builtin_popcount(req & ~ub) + hu + eaj + eak != d) continue;
        uint64_t rows[MAXW]; memcpy(rows, valid, 8 * (size_t)W);
        for (uint32_t m = SB; m; m &= m - 1) {
            int v = __builtin_ctz(m);
            if (req >> v & 1) for (int w = 0; w < W; w++) rows[w] &= g_RW[v][w];
            else for (int w = 0; w < W; w++) rows[w] &= ~g_RW[v][w];
        }
        for (int w = 0; w < W; w++) bad[w] |= rows[w];
    }
    for (int w = 0; w < W; w++) { e[w] = valid[w]; e[W + w] = bad[w]; }
}
static int g_check_bulk;   /* --check-bulk: after each bulk fill, every row pair-compatible with both assigned rows against
                            * the per-row search (exit 3) */
/* is the triple (a with row r, assigned j, k) caught? e = bentry for (j, k, a's adjacencies) */
static int bt_test(uint64_t *e, int a, int r, int j, int k) {
    int w = r >> 6; uint64_t bit = 1ULL << (r & 63); g_tlook++;
    if (e[w] & bit) return (e[g_W + w] & bit) != 0;
    g_tmiss++;
    if (g_bulk) {
        int eaj = g_Aadj[a] >> j & 1, eak = g_Aadj[a] >> k & 1;
        bulk_fill(e, g_rows[j], g_rows[k], g_Aadj[j] >> k & 1, eaj, eak);
        if (g_check_bulk) {   /* every row pair-compatible with both assigned rows, against the per-row search */
            const uint64_t *cj = g_C[eaj] + (long)g_rows[j] * g_W, *ck = g_C[eak] + (long)g_rows[k] * g_W;
            int asg[32]; memcpy(asg, g_asg, sizeof asg);
            for (int x = 0; x < g_na; x++) g_asg[x] = (x == j || x == k);
            for (int w2 = 0; w2 < g_W; w2++) for (uint64_t m = cj[w2] & ck[w2]; m; m &= m - 1) {
                int r2 = w2 * 64 + __builtin_ctzll(m), b0 = inc_bad_q(a, r2, 2), b1 = (e[g_W + w2] >> (r2 & 63)) & 1;
                if (b0 != b1) { fprintf(stderr, "glue_mac: bulk triple mismatch (row %d: search %d, bulk %d)\n", r2, b0, b1); exit(3); }
            }
            memcpy(g_asg, asg, sizeof asg);
        }
        return (e[g_W + w] & bit) != 0;
    }
    int asg[32]; memcpy(asg, g_asg, sizeof asg);
    for (int x = 0; x < g_na; x++) g_asg[x] = (x == j || x == k);
    int bad = inc_bad_q(a, r, 2);
    memcpy(g_asg, asg, sizeof asg);
    e[w] |= bit; if (bad) e[g_W + w] |= bit;
    return bad;
}
static int triple_bad(int newa, int row, int j, int k) {
    uint64_t *e = bentry(g_rows[j], g_rows[k], g_Aadj[j] >> k & 1, g_Aadj[newa] >> j & 1, g_Aadj[newa] >> k & 1);
    return bt_test(e, newa, row, j, k);
}
static int inc_bad(int newa, int row) {
    if (!g_tmemo) return inc_bad_q(newa, row, 2);
    int L[32], nl = 0, b = 0;
    for (int a = 0; a < g_na; a++) if (g_asg[a] && a != newa) L[nl++] = a;
    for (int x = 0; x < nl && !b; x++) for (int y = x + 1; y < nl && !b; y++) b = triple_bad(newa, row, L[x], L[y]);
    if (!b && nl >= 3) b = inc_bad_q(newa, row, 3);
    if (g_check_inc) {                                 /* the whole answer against the exhaustive test */
        uint32_t g[32]; int n, idx[32]; build(g, &n, newa, row, idx);
        if (b != bad_containing(g, n, 1u << idx[newa])) { fprintf(stderr, "glue_mac: triple memo mismatch (memo %d)\n", b); exit(3); }
    }
    return b;
}
/* inc_bad's search: sets containing the new A vertex and >= needq of the other assigned A vertices (with the clique /
 * independent checks complete) */
static int inc_bad_q(int newa, int row, int needq) {
    uint32_t g[32]; int n, idx[32]; build(g, &n, newa, row, idx);
    /* a forbidden set with the new A vertex and at most one other A vertex cannot exist here: the row is a depth-0 mask
     * (B + u + a clean) and the node's arc-consistent domains make the new row compatible (pair tables) with every assigned row. So
     * only sets with >= 2 other A vertices are searched; the clique/independent checks stay complete. */
    g_Q = 0; for (int a = 0; a < g_na; a++) if (idx[a] >= 0 && a != newa) g_Q |= 1u << idx[a];
    g_needQ = needq;
    int b = bad_with(g, n, idx[newa]);
    g_needQ = 0;
    if (g_check_inc && b != bad_containing(g, n, 1u << idx[newa])) {
        fprintf(stderr, "glue_mac: incremental check mismatch (new %d, old %d)\n", b, !b); exit(3);
    }
    return b;
}
/* arc consistency (AC-3 with a work queue of A vertices whose domain changed); 0 if a domain empties.
 * ac_from: from < 0 starts with every vertex in the queue, else only `from` (the vertex just assigned); ac_set: the
 * vertices of a mask (forward checking's changed domains). */
/* --ac-small K (2026-10-15, `gemini_ideas11.txt`; default 4, 0 = full arc consistency): below the root, a domain changed
 * by forward checking or propagation is propagated from only while it has <= K rows (only with forward checking on;
 * --no-forward-check / --no-triple-memo keep full arc consistency). Assigned vertices (one row) always
 * propagate, so every row tried is pair-compatible with every assigned row, as inc_bad assumes; the root pass is full.
 * Weaker pruning, same completions: with triple forward checking, propagating from large domains removes little (their
 * union is nearly everything) at most of the cost (N = 18 delta = 7: 2.6x faster, 12% more nodes; D11: 1.75x). */
static int g_acK = 4, g_acfull;
static int ac_q(uint64_t D[][MAXW], uint32_t start);
static int ac_from(uint64_t D[][MAXW], int from) { return ac_q(D, from < 0 ? (g_na >= 32 ? 0xffffffffu : (1u << g_na) - 1) : 1u << from); }
static int ac_set(uint64_t D[][MAXW], uint32_t start) { return ac_q(D, start); }
static int ac_q(uint64_t D[][MAXW], uint32_t start) {
    /* The tables are symmetric, so row i of a has a support in D[b] (adjacency e) iff i lies in the union U_e of the
     * table rows of D[b]'s members: when D[b] changes, compute U_0 and U_1 once and AND them into every other domain
     * (2026-10-06; same domains as checking each row of each arc separately). */
    int na = g_na, W = g_W, q[64], qn = 0; uint32_t inq = 0;
    for (int a = 0; a < na; a++) if (start >> a & 1) { q[qn++] = a; inq |= 1u << a; }
    uint64_t U[2][MAXW];
    while (qn) {
        int b = q[--qn]; inq &= ~(1u << b);
        if (g_acK && !g_acfull && g_fc && g_tmemo) {   /* --ac-small (with forward checking only): small domains only */
            int c = 0; for (int w = 0; w < W && c <= g_acK; w++) c += __builtin_popcountll(D[b][w]);
            if (c > g_acK) continue;
        }
        memset(U[0], 0, sizeof(uint64_t) * W); memset(U[1], 0, sizeof(uint64_t) * W);
        for (int w = 0; w < W; w++) for (uint64_t m = D[b][w]; m; m &= m - 1) {
            int j = w * 64 + __builtin_ctzll(m);
            const uint64_t *c0 = g_C[0] + (long)j * W, *c1 = g_C[1] + (long)j * W;
            for (int x = 0; x < W; x++) { U[0][x] |= c0[x]; U[1][x] |= c1[x]; }
        }
        for (int a = 0; a < na; a++) {
            if (a == b) continue;
            const uint64_t *u = U[g_Aadj[a] >> b & 1]; int changed = 0, any = 0;
            for (int x = 0; x < W; x++) { uint64_t nv = D[a][x] & u[x]; if (nv != D[a][x]) { D[a][x] = nv; changed = 1; } if (nv) any = 1; }
            if (!any) return 0;
            if (changed && !(inq >> a & 1)) { q[qn++] = a; inq |= 1u << a; }
        }
    }
    return 1;
}
static int ac(uint64_t D[][MAXW]) { return ac_from(D, -1); }
static int g_quiet;   /* parent stage: count completions, print nothing */
static void emit(void) {
    if (g_quiet) return;
    uint32_t g[32]; int n, idx[32]; build(g, &n, -1, 0, idx);
    char s[64]; wr(g, n, s); fputs(s, stdout);
    if (g_rows_out) for (int a = 0; a < g_na; a++) printf(a ? ",%u" : " rows=%u", mk[g_rows[a]]);
    putchar('\n');
}
/* B-vertex degree propagation (window only): final degree of B vertex w = bdeg + col + (number of unassigned A
 * vertices that take a row containing w) must lie in [lo, hi]. A saturated w removes the rows containing it from every
 * unassigned domain; if exactly as many unassigned A vertices can still reach w as w still needs, they must all take
 * rows containing w; fewer: dead. Repeated with arc consistency until nothing changes. 0 = dead. */
static int col_prop(uint64_t D[][MAXW], const int *col) {
    for (int changed = 1; changed; ) {
        changed = 0;
        for (int w = 0; w < nb; w++) {
            int cap = g_hi - g_bdeg[w] - col[w], need = g_lo - g_bdeg[w] - col[w], can = 0;
            if (cap < 0) return 0;
            uint32_t who = 0;
            for (int a = 0; a < g_na; a++) if (!g_asg[a]) {
                int hit = 0, rest = 0;
                for (int x = 0; x < g_W; x++) { if (D[a][x] & g_RW[w][x]) hit = 1; if (D[a][x] & ~g_RW[w][x]) rest = 1; }
                if (cap == 0 && hit) {
                    for (int x = 0; x < g_W; x++) D[a][x] &= ~g_RW[w][x];
                    if (!rest) return 0;
                    changed = 1; hit = 0;
                }
                if (hit) { can++; who |= 1u << a; }
            }
            if (need > 0 && can < need) return 0;
            if (need > 0 && can == need)
                for (int a = 0; a < g_na; a++) if (who >> a & 1) {
                    int rest = 0; for (int x = 0; x < g_W; x++) if (D[a][x] & ~g_RW[w][x]) rest = 1;
                    if (rest) { for (int x = 0; x < g_W; x++) D[a][x] &= g_RW[w][x]; changed = 1; }
                }
        }
        if (changed && !ac(D)) return 0;
    }
    return 1;
}
/* forward check (see the triple memo): best just took row i; D is arc consistent with it. 0 = dead. */
static int fc(uint64_t D[][MAXW], int best, int i) {
    int L[32], nl = 0; for (int a = 0; a < g_na; a++) if (g_asg[a] && a != best) L[nl++] = a;
    if (!nl) return 1;
    g_asg[best] = 1; g_rows[best] = i; int ok = 1; uint32_t chg = 0;
    for (int a = 0; a < g_na && ok; a++) if (!g_asg[a]) {
        int changed = 0, any = 0;
        for (int x = 0; x < nl; x++) {
            int j = L[x];
            uint64_t *e = bentry(i, g_rows[j], g_Aadj[best] >> j & 1, g_Aadj[a] >> best & 1, g_Aadj[a] >> j & 1);
            for (int w = 0; w < g_W; w++) {
                for (uint64_t unk = D[a][w] & ~e[w]; unk; unk &= unk - 1) bt_test(e, a, w * 64 + __builtin_ctzll(unk), best, j);
                uint64_t nv = D[a][w] & ~e[g_W + w];
                if (nv != D[a][w]) { D[a][w] = nv; changed = 1; }
            }
        }
        for (int w = 0; w < g_W; w++) if (D[a][w]) any = 1;
        if (!any) ok = 0; else if (changed) chg |= 1u << a;
    }
    g_asg[best] = 0;
    return ok && (!chg || ac_set(D, chg));
}
static uint64_t g_Ebuf[32][32][MAXW];
static void search(uint64_t D[][MAXW], int nass, int *col) {
    g_nodes++;
    int rem = g_na - nass;
    if (g_maxcomp >= 0 && g_comp >= g_maxcomp) return;
    if (g_win) for (int w = 0; w < nb; w++) {
        if (g_bdeg[w] + col[w] > g_hi) return;
        if (g_bdeg[w] + col[w] + rem < g_lo) return;
    }
    if (g_win && rem && !col_prop(D, col)) return;
    if (rem == 0) { if (g_cur >= 0 && !aut_least()) { g_autdrop++; return; } g_comp++; emit(); return; }
    int best = -1, bsz = 1 << 30;
    for (int a = 0; a < g_na; a++) if (!g_asg[a]) {
        int c = 0; for (int w = 0; w < g_W; w++) c += __builtin_popcountll(D[a][w]);
        if (c < bsz) { bsz = c; best = a; } }
    for (int w = 0; w < g_W; w++) { uint64_t m = D[best][w];
        while (m) { int i = w * 64 + __builtin_ctzll(m); m &= m - 1;
            if (g_force && mk[i] != g_frow[best]) continue;
            uint64_t (*E)[MAXW] = g_Ebuf[nass];   /* one domain copy per search depth (no malloc per tried row) */
            for (int a = 0; a < g_na; a++) memcpy(E[a], D[a], sizeof(uint64_t) * g_W);
            memset(E[best], 0, sizeof(uint64_t) * MAXW); E[best][i / 64] = 1ULL << (i % 64);
            uint32_t tw = 0; int twdead = 0;   /* --aut-break: unassigned twins t > best need row >= i, t < best row <= i */
            if (g_cur >= 0) {
                uint32_t hi = g_twhi[g_cur][best], lo = g_twlo[g_cur][best];
                for (int t = 0; t < g_na && !twdead; t++) if (!g_asg[t] && ((hi | lo) >> t & 1)) {
                    int any = 0;
                    for (int w = 0; w < g_W; w++) {
                        uint64_t keep = w < i / 64 ? 0 : w > i / 64 ? ~0ULL : ~0ULL << (i % 64);   /* rows >= i */
                        if (lo >> t & 1) keep = w < i / 64 ? ~0ULL : w > i / 64 ? 0 : (i % 64 == 63 ? ~0ULL : (2ULL << (i % 64)) - 1);   /* rows <= i */
                        uint64_t nv = E[t][w] & keep; if (nv != E[t][w]) { E[t][w] = nv; tw |= 1u << t; } if (nv) any = 1;
                    }
                    if (!any) twdead = 1;
                }
            }
            if (twdead) continue;
            /* the incremental test first (2026-10-06: it rejects ~60% of rows and is now cheaper than the arc
             * consistency it saves); the node's domains are already arc consistent, so row i is pair-compatible with
             * every assigned row, as inc_bad assumes */
            if (!inc_bad(best, i) && ac_set(E, 1u << best | tw) && (!g_fc || !g_tmemo || fc(E, best, i))) {
                g_asg[best] = 1; g_rows[best] = i;
                for (int v = 0; v < nb; v++) if (mk[i] >> v & 1) col[v]++;
                search(E, nass + 1, col);
                for (int v = 0; v < nb; v++) if (mk[i] >> v & 1) col[v]--;
                g_asg[best] = 0;
            }
        } }
}
/* one pair (A graph adj of order ord, current B): domains, arc consistency, search; 1 if it reached the search */
static int run_pair(const uint32_t *adj, int ord) {
    g_na = ord; memset(g_Aadj, 0, sizeof g_Aadj); memcpy(g_Aadj, adj, sizeof(uint32_t) * ord);
    if (g_win && (ord < g_lo || ord > g_hi)) return 0;          /* u's degree is |A| */
    uint64_t (*D)[MAXW] = calloc(g_na ? g_na : 1, sizeof(uint64_t) * MAXW); int dead = 0;
    for (int a = 0; a < g_na && !dead; a++) {
        int da = __builtin_popcount(g_Aadj[a]), any = 0;
        for (int i = 0; i < nm; i++) {
            int s = __builtin_popcount(mk[i]);
            if (g_win && (da + 1 + s < g_lo || da + 1 + s > g_hi)) continue;
            D[a][i / 64] |= 1ULL << (i % 64); any = 1;
        }
        if (!any) dead = 1;
    }
    g_acfull = 1; if (!dead && g_na && !ac(D)) dead = 1; g_acfull = 0;
    if (!dead) { int col[32] = {0}; memset(g_asg, 0, sizeof g_asg); search(D, 0, col); }
    free(D);
    return !dead;
}
/* --parents: is p (order n-1) isomorphic to c (order n) minus some vertex? (backtracking with degree checks) */
static int iso_ext(const uint32_t *x, const uint32_t *y, int n, int *map, int k, uint32_t used) {
    if (k == n) return 1;
    for (int j = 0; j < n; j++) if (!(used >> j & 1) && __builtin_popcount(x[k]) == __builtin_popcount(y[j])) {
        int ok = 1;
        for (int i = 0; i < k && ok; i++) if ((x[k] >> i & 1) != (y[j] >> map[i] & 1)) ok = 0;
        if (ok) { map[k] = j; if (iso_ext(x, y, n, map, k + 1, used | 1u << j)) return 1; }
    }
    return 0;
}
/* is p (order pn) an induced subgraph of c (order n)? injective map preserving adjacency and non-adjacency */
static int sub_ext(const uint32_t *p, int pn, const uint32_t *c, int n, int *map, int k, uint32_t used) {
    if (k == pn) return 1;
    for (int j = 0; j < n; j++) if (!(used >> j & 1) && __builtin_popcount(c[j]) >= __builtin_popcount(p[k])) {
        int ok = 1;
        for (int i = 0; i < k && ok; i++) if ((p[k] >> i & 1) != (c[j] >> map[i] & 1)) ok = 0;
        if (ok) { map[k] = j; if (sub_ext(p, pn, c, n, map, k + 1, used | 1u << j)) return 1; }
    }
    return 0;
}
static int is_induced_sub(const uint32_t *p, int pn, const uint32_t *c, int n) {
    if (pn == n - 1) {   /* one-vertex deletions: isomorphism tests with degree checks (fast) */
        for (int v = 0; v < n; v++) {
            uint32_t d[32] = {0}; int k = 0, idx[32];
            for (int x = 0; x < n; x++) idx[x] = x == v ? -1 : k++;
            for (int x = 0; x < n; x++) if (x != v) for (int y = 0; y < n; y++) if (y != v && (c[x] >> y & 1)) d[idx[x]] |= 1u << idx[y];
            int map[32];
            if (iso_ext(p, d, n - 1, map, 0, 0)) return 1;
        }
        return 0;
    }
    int map[32]; return sub_ext(p, pn, c, n, map, 0, 0);
}
int main(int argc, char **argv) {
    const char *Af = 0, *Bf = 0, *Pf = 0, *apool = 0, *outbase = 0; int plo = 0, plo_set = 0, rows_calc = 0, list_rows = 0, first = 1;
    KMAXREG = 1 << 20;
    /* worker form (worker.py: "<binary> <k> <input> <output_base> extra..."): k, then the batch file (the B side),
     * then the output base; --a-pool names the fixed A side; output goes to <output_base>.g6 */
    if (argc > 3 && argv[1][0] >= '0' && argv[1][0] <= '9') {
        MINREG = atoi(argv[1]); Bf = argv[2]; outbase = argv[3]; first = 4;
        if (MINREG < 1) { fprintf(stderr, "glue_mac: bad k %s\n", argv[1]); return 1; }
    }
    for (int i = first; i < argc; i++) {
        if (!strcmp(argv[i], "--omega") && i + 1 < argc) OMEGA = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--alpha") && i + 1 < argc) ALPHA = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--maxreg") && i + 1 < argc) KMAXREG = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--lo") && i + 1 < argc) { g_lo = atoi(argv[++i]); g_win |= 1; }
        else if (!strcmp(argv[i], "--hi") && i + 1 < argc) { g_hi = atoi(argv[++i]); g_win |= 2; }
        else if (!strcmp(argv[i], "--max-completions") && i + 1 < argc) g_maxcomp = atol(argv[++i]);
        else if (!strcmp(argv[i], "--rows")) g_rows_out = 1;
        else if (!strcmp(argv[i], "--aut-break")) g_autb = 1;
        else if (!strcmp(argv[i], "--check-inc")) g_check_inc = 1;
        else if (!strcmp(argv[i], "--no-triple-memo")) g_tmemo = 0;
        else if (!strcmp(argv[i], "--no-forward-check")) g_fc = 0;
        else if (!strcmp(argv[i], "--no-bulk-triples")) g_bulk_on = 0;
        else if (!strcmp(argv[i], "--bulk-loop")) g_bulk_loop = 1;
        else if (!strcmp(argv[i], "--ac-small") && i + 1 < argc) g_acK = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--check-bulk")) g_check_bulk = 1;
        else if (!strcmp(argv[i], "--parents") && i + 1 < argc) Pf = argv[++i];
        else if (!strcmp(argv[i], "--parent-lo") && i + 1 < argc) { plo = atoi(argv[++i]); plo_set = 1; }
        else if (!strcmp(argv[i], "--compute-rows")) rows_calc = 1;
        else if (!strcmp(argv[i], "--rows-brute")) g_rows_brute = 1;
        else if (!strcmp(argv[i], "--list-rows")) list_rows = rows_calc = 1;
        else if (!strcmp(argv[i], "--prefix-reuse")) g_prefix = 1;
        else if (!strcmp(argv[i], "--a-pool") && i + 1 < argc) apool = argv[++i];
        else if (!strcmp(argv[i], "--force") && i + 1 < argc) {
            g_force = 1; int k = 0; for (char *q = strtok(argv[++i], ","); q; q = strtok(NULL, ",")) g_frow[k++] = strtoul(q, 0, 10); }
        else if (argv[i][0] == '-') { fprintf(stderr, "bad arg %s\n", argv[i]); return 1; }
        else if (outbase) { fprintf(stderr, "worker form: unexpected argument %s\n", argv[i]); return 1; }
        else if (!Af) Af = argv[i]; else if (!Bf) Bf = argv[i];
        else { fprintf(stderr, "too many files\n"); return 1; }
    }
    if (outbase) {
        if (!apool) { fprintf(stderr, "worker form needs --a-pool\n"); return 1; }
        Af = apool;
        char *op = malloc(strlen(outbase) + 4); sprintf(op, "%s.g6", outbase);
        if (!freopen(op, "w", stdout)) { fprintf(stderr, "cannot write %s\n", op); return 1; }
        free(op);
    } else if (apool) { fprintf(stderr, "--a-pool is for the worker form only\n"); return 1; }
    if (list_rows && !Bf && Af) { Bf = Af; Af = 0; }   /* --list-rows takes only the B file */
    if (!OMEGA || !ALPHA || !Bf || (!Af && !list_rows) || (g_win && g_win != 3)) {
        fprintf(stderr, "usage: glue_mac --omega W --alpha A [--maxreg M] [--lo L --hi H] [--max-completions N] [--rows] "
                        "[--force r1,...] [--parents P [--parent-lo L]] [--aut-break] [--compute-rows] [--no-triple-memo] [--no-forward-check] [--no-bulk-triples] [--check-bulk] [--ac-small K] A_pool.g6 B_lists.m\n"
                        "   or (worker form): glue_mac <k> <B batch> <output base> --a-pool A_pool.g6 --omega W --alpha A ...\n"
                        "   or: glue_mac --omega W --alpha A [--maxreg M] --list-rows B.g6   (each B's depth-0 rows)\n"
                        "  --compute-rows: compute B's rows (ignore masks on the B lines); --rows-brute: the old 2^nb row loop\n"
                        "  --prefix-reuse: reuse the row levels of the previous B's shared leading vertices (same rows; pays on\n"
                        "                  sorted input)\n"
                        "  --check-inc: compare the incremental forbidden-set test with bad_containing on every call (tests)\n"
                        "  --check-bulk: check every bulk-triple fill against the direct test (tests); --bulk-loop: the old\n"
                        "                per-vertex bulk-triple loop\n"
                        "  (details of every option: the header comment of src/glue_mac.c)\n"); return 1; }
    if (Pf && g_force) { fprintf(stderr, "--parents and --force cannot be combined\n"); return 1; }
    if (g_autb && g_force) { fprintf(stderr, "--aut-break and --force cannot be combined\n"); return 1; }
    if (g_autb && list_rows) { fprintf(stderr, "--aut-break is for gluing, not --list-rows\n"); return 1; }
    if (!plo_set) plo = g_lo - 1;
    /* A pool */
    int capA = 1024, nA = 0, aord = -1; uint32_t (*Aadj)[32] = malloc(sizeof *Aadj * capA);
    char *line = malloc(1 << 20);
    FILE *fa = Af ? fopen(Af, "r") : 0; if (Af && !fa) { fprintf(stderr, "cannot open %s\n", Af); return 1; }
    long lnA = 0;
    while (fa && fgets(line, 1 << 20, fa)) {
        lnA++;
        char *t = strtok(line, " \n"); if (!t) continue;
        { const char *why; if (g6_check(t, 31, &why) < 0) { fprintf(stderr, "glue_mac: %s line %ld: bad g6 '%.80s': %s\n", Af, lnA, t, why); return 1; } }
        if (nA == capA) { capA *= 2; Aadj = realloc(Aadj, sizeof *Aadj * capA); }
        int n = rd(t, Aadj[nA]);
        if (aord >= 0 && n != aord) { fprintf(stderr, "A pool has mixed orders\n"); return 1; }
        aord = n; nA++;
    }
    if (fa) fclose(fa);
    if (g_autb && nA) {   /* Aut and twins of every A-pool graph */
        g_autp = calloc(nA, sizeof *g_autp); g_autn = calloc(nA, sizeof(int));
        g_twhi = calloc(nA, sizeof *g_twhi); g_twlo = calloc(nA, sizeof *g_twlo);
        double sum = 0; int ncap = 0;
        for (int x = 0; x < nA; x++) {
            int cap = 16; uint8_t pm[32] = {0}; g_autp[x] = malloc(sizeof **g_autp * cap); g_autcap = 0;
            aut_dfs(Aadj[x], aord, pm, 0, 0, x, &cap); ncap += g_autcap; sum += g_autn[x];
            for (int v = 0; v < aord; v++) for (int t = 0; t < aord; t++)
                if (t != v && (Aadj[x][v] & ~(1u << t)) == (Aadj[x][t] & ~(1u << v))) { if (t > v) g_twhi[x][v] |= 1u << t; else g_twlo[x][v] |= 1u << t; }
        }
        fprintf(stderr, "glue_mac: --aut-break: %d A-pool graphs, mean |Aut| %.2f (%d capped at %d)\n", nA, sum / nA, ncap, AUT_CAP);
    }
    /* parents: "<parent g6> <child index> ..." (0-based lines of the A pool); every parent is checked to be a
     * one-vertex deletion of each of its children */
    int nP = 0, capP = 256, *pc0 = 0, *pcn = 0, *pord = 0, *pch = 0, npch = 0, cappch = 1024; uint32_t (*Padj)[32] = 0;
    char *pskip = calloc(nA ? nA : 1, 1);
    if (Pf) {
        Padj = malloc(sizeof *Padj * capP); pc0 = malloc(sizeof(int) * capP); pcn = malloc(sizeof(int) * capP); pord = malloc(sizeof(int) * capP);
        pch = malloc(sizeof(int) * cappch);
        FILE *fp = fopen(Pf, "r"); if (!fp) { fprintf(stderr, "cannot open %s\n", Pf); return 1; }
        long lnP = 0;
        while (fgets(line, 1 << 20, fp)) {
            lnP++;
            char *t = strtok(line, " \n"); if (!t) continue;
            { const char *why; if (g6_check(t, 31, &why) < 0) { fprintf(stderr, "glue_mac: %s line %ld: bad g6 '%.80s': %s\n", Pf, lnP, t, why); return 1; } }
            if (nP == capP) { capP *= 2; Padj = realloc(Padj, sizeof *Padj * capP); pc0 = realloc(pc0, sizeof(int) * capP); pcn = realloc(pcn, sizeof(int) * capP); pord = realloc(pord, sizeof(int) * capP); }
            memset(Padj[nP], 0, sizeof Padj[nP]);
            pord[nP] = rd(t, Padj[nP]);
            if (pord[nP] < 1 || pord[nP] >= aord) { fprintf(stderr, "parent %d: order %d is not below %d\n", nP, pord[nP], aord); return 1; }
            pc0[nP] = npch; pcn[nP] = 0;
            while ((t = strtok(NULL, " \n"))) {
                long c = strtol(t, 0, 10);
                if (c < 0 || c >= nA) { fprintf(stderr, "parent %d: child index %ld out of range\n", nP, c); return 1; }
                if (!is_induced_sub(Padj[nP], pord[nP], Aadj[c], aord)) { fprintf(stderr, "parent %d is not an induced subgraph of A line %ld\n", nP, c); return 1; }
                if (npch == cappch) { cappch *= 2; pch = realloc(pch, sizeof(int) * cappch); }
                pch[npch++] = c; pcn[nP]++;
            }
            nP++;
        }
        fclose(fp);
        fprintf(stderr, "glue_mac: %d parents (window [%d - (d - 1), %d] for d vertices fewer) covering %d child entries\n", nP, plo, g_hi, npch);
    }
    FILE *fb = fopen(Bf, "r"); if (!fb) { fprintf(stderr, "cannot open %s\n", Bf); return 1; }
    long pairs = 0, total = 0; int border = -1;
    long lnB = 0;
    while (fgets(line, 1 << 20, fb)) {
        lnB++;
        char *t = strtok(line, " \n"); if (!t || !strcmp(t, "COUNT") || !strcmp(t, "DONE")) continue;
        { const char *why; if (g6_check(t, KC_MAXN, &why) < 0) {   /* B goes into Bg[KC_MAXN] */
            fprintf(stderr, "glue_mac: %s line %ld: bad g6 '%.80s': %s (B order limit %d)\n", Bf, lnB, t, why, KC_MAXN); return 1; } }
        char g6[64]; strncpy(g6, t, 63); g6[63] = 0;
        uint32_t badj[32]; nb = rd(g6, badj); memcpy(Bg, badj, sizeof(uint32_t) * nb); border = nb;
        if (nb + 1 + aord > 31) { fprintf(stderr, "order %d + 1 + %d exceeds 31\n", nb, aord); return 1; }
        int capm = 1024; mk = malloc(sizeof(uint32_t) * capm); nm = 0;
        while ((t = strtok(NULL, " \n"))) {
            if (!strchr("0123456789", t[0])) break;   /* stop at trailing fields such as "kappa=..." */
            if (rows_calc) continue;                  /* --compute-rows: masks on the line are ignored */
            if (nm == capm) { capm *= 2; mk = realloc(mk, sizeof(uint32_t) * capm); } mk[nm++] = strtoul(t, 0, 10); }
        if (rows_calc) {   /* depth-0 rows: masks m with B + u + a clean (a adjacent to u and m) -- glue --depth0-list */
            nm = rows_incremental(&mk, &capm, g_rows_brute);
            if (nm == 0) { free(mk); pairs += nA; continue; }   /* no row: no completion with any A (glue writes no line) */
            if (list_rows) {   /* glue --depth0-list format: "<g6> <mask> ...", masks ascending */
                fputs(g6, stdout); for (int i = 0; i < nm; i++) printf(" %u", mk[i]); putchar('\n');
                free(mk); continue;
            }
        }
        if (nm > 64 * MAXW) { fprintf(stderr, "%s: %d masks exceed %d\n", g6, nm, 64 * MAXW); return 1; }
        {   /* forbidden sets without an A vertex: B + u (u has no B neighbour) must be clean */
            uint32_t g[32] = {0}; for (int v = 0; v < nb; v++) g[v] = Bg[v];
            if (bad_containing(g, nb + 1, 0)) { fprintf(stderr, "%s: B + u is not clean -- wrong pool for this target\n", g6); return 1; }
        }
        clock_t c0 = clock();
        g_W = (nm + 63) / 64;
        for (int e = 0; e < 2; e++) g_C[e] = calloc((size_t)(nm ? nm : 1) * g_W, 8);
        for (int e = 0; e < 2; e++) for (int i = 0; i < nm; i++) for (int j = i; j < nm; j++)
            if (compat_e(i, j, e)) { g_C[e][(long)i * g_W + j / 64] |= 1ULL << (j % 64); g_C[e][(long)j * g_W + i / 64] |= 1ULL << (i % 64); }
        double tc = (double)(clock() - c0) / CLOCKS_PER_SEC;
        for (int v = 0; v < nb; v++) g_bdeg[v] = __builtin_popcount(Bg[v]);
        memset(g_RW, 0, sizeof g_RW);
        for (int i = 0; i < nm; i++) for (int v = 0; v < nb; v++) if (mk[i] >> v & 1) g_RW[v][i / 64] |= 1ULL << (i % 64);
        tmemo_clear(); long tlook0 = g_tlook, tmiss0 = g_tmiss; bulk_prep();
        long acs = 0, comp0 = g_comp, nodes0 = g_nodes; clock_t c1 = clock();
        /* parent stage: a parent pair (window [plo, hi]) with no completion clears all its children with this B --
         * removing a child's extra A vertex from a completion leaves a completion of the parent (degrees drop by at
         * most 1, forbidden-set freeness is hereditary) */
        int phit = 0, prun = 0; long pnodes0 = g_nodes;
        memset(pskip, 0, nA ? nA : 1);
        if (nP) {
            int lo0 = g_lo; long mc0 = g_maxcomp, cnt0 = g_comp; g_quiet = 1;
            for (int p = 0; p < nP; p++) {
                int open = 0; for (int k = 0; k < pcn[p] && !open; k++) if (!pskip[pch[pc0[p] + k]]) open = 1;
                if (!open) continue;                          /* every child already cleared by an earlier parent */
                g_lo = plo - (aord - pord[p] - 1);
                g_comp = 0; g_maxcomp = 1; run_pair(Padj[p], pord[p]); prun++;
                if (g_comp) phit++; else for (int k = 0; k < pcn[p]; k++) pskip[pch[pc0[p] + k]] = 1;
            }
            g_lo = lo0; g_maxcomp = mc0; g_comp = cnt0; g_quiet = 0;
        }
        long pnodes = g_nodes - pnodes0; int skipped = 0;
        long drop0 = g_autdrop;
        for (int x = 0; x < nA; x++) {
            pairs++;
            if (pskip[x]) { skipped++; continue; }
            g_cur = g_autb ? x : -1;
            acs += run_pair(Aadj[x], aord);
            g_cur = -1;
        }
        fprintf(stderr, "B %s masks=%d pairs=%d ac_survive=%ld completions=%ld nodes=%ld compat_s=%.2f search_s=%.2f",
                g6, nm, nA, acs, g_comp - comp0, g_nodes - nodes0 - pnodes, tc, (double)(clock() - c1) / CLOCKS_PER_SEC);
        if (nP) fprintf(stderr, " parents=%d parents_run=%d parent_hits=%d parent_nodes=%ld skipped=%d", nP, prun, phit, pnodes, skipped);
        if (g_autb) fprintf(stderr, " aut_dropped=%ld", g_autdrop - drop0);
        if (g_tmemo) fprintf(stderr, " triple_lookups=%ld triple_tests=%ld", g_tlook - tlook0, g_tmiss - tmiss0);
        fputc('\n', stderr);
        free(g_C[0]); free(g_C[1]); free(mk); total = g_comp;
    }
    fclose(fb);
    if (!list_rows) printf("COUNT %d %ld\nDONE %ld\n", border < 0 ? 0 : border + 1 + aord, total, pairs);
    if (g_prefix) fprintf(stderr, "prefix-reuse: %ld graphs, %ld of %ld levels reused\n", pf_graphs, pf_levels_reused, pf_levels_total);
    fflush(stdout); free(Aadj); free(line); free(pskip);
    if (nP) { free(Padj); free(pc0); free(pcn); free(pord); free(pch); }
    return 0;
}
