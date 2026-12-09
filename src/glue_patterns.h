/*
 * glue_patterns.h -- g6 I/O, complementation, and Case 1/2 forbidden-
 * pattern derivation shared between glue.c (the crossing-edge DFS) and
 * glue_preprocess.c (offline per-graph B/A-viability preprocessing --
 * see gluing/TODO.md's "look at the further pruning ideas" entry and
 * gluing/glue_forbidden_patterns.md).
 *
 * The two tools search completely different things, but both need the
 * exact same, carefully-verified Case 1/2 derivation and the g6/
 * complement plumbing it sits on -- kept in sync by construction (one
 * implementation, not two) rather than by discipline. See
 * gluing/JOURNAL.md's entry recording why this file exists.
 *
 * Header-only (every function `static`) so each tool's build stays a
 * single `gcc file.c ...` command with nothing extra to link. This
 * DOES mean glue.c is no longer fully self-contained the way it used
 * to be: whenever you rebuild it by hand (e.g. on a macOS host, which
 * builds its own native binary rather than receiving a deployed one),
 * copy this file alongside
 * glue.c, not just glue.c alone.
 */

#ifndef GLUE_PATTERNS_H
#define GLUE_PATTERNS_H

#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>

#include "nauty.h"
#include "gtools.h"

#define MAX_VERTICES 64
#define M 1
#define MAX_B_PATTERNS 8192

/* max_k <= 0 means no upper limit (see callers' GlueCtx-equivalent
 * state) -- takes max_k directly rather than a whole context struct
 * so this stays usable from tools that have no DFS state at all. */
static int reg_size_max(int max_k, int active_n) {
    if (max_k > 0 && max_k < active_n) return max_k;
    return active_n;
}

/* ============================================================
 * g6 I/O (self-contained, mirrors extend_range_k_i.c's helpers)
 * ============================================================ */

static graph *g6_to_graph(const char *s, int *n_out) {
    graph *g = calloc(MAX_VERTICES * M, sizeof(graph));
    int n = graphsize((char *)s);
    if (n <= 0 || n > MAX_VERTICES) { free(g); return NULL; }
    stringtograph((char *)s, g, M);
    *n_out = n;
    return g;
}

static char *graph_to_g6(graph *g, int n, char *buf) {
    int pos = 0;
    buf[pos++] = (char)(n + 63);
    int bi = 0, byte = 0;
    for (int j = 1; j < n; j++) {
        for (int i = 0; i < j; i++) {
            if (ISELEMENT(GRAPHROW(g, i, M), j))
                byte |= (0x20 >> (bi % 6));
            bi++;
            if (bi % 6 == 0) { buf[pos++] = (char)(byte + 63); byte = 0; }
        }
    }
    if (bi % 6 != 0) buf[pos++] = (char)(byte + 63);
    buf[pos] = '\0';
    return buf;
}

/* Complement in place: for target omega==alpha specifically, T_k(omega,
 * alpha-1) is exactly the complement of T_k(omega-1,alpha) (avoiding
 * K_(omega-1)/I_alpha complements to avoiding I_(omega-1)/K_alpha, which
 * is the same space when omega==alpha) -- so the B-pool can be derived
 * from the A-pool file at load time instead of storing a second,
 * separately-generated pool on disk. Does NOT generalize to omega!=alpha
 * (there the B-space is a genuinely different constraint, not a
 * complement of A's). O(n^2) per graph, done once at load time -- no
 * measurable cost next to the DFS search itself. Regularity is complement-
 * invariant (a size-s regular induced subgraph of G is also a size-s
 * regular induced subgraph of the complement, just with a different
 * degree), so this doesn't change which graphs are actually k-clean. */
static void complement_graph(graph *g, int n) {
    for (int i = 0; i < n; i++)
        for (int j = i + 1; j < n; j++) {
            if (ISELEMENT(GRAPHROW(g, i, M), j)) {
                DELELEMENT(GRAPHROW(g, i, M), j);
                DELELEMENT(GRAPHROW(g, j, M), i);
            } else {
                ADDELEMENT(GRAPHROW(g, i, M), j);
                ADDELEMENT(GRAPHROW(g, j, M), i);
            }
        }
}

typedef struct {
    graph **items;
    int count;
    int size;   /* every graph in the pool has this many vertices */
} GraphPool;

static GraphPool load_pool(const char *path, bool complement) {
    GraphPool pool = { NULL, 0, -1 };
    FILE *f = fopen(path, "r");
    if (!f) { perror(path); exit(1); }
    int cap = 64;
    pool.items = malloc(cap * sizeof(graph *));
    char line[4096];
    while (fgets(line, sizeof(line), f)) {
        int len = strlen(line);
        while (len > 0 && (line[len-1] == '\n' || line[len-1] == '\r' || line[len-1] == ' ')) len--;
        line[len] = '\0';
        if (len == 0) continue;
        int n;
        graph *g = g6_to_graph(line, &n);
        if (!g) { fprintf(stderr, "Bad g6 line in %s: %s\n", path, line); continue; }
        if (complement) complement_graph(g, n);
        if (pool.size < 0) pool.size = n;
        else if (n != pool.size) {
            fprintf(stderr, "Error: %s has mixed sizes (%d and %d) -- pool files must be one size\n",
                    path, pool.size, n);
            exit(1);
        }
        if (pool.count == cap) { cap *= 2; pool.items = realloc(pool.items, cap * sizeof(graph *)); }
        pool.items[pool.count++] = g;
    }
    fclose(f);
    return pool;
}

/* ============================================================
 * B-only forbidden-pattern pruning (glue.c's --b-only-pruning,
 * default off).
 *
 * See gluing/glue_forbidden_patterns.md ("Case 1") for the full
 * derivation. Summary: a subset S containing the vertex about to be
 * placed (vi) and drawn only from B (u NOT included -- that's the
 * separate Case 2, below) has a regularity outcome that depends only
 * on B's own fixed structure and vi's B-crossing mask -- never on
 * which A-vertex vi is, what order A is processed in, or any other
 * A-vertex's already-decided mask. So the connectivity requirements
 * that would make such an S regular can be precomputed once per
 * (A,B) pair (B is fixed throughout that pair's whole DFS) and reused
 * as an upfront filter on every A-vertex's mask search, instead of
 * running the full has_K/has_I/regularity check chain on every one of
 * the 2^b masks unconditionally.
 *
 * Direct adaptation of extend_range_k_i.c's solve_kK/PROCESS_KERNEL
 * pattern derivation (see that file for the general form), specialised
 * to a fixed B instead of a growing parent graph. Reads B via nauty's
 * bit[]/GRAPHROW convention (matching how B's own structure is stored
 * everywhere else); produces patterns in the plain 1ULL<<v convention
 * (matching glue.c's dfs()'s `mask` directly -- B's pool-item vertices
 * are already 0-indexed 0..b-1, no offset needed).
 *
 * Deliberately NOT handling u here (Case 2): u's own degree in any
 * S-with-u is always exactly 1 (connected only to vi, never to B), so
 * it only ever constrains a *1-regular* (matching) outcome, a narrow
 * enough slice to warrant its own separate implementation and its own
 * separate benchmark once this piece is verified worthwhile on its
 * own -- see the doc's "Case 3, refined" section for why bundling
 * pattern families together risks masking which piece actually earns
 * its keep.
 * ============================================================ */

/* Derive patterns for one existing-subset size drawn from B. The total
 * regular-subgraph size being targeted is existing_size + 1, once vi
 * joins it. */
static void find_b_only_patterns_for_size(graph *B, int b, int existing_size,
                                           uint64_t *mc_out, uint64_t *mnc_out,
                                           int *count, int max_patterns) {
    if (existing_size < 1 || existing_size > b) return;
    int total_size = existing_size + 1;
    bool total_odd = (total_size & 1) != 0;
    uint64_t subset = (1ULL << existing_size) - 1;
    uint64_t limit = (1ULL << b);
    while (subset < limit) {
        uint64_t temp = subset;
        setword nm = 0;
        int v[MAX_VERTICES];
        for (int i = 0; i < existing_size; i++) {
            v[i] = __builtin_ctzll(temp);
            nm |= bit[v[i]];
            temp &= temp - 1;
        }
        int d[MAX_VERTICES], mn = 999, mx = -1;
        for (int i = 0; i < existing_size; i++) {
            d[i] = __builtin_popcountl(*GRAPHROW(B, v[i], M) & nm);
            if (d[i] < mn) mn = d[i];
            if (d[i] > mx) mx = d[i];
        }
        if (mx - mn <= 1) {
            bool pok = true;
            if (total_odd && (mx & 1) == 1 && mx != mn) pok = false;
            if (pok) {
                if (mx == mn) {
                    if (mx == 0) {
                        /* vi must connect to none of them (stays 0-regular). */
                        if (*count < max_patterns) {
                            mc_out[*count] = 0;
                            mnc_out[*count] = subset;
                            (*count)++;
                        }
                    } else if (existing_size == mx + 1) {
                        /* vi must connect to all of them (becomes (existing_size)-regular). */
                        if (*count < max_patterns) {
                            mc_out[*count] = subset;
                            mnc_out[*count] = 0;
                            (*count)++;
                        }
                    }
                } else {
                    int cnt = 0;
                    for (int i = 0; i < existing_size; i++) if (d[i] == mn) cnt++;
                    if (cnt == mx) {
                        uint64_t mc = 0, mnc = 0;
                        for (int i = 0; i < existing_size; i++) {
                            if (d[i] == mn) mc |= (1ULL << v[i]);
                            else mnc |= (1ULL << v[i]);
                        }
                        if (*count < max_patterns) {
                            mc_out[*count] = mc;
                            mnc_out[*count] = mnc;
                            (*count)++;
                        }
                    }
                }
            }
        }
        uint64_t c = subset & (uint64_t)(-(int64_t)subset);
        uint64_t r = subset + c;
        subset = (((r ^ subset) >> 2) / c) | r;
    }
}

static inline bool is_b_only_forbidden(uint64_t mask, const uint64_t *mc, const uint64_t *mnc, int count) {
    for (int i = 0; i < count; i++)
        if ((mask & mc[i]) == mc[i] && (mask & mnc[i]) == 0)
            return true;
    return false;
}

/* ============================================================
 * Case 2 (glue.c's --case2-pruning, requires --b-only-pruning, default
 * off): subsets S = {u, vi} union (subset of B). See
 * gluing/glue_forbidden_patterns.md "Case 2" for the full derivation
 * (corrects an earlier flawed attempt that didn't enforce this).
 *
 * u's degree in S is always exactly 1 (connected only to vi, never to
 * B) -- so for S to be regular, EVERY member must have degree 1,
 * including u. That forces the target degree to be 1. Since vi's own
 * degree = 1 (from u) + (connections to the B-subset), vi must connect
 * to ZERO of the subset to keep its own degree at 1 -- no exceptions,
 * this is forced regardless of the subset's structure. With vi
 * contributing nothing, each B-subset member's final degree is just
 * its degree *within the subset itself* -- so the subset must already
 * be a perfect matching (every member degree exactly 1) for S to end
 * up 1-regular. A perfect matching only exists on an even number of
 * vertices, so odd existing_size never qualifies.
 *
 * Net result: pattern is always {must_connect=0, must_not_connect=subset}
 * for every subset that induces a perfect matching within B -- much
 * narrower than Case 1 (a single pattern shape, not several), and only
 * ever relevant when checking for degree-1/matching regular subgraphs.
 * ============================================================ */
static void find_case2_patterns_for_size(graph *B, int b, int existing_size,
                                          uint64_t *mc_out, uint64_t *mnc_out,
                                          int *count, int max_patterns) {
    if (existing_size < 2 || existing_size > b || (existing_size & 1) != 0) return;
    uint64_t subset = (1ULL << existing_size) - 1;
    uint64_t limit = (1ULL << b);
    while (subset < limit) {
        uint64_t temp = subset;
        setword nm = 0;
        int v[MAX_VERTICES];
        for (int i = 0; i < existing_size; i++) {
            v[i] = __builtin_ctzll(temp);
            nm |= bit[v[i]];
            temp &= temp - 1;
        }
        bool all_degree_one = true;
        for (int i = 0; i < existing_size; i++) {
            if (__builtin_popcountl(*GRAPHROW(B, v[i], M) & nm) != 1) { all_degree_one = false; break; }
        }
        if (all_degree_one && *count < max_patterns) {
            mc_out[*count] = 0;
            mnc_out[*count] = subset;
            (*count)++;
        }
        uint64_t c = subset & (uint64_t)(-(int64_t)subset);
        uint64_t r = subset + c;
        subset = (((r ^ subset) >> 2) / c) | r;
    }
}

#endif /* GLUE_PATTERNS_H */
