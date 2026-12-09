/*
 * extend_range — depth-first multi-step canonical extension
 *
 * For each input graph G (size n), recursively extends G one vertex at a time
 * up to size M using canonical augmentation (each graph generated exactly once,
 * no shortg deduplication needed). Only graphs of sizes save_from..M are written.
 * Intermediate sizes are never stored on disk.
 *
 * Usage:
 *   extend_range <k> <input.g6> <output_base> --to M [--save-from S]
 *                [--threads N] [--max-k MAX_K] [--skip-base-check]
 *
 * Output:
 *   <output_base>.g6  — one line per output graph: "SIZE g6_string"
 *   stderr            — progress counts per size
 *
 * Compile variants (same flags as extend_graphs):
 *   Scalar:   gcc -O3 -mpopcnt -o extend_range src/extend_range.c \
 *                 -I../erdos_82/nauty2_9_1 ../erdos_82/nauty2_9_1/nauty.a -lm
 *   AVX2+OMP: gcc -O3 -mpopcnt -mavx2 -DUSE_AVX2 -DUSE_OPENMP -fopenmp -o ...
 */

#include <immintrin.h>
#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <time.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#ifdef USE_OPENMP
#include <omp.h>
#endif

#include "nauty.h"
#include "kappa_core.h"
#include "window_core.h"   /* the window test (--window-prune) */
#include "gtools.h"

/* ============================================================
 * Compile-time configuration
 * ============================================================ */

#ifndef MAX_PATTERNS
#define MAX_PATTERNS 50000
#endif

#define MAX_VERTICES 64
/* the kappa clique search's node limit (2026-11-17: a macro so tests can force node-limited kappa, -DKAPPA_NL=...; production 5e7) */
#ifndef KAPPA_NL
#define KAPPA_NL 50000000
#endif
#define M 1  /* one 64-bit word per row; supports graphs up to 64 vertices */

#include "stats_common.h"  /* QuintEntry/QuadEntry hash tables, complement_graph,
                             * cmp_int_asc, stats_exact_clique_number/stats_exact_indep_number
                             * -- shared with graph_stats.c, used by --track-stats below */

/* ============================================================
 * Logging configuration
 * ============================================================ */
static time_t g_last_log_time = 0;
static FILE *g_log_file = NULL;
static const int LOG_INTERVAL_SECONDS = 10;

/* ============================================================
 * Tk(k, omega, alpha, max_k) lookup table
 *
 * Tk(k, omega, alpha, max_k) is a problem-specific threshold, looked up
 * (not computed) from values supplied by the user. TK_NO_MAX_K is a
 * sentinel distinct from every real --max-k value, used for entries
 * where --max-k was not passed -- "absence of max_k is a distinct value
 * of Tk", not the same as any particular max_k integer.
 *
 * max_d_non_neigh and max_d_neigh (the runtime replacements for the old
 * compile-time MAX_D/MAX_D_NEIGH constants) are derived from this table
 * once per run:
 *     max_d_neigh     = Tk(k, omega-1, alpha,   max_k) - 1
 *     max_d_non_neigh = Tk(k, omega,   alpha-1, max_k) - 1
 * (see the derivation and empirical verification at the call site in main)
 * If either lookup has no entry, there is no known degree bound for these
 * flag values -- Tk() returns TK_NOT_FOUND rather than aborting, and the
 * caller (main) falls back to running the FAST PATH unconditionally (no
 * degree-based pruning at all) instead of guessing a bound.
 *
 * Tk(k, m, n, max_k) == Tk(k, n, m, max_k) -- symmetric in the two size
 * arguments -- so TK_TABLE only stores entries with m <= n, and Tk()
 * normalizes (swaps) its omega/alpha arguments to that order before
 * searching, so either ordering resolves to the same stored entry.
 *
 * Tk(2, n, max_k) = n for every k and every max_k -- a closed-form rule
 * (not a table lookup), checked before TK_TABLE.
 * ============================================================ */
#define TK_NO_MAX_K (-1)
#define TK_NOT_FOUND (-1)

typedef struct {
    int k, m, n, max_k;  /* m <= n by convention; max_k == TK_NO_MAX_K means --max-k absent */
    int value;
} TkEntry;

static const TkEntry TK_TABLE[] = {
    {5, 3, 3, TK_NO_MAX_K, 5},
    {5, 3, 3, 5,           5},
    {5, 3, 4, TK_NO_MAX_K, 7},
    {5, 3, 4, 5,           8},
    {5, 3, 5, TK_NO_MAX_K, 9},
    {5, 3, 5, 5,           10},
    {5, 4, 4, TK_NO_MAX_K, 10},
    {5, 4, 4, 5,           12},
    {5, 4, 5, TK_NO_MAX_K, 13},
    {5, 4, 5, 5,           16},
    {5, 5, 5, TK_NO_MAX_K, 17},
    {5, 5, 5, 5,           21},
    {6, 3, 3, TK_NO_MAX_K, 6},
    {6, 3, 3, 6,           6},
    {6, 3, 4, TK_NO_MAX_K, 9},
    {6, 3, 4, 6,           9},
    {6, 3, 5, TK_NO_MAX_K, 11},
    {6, 3, 5, 6,           12},
    {6, 3, 6, TK_NO_MAX_K, 14},
    {6, 3, 6, 6,           14},
    {6, 4, 4, TK_NO_MAX_K, 13},
    {6, 4, 4, 6,           18},
    {6, 4, 5, TK_NO_MAX_K, 16},
    {6, 4, 5, 6,           19},
    {6, 4, 6, TK_NO_MAX_K, 18},
};
#define TK_TABLE_SIZE (sizeof(TK_TABLE) / sizeof(TK_TABLE[0]))

/* Returns the table value, or TK_NOT_FOUND if no entry matches. Symmetric:
 * callers may pass omega/alpha in either order. */
static int Tk(int k, int omega, int alpha, int max_k) {
    int m = omega < alpha ? omega : alpha;
    int n = omega < alpha ? alpha : omega;
    if (m == 2) return n;  /* Tk(2, n, ...) = n, for every k and max_k */
    for (size_t i = 0; i < TK_TABLE_SIZE; i++) {
        const TkEntry *e = &TK_TABLE[i];
        if (e->k == k && e->m == m && e->n == n && e->max_k == max_k)
            return e->value;
    }
    return TK_NOT_FOUND;
}


/* Runtime max pattern size; set from --max-k before any parallel region */
static int g_max_pattern_size = 22;

/* Min-degree candidate filter (see generate_children_with_allowed): on by default whenever the canonical-parent
 * check is on; --no-min-degree-filter turns it off.  Never applied with --skip-canonical-parent. */
static int g_min_degree_filter = 1;
/* Full (unrestricted) max pattern size — not changed by --max-k; used beyond --max-to */
static const int g_full_max_pattern_size = 22;

/* Per-depth timing (indexed by child vertex count n+1) */
static double g_pattern_time_by_n[MAX_VERTICES] = {0};   /* find_new_forbidden_patterns */
static double g_filter_time_by_n[MAX_VERTICES]  = {0};   /* SIMD candidate filtering */
static double g_post_pass_time_by_n[MAX_VERTICES] = {0}; /* --max-to post-pass check */

/* SIMD tier */
#if defined(USE_AVX512)
  #define VECTOR_WIDTH 16
  #define ALIGNMENT 64
  #define SIMD_NAME "AVX-512"
#elif defined(USE_AVX2)
  #define VECTOR_WIDTH 8
  #define ALIGNMENT 32
  #define SIMD_NAME "AVX2"
#elif defined(USE_SSE42)
  #define VECTOR_WIDTH 4
  #define ALIGNMENT 16
  #define SIMD_NAME "SSE4.2"
#else
  #define VECTOR_WIDTH 1
  #define ALIGNMENT 8
  #define SIMD_NAME "Scalar"
#endif

/* ============================================================
 * Data structures
 * ============================================================ */

typedef struct {
    int *lab, *ptn, *orbits;
    setword *workspace;
    int max_n;
} NautyBuffers;

typedef struct {
    uint32_t must_connect;
    uint32_t must_not_connect;
} ForbiddenPattern;

typedef struct {
    uint32_t *connect_array;
    uint32_t *not_connect_array;
    int count;
    int padded_count;
} ForbiddenPatternsSIMD;

typedef struct {
    uint32_t *allowed;
    int count;
    uint64_t capacity;
} AllowedSet;

typedef struct {
    graph **canonical_graphs;
    graph **original_graphs;
    int n;
    int count;
    int capacity;
} GraphList;

typedef struct {
    graph *canon;
    graph *original;
} CanonEntry;

/* Thread-local canon_n for thread-safe qsort comparison */
static __thread int tls_canon_n = 0;

/* Minimal per-depth statistics (thread-private; aggregated at end) */
typedef struct {
    long total_generated;
    long after_prefiltered;
    long after_edge_filtered;
    long after_edge_count_filtered;
    long duplicates_removed;
    long not_canonical_parent_removed;
    long unique_count;
} DepthStats;

/* ============================================================
 * Utility functions
 * ============================================================ */

static inline int min_int(int a, int b) { return a < b ? a : b; }

static inline void add_edge(graph *g, int u, int v) {
    ADDELEMENT(GRAPHROW(g, u, M), v);
    ADDELEMENT(GRAPHROW(g, v, M), u);
}
static inline bool has_edge(graph *g, int u, int v) {
    return ISELEMENT(GRAPHROW(g, u, M), v);
}

/* ============================================================
 * Fast Ramsey Shields (Corrected Pointer Arithmetic)
 *
 * has_K(mask, adj, size)/has_I(mask, adj, size): does a clique/independent
 * set of exactly `size` vertices exist within `mask`? Backtracking search:
 * pick a vertex, restrict the remaining candidate pool to those that are
 * (for K) adjacent, or (for I) non-adjacent, to it, and recurse needing one
 * fewer vertex. Only ever considers larger-indexed vertices at each step
 * (via the ctz/mask-clearing order), so every subset is tried exactly once.
 * ============================================================ */

static bool has_K_rec(uint32_t cand, const graph *adj, int remaining) {
    if (remaining <= 1) return cand != 0;
    uint32_t m = cand;
    while (m) {
        int v = __builtin_ctz(m);
        m &= m - 1;  /* m now holds only elements > v */
        uint32_t next = 0;
        uint32_t t = m;
        while (t) {
            int w = __builtin_ctz(t);
            t &= t - 1;
            if (ISELEMENT(adj + v * M, w)) next |= (1U << w);
        }
        if (has_K_rec(next, adj, remaining - 1)) return true;
    }
    return false;
}

static inline bool has_K(uint32_t mask, const graph *adj, int size) {
    if (size <= 0) return true;
    return has_K_rec(mask, adj, size);
}

static bool has_I_rec(uint32_t cand, const graph *adj, int remaining) {
    if (remaining <= 1) return cand != 0;
    uint32_t m = cand;
    while (m) {
        int v = __builtin_ctz(m);
        m &= m - 1;  /* m now holds only elements > v */
        uint32_t next = 0;
        uint32_t t = m;
        while (t) {
            int w = __builtin_ctz(t);
            t &= t - 1;
            if (!ISELEMENT(adj + v * M, w)) next |= (1U << w);
        }
        if (has_I_rec(next, adj, remaining - 1)) return true;
    }
    return false;
}

static inline bool has_I(uint32_t mask, const graph *adj, int size) {
    if (size <= 0) return true;
    return has_I_rec(mask, adj, size);
}

/* ============================================================
 * Two-vertex neighbourhood pruning (second, independent degree-bound
 * method -- compare against the single-vertex max_d_neigh/max_d_non_neigh
 * method above; both default OFF, and can be run separately or together
 * for benchmarking via --two-vertex-pruning / --degree-bound. Neither
 * has shown much advantage over plain FAST PATH so far -- see
 * gluing/gluing.md).
 *
 * max_d_neigh/max_d_non_neigh look only at the new vertex u's own degree.
 * This method additionally compares u against every already-placed vertex
 * v and looks at the four sets their neighbourhoods carve the rest of the
 * graph into:
 *
 *   A  = N(u) ∩ N(v)        (checked only when u-v is an edge)
 *   C  = N̄(u) ∩ N̄(v)        (checked only when u-v is a non-edge)
 *   Bu = N(u) \ N(v), Bv = N(v) \ N(u)   (checked regardless)
 *
 * Each set inherits its bound the same way max_d_neigh/max_d_non_neigh
 * did (a Ramsey pigeonhole on a property the set gets for free by being a
 * subset of the clean parent), but two placed vertices instead of one
 * "use up" two units of clique/independent-set budget instead of one:
 *
 *   A:  both u and v connect to every vertex of A, so a K_p inside A
 *       becomes K_(p+2) with {u,v} added -- A must avoid K_(omega-2).
 *       Neither u nor v can extend an independent set through an edge
 *       between them, so A's I_alpha ceiling is unchanged.
 *       limit_a = Tk(omega-2, alpha) - 1
 *
 *   C:  neither u nor v connects to any vertex of C, so an I_q inside C
 *       becomes I_(q+2) with {u,v} added -- C must avoid I_(alpha-2).
 *       Neither can extend a clique through their non-edge, so C's
 *       K_omega ceiling is unchanged.
 *       limit_c = Tk(omega, alpha-2) - 1
 *
 *   Bu: every vertex connects to u (clique grows by 1) but not to v
 *       (independent set grows by 1) -- Bu must avoid K_(omega-1) AND
 *       I_(alpha-1) simultaneously, i.e. |Bu| >= Tk(omega-1, alpha-1)
 *       forces one or the other. Same bound applies to Bv by symmetry.
 *       limit_b = Tk(omega-1, alpha-1) - 1
 *
 * As with the single-vertex method, a missing Tk() entry leaves that one
 * limit at INT_MAX (that particular sub-check is skipped, not a full
 * fallback) rather than guessing. min_limit is the smallest of the three
 * and gates the whole per-v loop: below it, n is too small for any of the
 * three sets to possibly exceed its bound, so the loop is skipped
 * entirely (mirrors the FAST PATH bypass on max_d_neigh/max_d_non_neigh).
 *
 * gate_a/gate_b/gate_c (== limit_{a,b,c} + 1, INT_MAX stays INT_MAX) are
 * the true per-check activation thresholds, tighter than limit_a/limit_b/
 * limit_c themselves: A, B, and C all exclude v itself (no self-loops),
 * so each one's absolute maximum possible size given n already-placed
 * vertices is n-1, not n. A rejection is only even possible once n-1 can
 * exceed the limit, i.e. n > limit+1 -- at n == limit+1, max possible
 * size equals the limit exactly, so the check is *provably* a no-op at
 * that n, not just empirically unlikely (confirmed empirically too: a
 * TV_STATS run at n == limit_b+1 recorded max_b == limit_b, never
 * exceeding it, matching this argument -- an earlier version of this
 * comment claimed B's plain `n > limit_b` gate needed no such adjustment;
 * that was wrong, see commit history). */
typedef struct {
    int enabled;
    int limit_a, limit_b, limit_c;
    int gate_a, gate_b, gate_c;
    int min_limit;
} TwoVertexBound;

/* parent_original rows are in nauty's internal setword bit layout (only
 * ever read elsewhere through ISELEMENT/GRAPHROW), which does not match
 * the plain `1U << i` convention used for val/candidate masks throughout
 * this file. Converting once per level into that plain convention lets
 * two_vertex_pruned compare u's and v's neighbourhoods directly with
 * ordinary bitwise ops -- ANDing a raw nauty row against a candidate mask
 * without this conversion silently compares mismatched bit orderings. */
static void build_std_adjacency(const graph *adj, int n, uint64_t *std_adj) {
    for (int v = 0; v < n; v++) {
        uint64_t row = 0;
        for (int w = 0; w < n; w++)
            if (w != v && ISELEMENT(adj + v * M, w)) row |= (1ULL << w);
        std_adj[v] = row;
    }
}

/* Diagnostic only (single-threaded investigation, not OMP-safe -- no
 * atomics): tracks how close A/B/C actually get to their limits and how
 * often the check fires at all, to empirically test whether the bound is
 * ever live in practice rather than reasoning about it in the abstract.
 * Zero-cost when TV_STATS is undefined. */
#ifdef TV_STATS
static long g_tv_calls = 0, g_tv_rejects = 0;
static int g_tv_max_a = -1, g_tv_max_b = -1, g_tv_max_c = -1;
#endif

static inline bool two_vertex_pruned(uint32_t adj_u, const uint64_t *std_adj,
                                      int n, const TwoVertexBound *tv) {
    if (!tv->enabled || n <= tv->min_limit) return false;
#ifdef TV_STATS
    g_tv_calls++;
#endif

    uint64_t mask = (1ULL << n) - 1;
    uint64_t au = (uint64_t)adj_u & mask;
    uint64_t anti_u = (~au) & mask;

    for (int v = 0; v < n; v++) {
        /* av's self bit is always 0 (no self-loops), so its complement
         * anti_v would otherwise carry a spurious bit v=1 ("v is not
         * adjacent to v") that inflates B/C counts by wrongly including
         * v itself as a member of its own unshared/common-anti set.
         * not_v strips that bit from both complements before combining. */
        uint64_t not_v = mask & ~(1ULL << v);
        uint64_t av = std_adj[v];
        uint64_t anti_v = (~av) & not_v;
        uint64_t anti_u_v = anti_u & not_v;

        if (n > tv->gate_b) {
            int size_bu = __builtin_popcountll(au & anti_v);
            int size_bv = __builtin_popcountll(av & anti_u_v);
#ifdef TV_STATS
            if (size_bu > g_tv_max_b) g_tv_max_b = size_bu;
            if (size_bv > g_tv_max_b) g_tv_max_b = size_bv;
#endif
            if (size_bu > tv->limit_b) {
#ifdef TV_STATS
                g_tv_rejects++;
#endif
                return true;
            }
            if (size_bv > tv->limit_b) {
#ifdef TV_STATS
                g_tv_rejects++;
#endif
                return true;
            }
        }

        if ((au >> v) & 1ULL) {
            if (n > tv->gate_a) {
                int size_a = __builtin_popcountll(au & av);
#ifdef TV_STATS
                if (size_a > g_tv_max_a) g_tv_max_a = size_a;
#endif
                if (size_a > tv->limit_a) {
#ifdef TV_STATS
                    g_tv_rejects++;
#endif
                    return true;
                }
            }
        } else {
            if (n > tv->gate_c) {
                int size_c = __builtin_popcountll(anti_u_v & anti_v);
#ifdef TV_STATS
                if (size_c > g_tv_max_c) g_tv_max_c = size_c;
#endif
                if (size_c > tv->limit_c) {
#ifdef TV_STATS
                    g_tv_rejects++;
#endif
                    return true;
                }
            }
        }
    }
    return false;
}

static NautyBuffers *create_nauty_buffers(int max_n) {
    NautyBuffers *b = malloc(sizeof(NautyBuffers));
    b->lab = malloc(max_n * sizeof(int));
    b->ptn = malloc(max_n * sizeof(int));
    b->orbits = malloc(max_n * sizeof(int));
    b->workspace = malloc(160 * M * max_n * sizeof(setword));
    b->max_n = max_n;
    return b;
}
static void free_nauty_buffers(NautyBuffers *b) {
    free(b->lab); free(b->ptn); free(b->orbits); free(b->workspace); free(b);
}

static void canonicalize_graph(graph *g, int n, graph *canon, NautyBuffers *b) {
    DEFAULTOPTIONS_GRAPH(options);
    statsblk stats;
    options.getcanon = TRUE;
    options.defaultptn = TRUE;
    for (int i = 0; i < n; i++) b->lab[i] = i;
    nauty(g, b->lab, b->ptn, NULL, b->orbits, &options, &stats,
          b->workspace, 100 * M, M, n, canon);
}

/* ============================================================
 * --track-stats: per-completion structural stats for ALL generated
 * graphs (not just size >= save_from), emitted as STATS lines alongside
 * the existing COUNT lines. Opt-in (default off) since exact omega/alpha
 * needs a real clique/independent-set search per graph -- not free, even
 * though the search's own K_omega/I_alpha-freeness pruning already
 * guarantees it terminates within omega-1/alpha-1 exactly (no truncation
 * risk the way graph_stats.c's generic --max-search cap has: a completion
 * is *guaranteed* K_omega-free, so capping the clique search at omega-1
 * always finds the true exact value). See gluing.md / track_stats_plan.md
 * for the full design.
 *
 * No new parameters threaded through recurse_range()/process_one_graph()
 * (already ~19 positional params each) -- track_stats is a read-only
 * global set once in main(), and only the actual hash-table insert is
 * synchronized (a `#pragma omp critical`); the expensive per-graph
 * computation (clique search, self-comp check) happens outside it, using
 * only thread-local stack state, matching this file's own existing
 * counts[]/output-writing synchronization pattern.
 * ============================================================ */
static bool g_track_stats = false;
static QuintEntry **g_quint_hist[MAX_VERTICES + 1];        /* [size] -> lazily calloc'd bucket array */
static QuadEntry  **g_selfcomp_quad_hist[MAX_VERTICES + 1];
static long g_omega_hist[MAX_VERTICES + 1][MAX_VERTICES + 1]; /* [size][omega] -- small, always static */

/* Same staged cheapest-first filters as graph_stats.c's is_self_complementary,
 * using this file's own canonicalize_graph/NautyBuffers (kept local rather
 * than shared -- see stats_common.h's header comment for why) plus the
 * shared complement_graph/cmp_int_asc. */
static bool track_stats_is_self_complementary(const graph *g, int n, int edges,
                                               int omega, int alpha, const int *degs) {
    if (!(n % 4 == 0 || (n - 1) % 4 == 0)) return false;
    if (edges != n * (n - 1) / 4) return false;
    if (omega != alpha) return false;

    int sorted[MAX_VERTICES];
    memcpy(sorted, degs, (size_t)n * sizeof(int));
    qsort(sorted, n, sizeof(int), cmp_int_asc);
    for (int i = 0; i < n; i++)
        if (sorted[i] + sorted[n - 1 - i] != n - 1) return false;

    graph comp_buf[MAX_VERTICES * M];
    graph canon_g[MAX_VERTICES * M];
    graph canon_c[MAX_VERTICES * M];
    complement_graph(g, comp_buf, n);
    NautyBuffers *nb = create_nauty_buffers(n);
    canonicalize_graph((graph *)g, n, canon_g, nb);
    canonicalize_graph(comp_buf, n, canon_c, nb);
    free_nauty_buffers(nb);
    return memcmp(canon_g, canon_c, (size_t)n * M * sizeof(graph)) == 0;
}

/* Records one completion's tuple into the global per-size tables. Only the
 * table insert itself is under the lock -- caller has already done all the
 * expensive computation (clique search, self-comp check) with no shared
 * state. */
static void track_stats_record(int n, int omega, int alpha, int mindeg, int maxdeg,
                                int edges, bool self_comp) {
    #pragma omp critical(stats_insert)
    {
        if (!g_quint_hist[n]) g_quint_hist[n] = calloc(STATS_HASH_BUCKETS, sizeof(QuintEntry *));
        quint_hist_add(g_quint_hist[n], omega, alpha, mindeg, maxdeg, edges, 1);
        g_omega_hist[n][omega]++;
        if (self_comp) {
            if (!g_selfcomp_quad_hist[n])
                g_selfcomp_quad_hist[n] = calloc(STATS_HASH_BUCKETS, sizeof(QuadEntry *));
            quad_hist_add(g_selfcomp_quad_hist[n], omega, alpha, mindeg, maxdeg, 1);
        }
    }
}

/* Thread-safe g6 encoding for n <= 62 vertices.
   Writes into buf (caller must provide >= n*(n-1)/12 + 4 bytes).
   Returns pointer to buf. */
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

/* Read a g6 line into a freshly allocated graph; sets *n_out. Caller frees. */
static graph *g6_to_graph(const char *s, int *n_out) {
    graph *g = calloc(MAX_VERTICES * M, sizeof(graph));
    int n = graphsize((char *)s);
    if (n <= 0 || n > MAX_VERTICES) { free(g); return NULL; }
    stringtograph((char *)s, g, M);
    *n_out = n;
    return g;
}

/* ============================================================
 * Canonical parent check
 * (Taken directly from erdos_82_distributed.c)
 * Y is canonical child (n_Y vertices), X is canonical parent (n_X vertices).
 * Returns 1 if deleting vertex 0 from canonical(Y) gives canonical(X).
 * ============================================================ */
static int is_canonical_parent(graph *Y, int n_Y, graph *X, int n_X,
                                NautyBuffers *buffers) {
    int n_parent = n_Y - 1;
    graph parent_from_super[n_parent * M];
    graph canon_parent_from_super[n_parent * M];
    for (int u = 1; u < n_Y; u++)
        parent_from_super[u - 1] = Y[u] << 1;
    canonicalize_graph(parent_from_super, n_parent, canon_parent_from_super, buffers);
    return memcmp(canon_parent_from_super, X, n_X * M * sizeof(setword)) == 0;
}

static int compare_canon_entries(const void *a, const void *b) {
    const CanonEntry *ca = (const CanonEntry *)a;
    const CanonEntry *cb = (const CanonEntry *)b;
    return memcmp(ca->canon, cb->canon, tls_canon_n * M * sizeof(set));
}

/* ============================================================
 * AllowedSet helpers
 * ============================================================ */

static AllowedSet *create_allowed_set(uint64_t capacity) {
    AllowedSet *s = malloc(sizeof(AllowedSet));
    s->allowed = capacity ? malloc(capacity * sizeof(uint32_t)) : NULL;
    s->count = 0; s->capacity = capacity;
    return s;
}
static void free_allowed_set(AllowedSet *s) {
    if (s) { free(s->allowed); free(s); }
}
static AllowedSet *double_capacity(AllowedSet *s) {
    uint64_t nc = s->count * 2 + 1;
    if (nc > s->capacity) {
        s->allowed = realloc(s->allowed, nc * sizeof(uint32_t));
        s->capacity = nc;
    }
    return s;
}
static AllowedSet *create_full_allowed_set(int n) {
    uint64_t count = 1ULL << n;
    AllowedSet *s = create_allowed_set(count);
    for (int i = 0; i < (int)count; i++) s->allowed[i] = i;
    s->count = (int)count;
    return s;
}
static AllowedSet *create_complement_allowed(AllowedSet *a, int n) {
    uint32_t mask = (1U << n) - 1;
    AllowedSet *c = create_allowed_set(a->count);
    for (int i = 0; i < a->count; i++)
        c->allowed[i] = (~a->allowed[i]) & mask;
    c->count = a->count;
    return c;
}

/* ============================================================
 * GraphList helpers
 * ============================================================ */

static GraphList *create_graph_list(int n, int cap) {
    GraphList *l = malloc(sizeof(GraphList));
    l->canonical_graphs = cap ? malloc(cap * sizeof(graph *)) : NULL;
    l->original_graphs  = cap ? malloc(cap * sizeof(graph *)) : NULL;
    l->n = n; l->count = 0; l->capacity = cap;
    return l;
}
static void free_graph_list(GraphList *l) {
    if (!l) return;
    for (int i = 0; i < l->count; i++) {
        free(l->canonical_graphs[i]);
        free(l->original_graphs[i]);
    }
    free(l->canonical_graphs);
    free(l->original_graphs);
    free(l);
}
static void add_to_graph_list(GraphList *l, graph *canon, graph *orig) {
    if (l->count >= l->capacity) {
        l->capacity = l->capacity * 2 + 1;
        l->canonical_graphs = realloc(l->canonical_graphs, l->capacity * sizeof(graph *));
        l->original_graphs  = realloc(l->original_graphs,  l->capacity * sizeof(graph *));
    }
    size_t gsz = l->n * M;
    l->canonical_graphs[l->count] = malloc(gsz * sizeof(set));
    l->original_graphs [l->count] = malloc(gsz * sizeof(set));
    memcpy(l->canonical_graphs[l->count], canon, gsz * sizeof(set));
    memcpy(l->original_graphs [l->count], orig,  gsz * sizeof(set));
    l->count++;
}

/* ============================================================
 * SIMD forbidden-pattern structures
 * ============================================================ */

static ForbiddenPatternsSIMD *convert_to_simd_format(ForbiddenPattern *pats, int count) {
    ForbiddenPatternsSIMD *s = malloc(sizeof(ForbiddenPatternsSIMD));
    s->count = count;
    s->padded_count = ((count + VECTOR_WIDTH - 1) / VECTOR_WIDTH) * VECTOR_WIDTH;
    posix_memalign((void **)&s->connect_array,     ALIGNMENT, s->padded_count * sizeof(uint32_t));
    posix_memalign((void **)&s->not_connect_array, ALIGNMENT, s->padded_count * sizeof(uint32_t));
    for (int i = 0; i < count; i++) {
        s->connect_array[i]     = pats[i].must_connect;
        s->not_connect_array[i] = pats[i].must_not_connect;
    }
    for (int i = count; i < s->padded_count; i++) {
        s->connect_array[i]     = ~0U;
        s->not_connect_array[i] = 0U;
    }
    return s;
}
static void free_simd_patterns(ForbiddenPatternsSIMD *s) {
    if (s) { free(s->connect_array); free(s->not_connect_array); free(s); }
}

static inline bool is_config_forbidden_simd(uint32_t subset, ForbiddenPatternsSIMD *pats) {
#if defined(USE_AVX512)
    __m512i sv = _mm512_set1_epi32(subset);
    for (int i = 0; i < pats->padded_count; i += 16) {
        __m512i c  = _mm512_load_si512((const __m512i *)(pats->connect_array + i));
        __m512i nc = _mm512_load_si512((const __m512i *)(pats->not_connect_array + i));
        __mmask16 m1 = _mm512_cmpeq_epi32_mask(_mm512_and_si512(sv, c), c);
        __mmask16 m2 = _mm512_cmpeq_epi32_mask(_mm512_and_si512(sv, nc), _mm512_setzero_si512());
        if (m1 & m2) return true;
    }
#elif defined(USE_AVX2)
    __m256i sv = _mm256_set1_epi32(subset);
    for (int i = 0; i < pats->padded_count; i += 8) {
        __m256i c  = _mm256_load_si256((const __m256i *)(pats->connect_array + i));
        __m256i nc = _mm256_load_si256((const __m256i *)(pats->not_connect_array + i));
        __m256i m1 = _mm256_cmpeq_epi32(_mm256_and_si256(sv, c), c);
        __m256i m2 = _mm256_cmpeq_epi32(_mm256_and_si256(sv, nc), _mm256_setzero_si256());
        if (!_mm256_testz_si256(_mm256_and_si256(m1, m2), _mm256_set1_epi32(-1))) return true;
    }
#elif defined(USE_SSE42)
    __m128i sv = _mm_set1_epi32(subset);
    for (int i = 0; i < pats->padded_count; i += 4) {
        __m128i c  = _mm_load_si128((const __m128i *)(pats->connect_array + i));
        __m128i nc = _mm_load_si128((const __m128i *)(pats->not_connect_array + i));
        __m128i m1 = _mm_cmpeq_epi32(_mm_and_si128(sv, c), c);
        __m128i m2 = _mm_cmpeq_epi32(_mm_and_si128(sv, nc), _mm_setzero_si128());
        if (!_mm_testz_si128(_mm_and_si128(m1, m2), _mm_set1_epi32(-1))) return true;
    }
#else
    for (int i = 0; i < pats->count; i++) {
        if ((subset & pats->connect_array[i]) == pats->connect_array[i] &&
            (subset & pats->not_connect_array[i]) == 0)
            return true;
    }
#endif
    return false;
}

/* ============================================================
 * Forbidden-pattern generation (verbatim from erdos_82_distributed.c)
 * ============================================================ */

#define GOSPER_NEXT(subset) \
    do { \
        uint32_t _c = (subset) & -(int64_t)(subset); \
        uint32_t _r = (subset) + _c; \
        (subset) = ((((_r) ^ (subset)) >> 2) >> __builtin_ctzl(_c)) | (_r); \
    } while(0)

#define PROCESS_KERNEL(K) \
    uint32_t _temp = subset; \
    int _v[K]; setword _nm = 0; \
    for (int _i = 0; _i < K; _i++) { \
        _v[_i] = __builtin_ctzl(_temp); _nm |= bit[_v[_i]]; _temp &= _temp - 1; } \
    int _d[K], _mn = 999, _mx = -1; \
    for (int _i = 0; _i < K; _i++) { \
        _d[_i] = __builtin_popcountl(parent[_v[_i]] & _nm); \
        if (_d[_i] < _mn) _mn = _d[_i]; if (_d[_i] > _mx) _mx = _d[_i]; } \
    if (_mx - _mn <= 1) { \
        int _valid = 0; ForbiddenPattern _pat = {0, 0}; \
        bool _pok = true; \
        if ((K & 1) == 0 && (_mx & 1) == 1 && _mx != _mn) _pok = false; \
        if (_pok) { \
            if (_mx == _mn) { \
                _valid = 1; \
                if (_mx == 0) _pat.must_not_connect = subset; \
                else if (K == _mx + 1) _pat.must_connect = subset; \
                else _valid = 0; \
            } else { \
                int _cnt = 0; for (int _i = 0; _i < K; _i++) if (_d[_i] == _mn) _cnt++; \
                if (_cnt == _mx) { \
                    _valid = 1; \
                    for (int _i = 0; _i < K; _i++) { \
                        if (_d[_i] == _mn) _pat.must_connect |= (1ULL << _v[_i]); \
                        else _pat.must_not_connect |= (1ULL << _v[_i]); } } } } \
        if (_valid && *pattern_count < MAX_PATTERNS) \
            patterns[(*pattern_count)++] = _pat; }

/* --- solve_k* and solve_new_k* (k=4 is hand-coded; k=5..16 use macros) --- */

static void solve_k4(graph *parent, int n, ForbiddenPattern *patterns, int *pc) {
    uint32_t subset = 15, limit = 1U << n;
    while (subset < limit) {
        uint32_t t = subset;
        int v0=__builtin_ctz(t); t&=t-1; int v1=__builtin_ctz(t); t&=t-1;
        int v2=__builtin_ctz(t); t&=t-1; int v3=__builtin_ctz(t);
        setword nm = bit[v0]|bit[v1]|bit[v2]|bit[v3];
        int d0=__builtin_popcountl(parent[v0]&nm), d1=__builtin_popcountl(parent[v1]&nm);
        int d2=__builtin_popcountl(parent[v2]&nm), d3=__builtin_popcountl(parent[v3]&nm);
        int mn=d0<d1?d0:d1; mn=mn<d2?mn:d2; mn=mn<d3?mn:d3;
        int mx=d0>d1?d0:d1; mx=mx>d2?mx:d2; mx=mx>d3?mx:d3;
        int cnt1=(d0==1)+(d1==1)+(d2==1)+(d3==1);
        if ((mx==0)||(mn==3&&mx==3)||(mn==1&&mx==2&&cnt1==2)) {
            uint32_t mc = (mn==3&&mx==3?subset:0)
                | (mn==1&&mx==2&&cnt1==2 ? (((d0==1)?1U<<v0:0)|((d1==1)?1U<<v1:0)
                                           |((d2==1)?1U<<v2:0)|((d3==1)?1U<<v3:0)) : 0);
            uint32_t mnc = (mx==0?subset:0)|(mn==1&&mx==2&&cnt1==2?subset^mc:0);
            if (*pc < MAX_PATTERNS) { patterns[*pc].must_connect=mc; patterns[(*pc)++].must_not_connect=mnc; }
        }
        uint32_t c=subset&-(int32_t)subset, r=subset+c; subset=(((r^subset)>>2)/c)|r;
    }
}
#define MAKE_SOLVE_K(K) \
static void solve_k##K(graph *parent,int n,ForbiddenPattern *patterns,int *pattern_count){ \
    uint32_t subset=(1ULL<<K)-1,limit=(1ULL<<n); \
    while(subset<limit){PROCESS_KERNEL(K);GOSPER_NEXT(subset);} }
MAKE_SOLVE_K(5) MAKE_SOLVE_K(6) MAKE_SOLVE_K(7) MAKE_SOLVE_K(8)
MAKE_SOLVE_K(9) MAKE_SOLVE_K(10) MAKE_SOLVE_K(11) MAKE_SOLVE_K(12)
MAKE_SOLVE_K(13) MAKE_SOLVE_K(14) MAKE_SOLVE_K(15) MAKE_SOLVE_K(16)
static void solve_k_generic(graph *parent,int n,int k,ForbiddenPattern *patterns,int *pattern_count){
    uint32_t subset=(1ULL<<k)-1,limit=(1ULL<<n);
    while(subset<limit){PROCESS_KERNEL(k);GOSPER_NEXT(subset);}
}

static void find_forbidden_patterns_for_size(graph *parent, int n, int k,
                                             ForbiddenPattern *patterns, int *pattern_count) {
    switch (k) {
        case 4: solve_k4(parent,n,patterns,pattern_count); break;
        case 5: solve_k5(parent,n,patterns,pattern_count); break;
        case 6: solve_k6(parent,n,patterns,pattern_count); break;
        case 7: solve_k7(parent,n,patterns,pattern_count); break;
        case 8: solve_k8(parent,n,patterns,pattern_count); break;
        case 9: solve_k9(parent,n,patterns,pattern_count); break;
        case 10: solve_k10(parent,n,patterns,pattern_count); break;
        case 11: solve_k11(parent,n,patterns,pattern_count); break;
        case 12: solve_k12(parent,n,patterns,pattern_count); break;
        case 13: solve_k13(parent,n,patterns,pattern_count); break;
        case 14: solve_k14(parent,n,patterns,pattern_count); break;
        case 15: solve_k15(parent,n,patterns,pattern_count); break;
        case 16: solve_k16(parent,n,patterns,pattern_count); break;
        default: solve_k_generic(parent,n,k,patterns,pattern_count); break;
    }
}

static void solve_new_k4(graph *parent, int n, ForbiddenPattern *patterns, int *pc) {
    uint32_t fixed=1U<<(n-1), limit=fixed, ss=7;
    while (ss < limit) {
        uint32_t subset = ss | fixed;
        uint32_t t=subset;
        int v0=__builtin_ctz(t); t&=t-1; int v1=__builtin_ctz(t); t&=t-1;
        int v2=__builtin_ctz(t); t&=t-1; int v3=__builtin_ctz(t);
        setword nm=bit[v0]|bit[v1]|bit[v2]|bit[v3];
        int d0=__builtin_popcountl(parent[v0]&nm), d1=__builtin_popcountl(parent[v1]&nm);
        int d2=__builtin_popcountl(parent[v2]&nm), d3=__builtin_popcountl(parent[v3]&nm);
        int mn=d0<d1?d0:d1; mn=mn<d2?mn:d2; mn=mn<d3?mn:d3;
        int mx=d0>d1?d0:d1; mx=mx>d2?mx:d2; mx=mx>d3?mx:d3;
        int cnt1=(d0==1)+(d1==1)+(d2==1)+(d3==1);
        if ((mx==0)||(mn==3&&mx==3)||(mn==1&&mx==2&&cnt1==2)) {
            uint32_t mc = (mn==3&&mx==3?subset:0)
                | (mn==1&&mx==2&&cnt1==2 ? (((d0==mn)?1U<<v0:0)|((d1==mn)?1U<<v1:0)
                                           |((d2==mn)?1U<<v2:0)|((d3==mn)?1U<<v3:0)) : 0);
            uint32_t mnc = (mx==0?subset:0)|(mn==1&&mx==2&&cnt1==2?subset^mc:0);
            if (*pc < MAX_PATTERNS) { patterns[*pc].must_connect=mc; patterns[(*pc)++].must_not_connect=mnc; }
        }
        uint32_t c=ss&-(int32_t)ss, r=ss+c; ss=(((r^ss)>>2)/c)|r;
    }
}
#define MAKE_SOLVE_NEW_K(K) \
static void solve_new_k##K(graph *parent,int n,ForbiddenPattern *patterns,int *pattern_count){ \
    uint32_t fixed=1U<<(n-1),limit=fixed,ss=(1ULL<<(K-1))-1; \
    while(ss<limit){uint32_t subset=ss|fixed;PROCESS_KERNEL(K);GOSPER_NEXT(ss);} }
MAKE_SOLVE_NEW_K(5) MAKE_SOLVE_NEW_K(6) MAKE_SOLVE_NEW_K(7) MAKE_SOLVE_NEW_K(8)
MAKE_SOLVE_NEW_K(9) MAKE_SOLVE_NEW_K(10) MAKE_SOLVE_NEW_K(11) MAKE_SOLVE_NEW_K(12)
MAKE_SOLVE_NEW_K(13) MAKE_SOLVE_NEW_K(14) MAKE_SOLVE_NEW_K(15) MAKE_SOLVE_NEW_K(16)
static void solve_new_k_generic(graph *parent,int n,int k,ForbiddenPattern *patterns,int *pattern_count){
    uint32_t fixed=1U<<(n-1),limit=fixed,ss=(1ULL<<(k-1))-1;
    while(ss<limit){uint32_t subset=ss|fixed;PROCESS_KERNEL(k);GOSPER_NEXT(ss);}
}

static void find_new_forbidden_patterns_for_size(graph *parent, int n, int k,
                                                  ForbiddenPattern *patterns, int *pattern_count) {
    *pattern_count = 0;
    switch (k) {
        case 4: solve_new_k4(parent,n,patterns,pattern_count); break;
        case 5: solve_new_k5(parent,n,patterns,pattern_count); break;
        case 6: solve_new_k6(parent,n,patterns,pattern_count); break;
        case 7: solve_new_k7(parent,n,patterns,pattern_count); break;
        case 8: solve_new_k8(parent,n,patterns,pattern_count); break;
        case 9: solve_new_k9(parent,n,patterns,pattern_count); break;
        case 10: solve_new_k10(parent,n,patterns,pattern_count); break;
        case 11: solve_new_k11(parent,n,patterns,pattern_count); break;
        case 12: solve_new_k12(parent,n,patterns,pattern_count); break;
        case 13: solve_new_k13(parent,n,patterns,pattern_count); break;
        case 14: solve_new_k14(parent,n,patterns,pattern_count); break;
        case 15: solve_new_k15(parent,n,patterns,pattern_count); break;
        case 16: solve_new_k16(parent,n,patterns,pattern_count); break;
        default: solve_new_k_generic(parent,n,k,patterns,pattern_count); break;
    }
}

/* Return true iff graph `parent` (n vertices) has any k-vertex induced
 * subgraph that is regular.  Uses Gosper's hack to enumerate k-subsets and
 * bitmask-popcount to test regularity; returns on the first match. */
static bool any_regular_subset_of_size(graph *parent, int n, int k) {
    if (k < 2 || k > n) return false;
    uint32_t subset = (1U << k) - 1;
    uint32_t limit  = (1U << n);
    while (subset < limit) {
        uint32_t temp = subset;
        int v[64];
        setword nm = 0;
        for (int i = 0; i < k; i++) {
            v[i] = __builtin_ctzl(temp);
            nm |= bit[v[i]];
            temp &= temp - 1;
        }
        int d0 = __builtin_popcountl(parent[v[0]] & nm);
        bool regular = true;
        for (int i = 1; i < k; i++) {
            if (__builtin_popcountl(parent[v[i]] & nm) != d0) {
                regular = false;
                break;
            }
        }
        if (regular) return true;
        uint32_t c = subset & -(int32_t)subset;
        uint32_t r = subset + c;
        subset = (((r ^ subset) >> 2) / c) | r;
    }
    return false;
}

/* ============================================================
 * find_allowed_patterns — build initial allowed set for graph of n vertices
 * ============================================================ */

static void find_allowed_patterns(graph *parent, int n, int k, AllowedSet *allowed,
                                   int max_pattern_size) {
    if (n + 1 < k) { allowed->count = 1 << n; return; }

    ForbiddenPattern *all_pats = malloc(MAX_PATTERNS * sizeof(ForbiddenPattern));
    int mps = max_pattern_size;

    if (k <= mps) {
        int total = 0;
        find_forbidden_patterns_for_size(parent, k - 1, k - 1, all_pats, &total);
        if (total > 0) {
            ForbiddenPatternsSIMD *simd = convert_to_simd_format(all_pats, total);
            int wi = 0;
            for (int i = 0; i < allowed->count; i++)
                if (!is_config_forbidden_simd(allowed->allowed[i], simd))
                    allowed->allowed[wi++] = allowed->allowed[i];
            allowed->count = wi;
            free_simd_patterns(simd);
	    if (allowed->count == 0) {
    		free(all_pats);
		return;
	    }

        }
    }

    for (int vertex = k + 1; vertex <= n + 1; vertex++) {
        int count = allowed->count;
        double_capacity(allowed);
        uint32_t new_bit = 1U << (vertex - 2);
        for (int i = 0; i < count; i++)
            allowed->allowed[count + i] = allowed->allowed[i] | new_bit;
        allowed->count = count * 2;

        int total = 0;
        for (int sz = k - 1; sz <= min_int(mps - 1, vertex - 1); sz++) {
            int nc = 0;
            find_new_forbidden_patterns_for_size(parent, vertex - 1, sz,
                                                 all_pats + total, &nc);
            total += nc;
        }
        if (total > 0) {
            ForbiddenPatternsSIMD *simd = convert_to_simd_format(all_pats, total);
            int wi = 0;
            for (int i = 0; i < allowed->count; i++)
                if (!is_config_forbidden_simd(allowed->allowed[i], simd))
                    allowed->allowed[wi++] = allowed->allowed[i];
            allowed->count = wi;
            free_simd_patterns(simd);
	    if (allowed->count == 0) break;
        }
    }
    free(all_pats);
}

/* ============================================================
 * filter_candidates_by_new_forbidden_patterns
 * ============================================================ */

static void filter_candidates_by_new_forbidden_patterns(
        graph *parent_original, int n, int k,
        uint32_t *candidates, int *candidate_count,
        DepthStats *stats, int max_pattern_size) {
    ForbiddenPattern *pats = malloc(MAX_PATTERNS * sizeof(ForbiddenPattern));
    int mps = max_pattern_size;

    int child_n = n + 1;
    for (int sz = k - 1; sz <= min_int(mps - 1, n); sz++) {
        int count = 0;
        struct timespec _ta, _tb;
        clock_gettime(CLOCK_MONOTONIC, &_ta);
        find_new_forbidden_patterns_for_size(parent_original, n, sz, pats, &count);
        clock_gettime(CLOCK_MONOTONIC, &_tb);
        double _dt = (_tb.tv_sec - _ta.tv_sec) + (_tb.tv_nsec - _ta.tv_nsec) * 1e-9;
        #pragma omp atomic
        g_pattern_time_by_n[child_n] += _dt;

        if (count == 0) continue;
        ForbiddenPatternsSIMD *simd = convert_to_simd_format(pats, count);
        int wi = 0;
        clock_gettime(CLOCK_MONOTONIC, &_ta);
        for (int i = 0; i < *candidate_count; i++)
            if (!is_config_forbidden_simd(candidates[i], simd))
                candidates[wi++] = candidates[i];
        clock_gettime(CLOCK_MONOTONIC, &_tb);
        _dt = (_tb.tv_sec - _ta.tv_sec) + (_tb.tv_nsec - _ta.tv_nsec) * 1e-9;
        #pragma omp atomic
        g_filter_time_by_n[child_n] += _dt;

        *candidate_count = wi;
        free_simd_patterns(simd);
	if (*candidate_count == 0) break;
    }
    free(pats);
}

/* ============================================================
 * generate_children_with_allowed
 * Returns all valid canonical (n+1)-vertex children of parent where
 * parent_canon is the canonical parent.  Also outputs child_allowed_out.
 * ============================================================ */

/* --forbid FILE.g6 (2026-10-02): extra forbidden INDUCED subgraphs (each of 2..6 vertices),
 * on top of K_omega / I_alpha / regular. Freeness is hereditary, so dropping a candidate
 * mask that completes an induced copy through the new vertex is consistent with the
 * allowed-set inheritance and with canonical augmentation (every parent of an F-free
 * graph is F-free). Lookup tables: g_forbid_iso[s][code] = 1 iff the labelled graph on s
 * vertices with edge-bit code `code` (pair order (0,1),(0,2),(1,2),(0,3),...) is
 * isomorphic to some forbidden graph of order s. NOTE: input seeds are not checked. */
/* --max-deg D / --max-nondeg E (2026-10-02): hard caps on every vertex's degree / non-degree,
 * replacing the Tk-derived max_d_neigh / max_d_non_neigh, and ALSO applied to existing vertices
 * (a candidate may not raise an existing vertex past a cap). The class is hereditary, so this is
 * sound for canonical augmentation -- but only for output orders where the caps are valid
 * (e.g. kappa: ge6_5_6 witnesses of order >= 20 have degree <= 14, non-degree <= 15). */
static int g_cap_override = 0;
static unsigned char *g_forbid_iso[7];
static int g_forbid_any = 0;
static long g_forbid_rejected = 0;
static inline int forbid_code(const int *v, int s, const graph *adj) {
    int code = 0, bitpos = 0;
    for (int j = 1; j < s; j++) for (int i = 0; i < j; i++) {
        if (ISELEMENT(GRAPHROW(adj, v[i], M), v[j])) code |= 1 << bitpos;
        bitpos++;
    }
    return code;
}
static void forbid_add_graph(const char *g6) {
    int s = g6[0] - 63;
    if (s < 2 || s > 6) { fprintf(stderr, "--forbid: graphs must have 2..6 vertices\n"); exit(1); }
    int A[6][6] = {{0}}, bp = 0;
    for (int j = 1; j < s; j++) for (int i = 0; i < j; i++) {
        if (((g6[1 + bp / 6] - 63) >> (5 - bp % 6)) & 1) A[i][j] = A[j][i] = 1;
        bp++;
    }
    if (!g_forbid_iso[s]) g_forbid_iso[s] = calloc(1u << (s * (s - 1) / 2), 1);
    int perm[6]; for (int i = 0; i < s; i++) perm[i] = i;
    for (;;) {                                   /* every relabelling of F */
        int code = 0, b = 0;
        for (int j = 1; j < s; j++) for (int i = 0; i < j; i++) { if (A[perm[i]][perm[j]]) code |= 1 << b; b++; }
        g_forbid_iso[s][code] = 1;
        int i = s - 2; while (i >= 0 && perm[i] > perm[i + 1]) i--;
        if (i < 0) break;
        int j = s - 1; while (perm[j] < perm[i]) j--;
        int t = perm[i]; perm[i] = perm[j]; perm[j] = t;
        for (int a = i + 1, c = s - 1; a < c; a++, c--) { t = perm[a]; perm[a] = perm[c]; perm[c] = t; }
    }
    g_forbid_any = 1;
}
/* does new vertex (adjacent to `mask` over parent vertices 0..n-1) complete a forbidden graph? */
static bool forbid_hit(uint32_t mask, const graph *parent, int n) {
    graph g[MAX_VERTICES * M];
    memcpy(g, parent, (size_t)n * M * sizeof(graph));
    EMPTYSET(GRAPHROW(g, n, M), M);
    for (int v = 0; v < n; v++) if (mask >> v & 1) { ADDELEMENT(GRAPHROW(g, v, M), n); ADDELEMENT(GRAPHROW(g, n, M), v); }
    for (int s = 2; s <= 6; s++) {
        if (!g_forbid_iso[s] || s - 1 > n) continue;
        int idx[6]; for (int i = 0; i < s - 1; i++) idx[i] = i;
        for (;;) {
            int v[6]; for (int i = 0; i < s - 1; i++) v[i] = idx[i]; v[s - 1] = n;
            if (g_forbid_iso[s][forbid_code(v, s, g)]) return true;
            int i = s - 2; while (i >= 0 && idx[i] == n - (s - 1) + i) i--;
            if (i < 0) break;
            idx[i]++; for (int j = i + 1; j < s - 1; j++) idx[j] = idx[j - 1] + 1;
        }
    }
    for (int v = 0; v < n; v++) DELELEMENT(GRAPHROW(g, v, M), n);
    return false;
}


/* ============================================================
 * --depth0 / --prune-depth0 / --kappa-min / --kappa-prune-from (2026-10-04)
 *
 * For every generated graph G (a (omega,alpha) witness), also compute its depth-0 masks for the
 * target (omega, alpha+1) in the B role: masks m over V(G) such that G + u + v (u ~ v, u isolated
 * from G, N(v) = m) is clean, K_omega-free and I_(alpha+1)-free. Since G is clean, K_omega-free and
 * I_alpha-free, these are exactly the masks m with
 *   (a) no forbidden regular induced subgraph through v in G + v_m  (the generator's own patterns),
 *   (b) no K_(omega-1) inside m                                     (the generator's own K test),
 *   (c) no induced matching of g_d0_match edges outside m (u, v and such a matching would be a
 *       1-regular set of the smallest even forbidden size; with k = 6 that is an induced 2K2),
 * and nothing else: an independent or edgeless regular set through u would need an I_alpha in G
 * (requires alpha <= k-1, checked), and a clique through u is {u,v}. The generator itself also
 * requires "no I_(alpha-1) outside m", which (a)-(c) do not, so the depth-0 masks are kept in a
 * second chain of allowed sets, built exactly like the generator's: D(G) is obtained from D(parent)
 * by extending each mask with/without G's last vertex, applying (b) and (c), and filtering by the
 * regular patterns through G's last vertex.
 * Pruning is sound because both properties are inherited by induced subgraphs (every canonical
 * parent is one): "has a depth-0 mask" directly, and "kappa >= t" through P_t ("occurs as the
 * non-neighbourhood of a vertex of degree >= t in some witness", hereditary, and implies kappa >= t).
 * ============================================================ */
static int g_d0 = 0, g_d0_prune = 0, g_kappa_min = 0, g_kappa_prune_from = 0;
/* --window-prune D1,D2,... (2026-10-17, the direct-B certificate): a graph B_k of size k (>= --window-prune-from) is the
 * B side (non-neighbourhood of a vertex v of degree d) of a target graph of order N = --window-order whose every vertex has
 * at most L - 1 neighbours and L - 1 non-neighbours (L = --window-L, default 20 = T_ge(5,6)). Then A + v + B_k (order
 * d + k + 1) has every degree in [k + d + 1 - L, L - 1], and the d vertices of A give d pairwise-compatible depth-0 rows of
 * B_k: the window test d : k+d+1-L : L-1 (window_core.h, with mu caps and the colouring / demand bounds; --window-triple
 * adds the triple-level check, --window-quad the quadruple check and --window-struct the K_s / I_t structure test, each
 * implying --window-triple; --window-struct-root-fast the same with window_core.h's faster search (pool_filter --struct-root-fast);
 * --window-struct-root the structure test on all candidate rows before the search (pool_filter
 * --struct-root); tests/test_extend_window_quad.sh, tests/test_extend_window_struct_root.sh). Case d applies while k <= N - 1 - d (B has order N - 1 - d). A graph for which every
 * applicable case is PRUNE is dropped (neither written nor extended): it is an induced subgraph of no such B. UNKNOWN
 * (node limit --window-node-limit, default 1e5) keeps it. Needs --kappa-min / --kappa-min-at (the test runs where kappa
 * is computed, on its rows and pair table). Hereditary: deleting a vertex lowers degrees by at most one and the window
 * by one. Test: tests/test_extend_window_prune.sh.
 * --window-hi H (2026-11-02, N = 18 minimum degree 2-5 with maximum degree <= 10): the window's upper degree bound is
 * min(L - 1, H) instead of L - 1 (every vertex of the target has at most H neighbours; deleting vertices keeps that).
 * With --window-order 18, L = 18 - d and case d, the window at order k is d : k + 2d - 17 : min(17 - d, H) -- the
 * parent route's d : d - (m - k) : 10 for B of order m = 17 - d (a negative LO only means column minimum 0).
 * Test: tests/test_extend_window_hi.sh. */
static int g_wp_hi = 0;
/* --window-lo LO (2026-11-23, E12 (d): an order-25 eq6_5_6 H of minimum degree k >= 6 has degrees in [k, 19], which no L
 * expresses -- L = 25 - k would also cap degrees at 24 - k < 19, unsound): every vertex of the target has at least LO
 * neighbours, so the window's final lower bound is max(N - L, LO), at order n: max(n + d + 1 - L, n + d + 1 + LO - N) (each
 * of the N - 1 - d - n missing B vertices adds at most one). Refused with --window-extremal, --window-nested and the case
 * tables (their soundness arguments / table headers know only L and hi). Test: tests/test_extend_window_lo.sh. */
static int g_wp_lo = 0;
/* --window-extremal (2026-11-15, Fable T2 runs/fable_extremal_20261114_232302/single_pass_spec.txt B1): v is an extremal vertex
 * (maximum degree D over W and its complement, oriented so deg v = D), so every degree of W lies in [N-1-D, D] and an induced B_k
 * of B = non-N(v) with A + v + B_k has every degree in [k, D]: case d tests the window d : n : d (lo = n, hi = d) instead of the
 * global d : n+d+1-L : L-1. No nesting holds in this family, so it refuses --window-nested (and --window-L / --window-hi, which
 * it replaces); several cases need --window-all-cases (a PASS must not leave a later case untested at its end order); a
 * --kappa-min-at threshold above the smallest case applicable at that order is refused (kappa < t refutes only cases d >= t).
 * A case whose upper bound is below d is refused in every mode (B1 guard 2): v itself has degree d > hi, so such a window is
 * trivially refuted and proves nothing. g_wp_L_set: --window-L given explicitly. */
static int g_wp_ext = 0, g_wp_L_set = 0;
static int g_wp_d[8], g_wp_nd = 0, g_wp_from = 0, g_wp_N = 0, g_wp_L = 20, g_wp_triple = 0, g_wp_quad = 0, g_wp_struct = 0, g_wp_sroot = 0, g_wp_srfast = 0; static long g_wp_nl = 100000;
static long g_wp_tested[MAX_VERTICES + 1], g_wp_pruned[MAX_VERTICES + 1], g_wp_unknown[MAX_VERTICES + 1];
/* --window-log FILE [--window-log-every K] (2026-10-17, certificate record): for every window-tested graph whose canonical
 * graph6 hashes to 0 mod K (K = 1: all), a line "<size> <g6> kappa=<k> cases=<d>:<v>,... decision=<kept|pruned>" with v = P
 * (PASS), R (PRUNE), U (UNKNOWN, node limit), K (refuted by kappa < d), - (not applicable: size > N - 1 - d).
 * scripts/verify_window_log.sh recomputes the cases independently with pool_filter.
 * --window-log-compact (2026-10-24): the line is "<size> <g6> <k> <d><v><d><v>... <p|k|a>" (about half the bytes; the
 * file is not graph6, so name it .wlog / .log), and a window refutation R is split by the stage that decided it: B (empty
 * column range), C (capacity pre-filter), S (root structure check, --window-struct-root), R (search), E (search at the
 * end-check node limit). scripts/window_log_expand.sh gives the long form; the verifier, the post-pass and
 * --window-case-table read both. Test: tests/test_window_log_compact.sh. */
static FILE *g_wp_log = NULL; static long g_wp_log_every = 1;
/* --window-log @out (2026-10-17, fleet runs): each record goes into the main output as "<1000 + k> <g6> kappa=..." so that
 * worker.py relays it with the graphs and coord.py's per-size split files order k's records as size_<1000 + k>.g6
 * ("<g6> kappa=..." lines); scripts/window_log_from_output.sh turns either form back into the log format. */
static int g_wp_log_inline = 0;
static __thread char g_wp_res[8]; static __thread int g_wp_did;
/* Per-case refutations passed down (2026-10-17, TODO plan G). A case d refuted for a graph (window PRUNE, kappa < d) is
 * refuted for every graph containing it as an induced subgraph (the window test is hereditary), so:
 * - every graph carries the set of cases refuted for it or for an ancestor (g_wp_dead[order], thread-local: each seed's
 *   subtree runs on one thread, depth first); a child starts from its parent's set, skips those cases (code D) and is
 *   dropped without any test when every applicable case is in it;
 * - --window-case-table FILE: a --window-log file of order-k graphs (all cases tested: --window-all-cases), loaded into
 *   a hash table keyed by the canonical form computed here (so the table may come from another host); an input graph of
 *   order k + 1 starts from the union of the cases refuted for its k + 1 one-vertex deletions (a lookup miss refutes
 *   nothing and is counted). An input graph whose every applicable case is refuted is dropped;
 * - --window-case-table-save FILE writes the loaded table as a binary snapshot (and exits); --window-case-table-bin FILE
 *   maps such a snapshot read-only instead of loading a text table (no parsing or canonicalising per run; 2026-10-22);
 *   a snapshot passed to --window-case-table is recognised by its header and mapped too (fleet runs: --case-table T.bin);
 * - --window-seeds: the input graphs themselves are window-tested (the cases left), logged and dropped when every
 *   applicable case is refuted; --window-all-cases: no early stop after a PASS (for building a table).
 * Never more pruning than the hereditary property gives: UNKNOWN refutes nothing. verify_window_log.sh checks a D case
 * by finding a one-vertex deletion whose logged (or table) line refutes it. */
static int g_wp_seeds = 0, g_wp_all = 0, g_wt_order = 0;
/* Case-table family guard (2026-11-17, Fable T29-combo spec S5b): a table's refutations hold only under the window family it was
 * made in. Global family (L, hi): d : k+d+1-L : min(L-1, hi); extremal: d : k : d. A refutation transfers from a table window to the
 * run's window only when the run's window lies inside the table's (looser -> tighter): a global table with L_t >= L and
 * min(L_t-1, hi_t) >= min(L-1, hi) in a global run, or any global table in an extremal run (d : k : d lies inside every global
 * window with d <= hi_t); an extremal table only in an extremal run. The family comes from a WTBIN02 snapshot header or from
 * --window-case-table-family L=<L>[,hi=<H>] | extremal (text tables and WTBIN01 snapshots carry none); a run with a case table
 * whose family is unknown, or not transferable, is refused. g_wt_*: from the header; g_wtf_*: from the option (ext -1 = unset). */
static int g_wt_L = 0, g_wt_hi = 0, g_wt_ext = -1, g_wtf_L = 0, g_wtf_hi = 0, g_wtf_ext = -1;
static uint64_t *g_wt_key = NULL; static uint32_t *g_wt_ref = NULL; static long g_wt_cap = 0, g_wt_n = 0;
static long g_wt_hits = 0, g_wt_miss = 0, g_wp_seed_drop_tab = 0, g_wp_seed_tested = 0, g_wp_seed_pruned = 0;
static long g_wp_dead_drop[MAX_VERTICES + 1], g_wp_dead_skip[MAX_VERTICES + 1];
/* --window-nested (2026-10-17, plan G): at the same order k, refuted(d) => refuted(d') for d < d' (a set of d' rows passing
 * d':k+d'+1-L:L-1, minus any d' - d rows, passes d:k+d+1-L:L-1 -- each degree drops by at most d' - d -- and keeps every
 * other condition of the test, which are necessary conditions on a row multiset), so a graph is pruned exactly when the
 * smallest case is refuted. Then the smallest case is tested at every order; a larger case d only at its final order
 * N - 1 - d (end check) and only when the smallest is not refuted there; otherwise it is logged I (implied by the
 * smallest case's refutation on the same line) or n (not needed below its final order; the graph is kept anyway).
 * End checks (always counted): a graph at the final order N - 1 - d of case d with d not refuted is an open case-d
 * candidate -- the certificate needs none (g_wp_end_open). */
static int g_wp_nested = 0, g_wp_qmin = 0;
/* --window-end-node-limit X: the node limit for a case's test at its final order (the end check), so that a low general
 * --window-node-limit leaves fewer end checks UNKNOWN (open). 0 = the general limit. */
static long g_wp_end_nl = 0;
/* --window-row-order degree (2026-10-18): each graph's depth-0 rows sorted by their value with the vertices renumbered in
 * ascending degree order (ties by index) before kappa / the window test -- search order only (every verdict a full search
 * reaches is the same; UNKNOWNs resolve far more often: on 16 hard order-12 end checks 12 decided at 1e6 vs 0). Row lists
 * are matched parent -> child by value, so the order is free. */
static int g_wp_roworder = 0;
/* --window-end-deletions (2026-10-18): an end check left UNKNOWN (case d at its final order N - 1 - d) is retried on the
 * graph's one-vertex deletions: case d refuted for one of them (window d : k-1+d-19 : 19, at --window-end-node-limit) is
 * refuted for the graph (hereditary), logged D; the deletion's own record is written with decision=aux, so the verifier
 * confirms the D through it. A PASS is never retried -- a choice, not a theorem: a real graph restricts to every
 * deletion, but a passing set of rows need not (two rows differing only in the deleted column merge, and their joint use
 * can exceed the merged row's twin limit; the deletion's window also has order N - 1 bounds), so a deletion can be
 * refuted after a PASS; scripts/postpass_deletions.sh tests the deletions of open end checks, PASS ones included
 * (2026-10-25). */
static int g_wp_end_dels = 0; static long g_wp_enddel_nl = 0;   /* --window-end-deletion-node-limit X: the deepening's start (0: 1e5) */
static long g_wp_enddel_tried = 0, g_wp_enddel_closed = 0;
static __thread int g_wp_force_q = -1;   /* the deletion test: only this case */
static __thread long g_wp_force_nl = 0;   /* ... at this node limit */
static long g_wp_end_reached[32], g_wp_end_open[32];
static __thread uint32_t g_wp_dead[MAX_VERTICES + 2], g_wp_in, g_wp_out;
static int g_d0_nomasks = 0;   /* --no-masks: write "nmasks=K" instead of the mask list (lists are cheap to regenerate) */
/* per-size thresholds (--kappa-min T, --kappa-min-at "13:6,14:5,15:4"): g_kmin_out[n] = threshold for
 * writing a size-n graph (0 = write regardless); g_kmin_prune[n] = smallest threshold of any size m >= n
 * that is written -- a size-n graph with kappa below it has no written descendant (P_t hereditary). */
static int g_kmin_out[MAX_VERTICES + 1], g_kmin_prune[MAX_VERTICES + 1];
/* --kappa-cap C / --kappa-cap-at S:C,... (2026-10-14): g_kcap[n] > 0 stops kappa's clique search at weight C for
 * size-n graphs (kappa_core.h KC_CAP): exact below C, else written as the lower bound "kappa=K+" (K >= C). Must be
 * >= that size's write and prune thresholds (checked), so the run's output is unchanged; later uses of the pools need
 * cap >= their own thresholds too. g_kappa_capped[n] counts the capped graphs. */
static int g_kcap[MAX_VERTICES + 1], g_kcap_any;
static long g_kappa_capped[MAX_VERTICES + 1];
static int g_d0_match = 2;              /* induced-matching size for (c) */
static int g_d0_omega, g_d0_alpha_t, g_d0_k, g_d0_maxreg;
static int g_kc_no_bulk, g_kc_check;   /* --no-bulk-compat, --check-compat (kappa_core.h pair table) */
static int g_kc_gpu;                   /* --gpu (KC_GPU builds): the bulk pair table on CUDA devices (kappa_gpu.cu) */
static long g_gpu_fallbacks;
static long g_d0_count[MAX_VERTICES + 1], g_d0_survive[MAX_VERTICES + 1];
static long g_kappa_hist[MAX_VERTICES + 1][64], g_kappa_limit_hits[MAX_VERTICES + 1];
static double g_d0_time = 0, g_kappa_time = 0;

static inline void graph_to_adj32(const graph *g, int n, uint32_t *a) {
    for (int v = 0; v < n; v++) {
        uint32_t r = 0;
        for (int w = 0; w < n; w++) if (ISELEMENT(GRAPHROW(g, v, M), w)) r |= 1u << w;
        a[v] = r;
    }
}
/* does W contain an induced matching with `m` edges? */
static bool has_induced_matching(uint32_t W, const uint32_t *a, int m) {
    if (m == 0) return true;
    for (uint32_t x = W; x; x &= x - 1) {
        int p = __builtin_ctz(x);
        for (uint32_t y = a[p] & W & ~((2u << p) - 1); y; y &= y - 1) {   /* edges p-q with q > p */
            int q = __builtin_ctz(y);
            uint32_t R = W & ~(a[p] | a[q] | (1u << p) | (1u << q)) & ~((2u << p) - 1);
            if (has_induced_matching(R, a, m - 1)) return true;
        }
    }
    return false;
}
static void filter_candidates_by_new_forbidden_patterns(graph *, int, int, uint32_t *, int *, DepthStats *, int);
/* a clique of `need` vertices inside cand (bitmask adjacency) */
static bool d0_has_K(uint32_t cand, const uint32_t *a, int need) {
    if (need <= 0) return true;
    if (__builtin_popcount(cand) < need) return false;
    for (uint32_t x = cand; x; x &= x - 1) {
        int v = __builtin_ctz(x); cand &= ~(1u << v);
        if (d0_has_K(cand & a[v], a, need - 1)) return true;
        if (__builtin_popcount(cand) < need) return false;
    }
    return false;
}
static int g_d0_check = 0;   /* --check-d0: the incremental (b)/(c) tests against the full ones on every candidate (exit 3) */
/* D(G) from D(parent of G): masks over V(G) (n vertices). parent_d0 holds masks over the first n-1.
 * from_d0 (2026-10-15): parent_d0 is the parent's own depth-0 set (every mask passed (b) and (c) in the parent), so (b) and
 * (c) are tested only through the new vertex v = n-1: without v the mask is the parent's (no K_(omega-1) inside it, by
 * the parent), and with v a clique through v needs a K_(omega-2) in mask & N(v); with v the outside is part of the parent's
 * (no induced matching), and without v a new matching must use v (v's partner q outside the mask and adjacent to v, the
 * rest outside the closed neighbourhoods of v and q). Same masks as the full tests. */
static AllowedSet *d0_compute(graph *G, int n, const AllowedSet *parent_d0, int k, int mps, int from_d0) {
    struct timespec t0, t1; clock_gettime(CLOCK_MONOTONIC, &t0);
    uint32_t a[MAX_VERTICES]; graph_to_adj32(G, n, a);
    uint32_t full = (n >= 32) ? 0xffffffffu : ((1u << n) - 1), newbit = 1u << (n - 1);
    uint32_t *cand = malloc(sizeof(uint32_t) * (2 * (size_t)parent_d0->count + 1));
    int c = 0, inc = from_d0 && g_d0_match >= 1, vn = n - 1;
    for (int i = 0; i < parent_d0->count; i++)
        for (int e = 0; e < 2; e++) {
            uint32_t pm = parent_d0->allowed[i], m = pm | (e ? newbit : 0);
            int bad;
            if (inc) {
                if (e) bad = d0_has_K(pm & a[vn], a, g_d0_omega - 2);
                else {
                    uint32_t W = ~m & full; bad = 0;
                    for (uint32_t y = W & a[vn]; y && !bad; y &= y - 1) {
                        int q = __builtin_ctz(y);
                        uint32_t R = W & ~(a[vn] | a[q] | newbit | (1u << q));
                        if (has_induced_matching(R, a, g_d0_match - 1)) bad = 1;
                    }
                }
                if (g_d0_check) {
                    int full_bad = has_K(m, G, g_d0_omega - 1) || has_induced_matching(~m & full, a, g_d0_match);
                    if (full_bad != bad) { fprintf(stderr, "extend_range_k_i: incremental depth-0 test differs (mask %x, size %d)\n", m, n); exit(3); }
                }
            } else bad = has_K(m, G, g_d0_omega - 1) || has_induced_matching(~m & full, a, g_d0_match);
            if (bad) continue;
            cand[c++] = m;
        }
    DepthStats dummy = {0};
    if (c) filter_candidates_by_new_forbidden_patterns(G, n, k, cand, &c, &dummy, mps);
    AllowedSet *r = create_allowed_set(c > 0 ? c : 1);
    if (c) memcpy(r->allowed, cand, sizeof(uint32_t) * c);
    r->count = c; free(cand);
    clock_gettime(CLOCK_MONOTONIC, &t1);
    double dt = (t1.tv_sec - t0.tv_sec) + (t1.tv_nsec - t0.tv_nsec) * 1e-9;
    #pragma omp atomic
    g_d0_time += dt;
    return r;
}
static int kinc_cmp64(const void *a, const void *b) { uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b; return x < y ? -1 : x > y; }
/* --kappa-incremental-from L (2026-10-15): graphs of size >= L keep their kappa pair table (per row pair, which edge
 * choices are caught) and row weights on a per-size stack while their children are generated. A child whose parent has
 * a table (1) is first bounded by its parent: its rows restrict to parent rows S, so kappa(child) <= the parent's
 * weighted clique on S (rows from one parent row are that row's twins, at most its mu); if that is below every
 * threshold that keeps the child (written or extended), the child is dropped without its own table ("prefiltered");
 * (2) otherwise its table starts from the parent's bits and adds only the pattern entries through the new vertex
 * (kappa_core.h KC_INIT_BAD / KC_ENTRY_MUST). Graphs of size L build their table in full. Same graphs written; the STATS
 * kappa histogram counts only the graphs whose kappa was computed, plus "STATS n kappa_prefiltered".
 * --check-incremental: every incremental table is also built in full and compared (exit 3 on a difference). */
static int g_kinc_from = 0, g_kinc_check = 0, g_kc_colclique = 0;
typedef struct { const AllowedSet *key; int n; uint8_t *bad; int *wt; uint32_t *srt; int *sidx; } KTbl;
static __thread KTbl g_kt[MAX_VERTICES + 2];
static long g_kinc_pref[MAX_VERTICES + 1], g_kinc_incr[MAX_VERTICES + 1], g_kinc_full[MAX_VERTICES + 1];
static int kinc_cmp(const void *a, const void *b) { uint32_t x = *(const uint32_t *)a, y = *(const uint32_t *)b; return x < y ? -1 : x > y; }
static void kt_clear(KTbl *t) { free(t->bad); free(t->wt); free(t->srt); free(t->sidx); memset(t, 0, sizeof *t); }
/* parent row index of each child row (the child's mask without its last vertex); NULL if one is missing */
static int *kinc_pidx(KTbl *P, const AllowedSet *child, int cn) {
    if (!P->srt) {   /* rows of the parent, sorted, with their indices */
        int n = P->n; P->srt = malloc(sizeof(uint32_t) * (n + 1)); P->sidx = malloc(sizeof(int) * (n + 1));
        uint64_t *tmp = malloc(sizeof(uint64_t) * (n + 1));
        for (int i = 0; i < n; i++) tmp[i] = ((uint64_t)P->key->allowed[i] << 32) | (uint32_t)i;
        qsort(tmp, n, sizeof(uint64_t), kinc_cmp64);
        for (int i = 0; i < n; i++) { P->srt[i] = (uint32_t)(tmp[i] >> 32); P->sidx[i] = (int)(uint32_t)tmp[i]; }
        free(tmp);
    }
    uint32_t low = (cn - 1 >= 32) ? 0xffffffffu : ((1u << (cn - 1)) - 1);
    int *pidx = malloc(sizeof(int) * (child->count + 1));
    for (int i = 0; i < child->count; i++) {
        uint32_t m = child->allowed[i] & low; int lo = 0, hi = P->n - 1, at = -1;
        while (lo <= hi) { int mid = (lo + hi) / 2; if (P->srt[mid] == m) { at = mid; break; } if (P->srt[mid] < m) lo = mid + 1; else hi = mid - 1; }
        if (at < 0) { free(pidx); return NULL; }
        pidx[i] = P->sidx[at];
    }
    return pidx;
}
/* exact weighted clique of the parent's compatible rows restricted to S, decided against need (node-limited) */
static __thread long kinc_nodes; static __thread int kinc_best;
static void kinc_clique(const KTbl *P, const int *w, const int *cand, int nc, int size, int need) {
    if (size > kinc_best) kinc_best = size;
    if (kinc_best >= need || ++kinc_nodes > 2000000) return;
    int rem = 0; for (int i = 0; i < nc; i++) rem += w[cand[i]];
    int *nx = malloc(sizeof(int) * (nc + 1));
    for (int i = 0; i < nc; i++) {
        if (size + rem < need || size + rem <= kinc_best) break;
        int c = cand[i], nn = 0;
        for (int j = i + 1; j < nc; j++) if (P->bad[(long)c * P->n + cand[j]] != 3) nx[nn++] = cand[j];
        kinc_clique(P, w, nx, nn, size + w[c], need);
        if (kinc_best >= need || kinc_nodes > 2000000) break;
        rem -= w[c];
    }
    free(nx);
}
/* 2026-11-14 twin-cap guard (Fable prune review A1; plans/ge66_degrees.md "twincap"): after kappa() (kappa_core.h), a
 * threshold d is decided by "kv < d" only if d <= MUCAP or no row weight reached the cap (maxmu < MUCAP): a capped weight
 * is a lower bound on the twin count, so kv is then a lower bound on kappa. Counters: refutations / drops not made. */
static long g_twincap_kinc_skip = 0, g_twincap_k_skip = 0, g_twincap_kmin_skip = 0;
static int g_kmucap = 14;   /* --kappa-mu-cap C: the twin weight cap kappa uses (MUCAP); 14 in every production run */
static __thread int g_kmu_last = 0, g_kcap_last = 14;   /* maxmu and MUCAP of the last d0_kappa on this thread */
#ifdef TWINCAP_GUARD_OFF   /* mutant for tests/test_extend_twincap_guard.sh only: the code before the guard */
static int kappa_mu_exact(int d) { (void)d; return 1; }
static int kappa_mu_cap_n(int n) { (void)n; return 1 << 20; }
static int kappa_mu_exact_n(int d, int mu, int n) { (void)d; (void)mu; (void)n; return 1; }
#else
static int kappa_mu_exact(int d) { return d <= g_kcap_last || g_kmu_last < g_kcap_last; }
static int kappa_mu_cap_n(int n) { int cap = g_kmucap; if (n + 1 + cap > 31) cap = 31 - n - 1; return cap; }   /* = mu_of's */
static int kappa_mu_exact_n(int d, int mu, int n) { int cap = kappa_mu_cap_n(n); return d <= cap || mu < cap; }
#endif
/* 1 if the parent bound proves kappa(child) < need. kappa counts rows in pairs: the child rows (p, 0) and (p, 1) of one
 * parent row p can both appear, each up to its own twin count (<= mu(p)), when p is self-compatible -- so p weighs mu(p)
 * times the number of its child rows (1 if p is not self-compatible: then (p, 0) and (p, 1) are incompatible). This is
 * >= kappa(child), so the graphs written are the same as without the bound. (Weight mu(p) alone would be a valid bound on
 * the real number of vertices -- twins of p in the parent -- but can fall below kappa(child), dropping graphs kappa keeps.) */
/* 2026-11-14 twin-cap guard (Fable prune review A1): the parent's row weights are twin counts capped at the parent's
 * MUCAP (14, lowered by mu_of to 31 - pn - 1 for a parent of order pn), so a weight at that cap is only a lower bound and
 * the bound proves nothing for need > cap: then no drop here (the exact kappa, itself guarded, decides). */
static int kinc_prefilter(const KTbl *P, const int *pidx, int nrows, int need, int pn) {
    int cap = kappa_mu_cap_n(pn);
    if (need > cap) for (int i = 0; i < P->n; i++) if (P->wt[i] >= cap) {
        for (int j = 0; j < nrows; j++) if (pidx[j] == i) {
            #pragma omp atomic
            g_twincap_kinc_skip++;
            return 0; }
    }
    int *cnt = calloc(P->n + 1, sizeof(int)), *w = malloc(sizeof(int) * (P->n + 1)), *cand = malloc(sizeof(int) * (P->n + 1)), nc = 0;
    for (int i = 0; i < nrows; i++) cnt[pidx[i]]++;
    for (int i = 0; i < P->n; i++) if (cnt[i]) { w[i] = P->wt[i] > 1 ? P->wt[i] * cnt[i] : 1; cand[nc++] = i; }
    kinc_best = 0; kinc_nodes = 0; kinc_clique(P, w, cand, nc, 0, need);
    int below = kinc_nodes <= 2000000 && kinc_best < need;
    free(cnt); free(w); free(cand); return below;
}
static void d0_table(int n, const KTbl *P, const int *pidx, uint8_t **keep_bad);
/* the pair table and row weights of G without kappa (a size >= --kappa-incremental-from where kappa is not computed) */
static void d0_table_only(graph *G, int n, const AllowedSet *d0, const KTbl *P, const int *pidx, uint8_t **keep_bad, int **keep_wt) {
    struct timespec t0, t1; clock_gettime(CLOCK_MONOTONIC, &t0);
    nb = n; graph_to_adj32(G, n, Bg); mk = d0->allowed; nm = d0->count;
    OMEGA = g_d0_omega; ALPHA = g_d0_alpha_t; MINREG = g_d0_k; KMAXREG = g_d0_maxreg;
    MUCAP = g_kmucap; NODE_LIMIT = KAPPA_NL; KC_CAP = g_kcap[n]; FASTCOMPAT = 1; CHECKCOMPAT = g_kc_check; BULKCOMPAT = 1; GPUCOMPAT = 0;
    long id_n = (long)nm * nm; pl = malloc(id_n ? id_n : 1); memset(pl, 0xFF, id_n ? id_n : 1); built = 0;
    *keep_bad = NULL; if (keep_wt) *keep_wt = NULL;
    if (nm) {
        d0_table(n, P, pidx, keep_bad);
        if (keep_wt) { int *w = malloc(sizeof(int) * nm);
            for (int i = 0; i < nm; i++) { w[i] = 1; if (compat(i, i)) { w[i] = mu_of(mk[i]); if (w[i] < 2) w[i] = 2; } }
            *keep_wt = w; }
    }
    free(pl); pl = NULL; mk = NULL;
    clock_gettime(CLOCK_MONOTONIC, &t1);
    double dt = (t1.tv_sec - t0.tv_sec) + (t1.tv_nsec - t0.tv_nsec) * 1e-9;
    #pragma omp atomic
    g_kappa_time += dt;
}
/* kappa of G (B role) from its depth-0 masks, via kappa_core.h; *limited set if the clique search
 * hit its node limit (the value is then a lower bound). */
/* the pair table of G (B role) into pl, via kappa_core.h: from the parent's table P (pidx: parent row of each row) if
 * given, else in full; keep_bad receives the caught bits if set. --check-incremental also builds it in full and
 * compares. (Globals nb/Bg/mk/nm/pl set by the caller.) */
static void d0_table(int n, const KTbl *P, const int *pidx, uint8_t **keep_bad) {
    built = 0;
    if (P && g_kinc_check) {
        uint8_t *full = NULL; KC_KEEP_BAD = &full; KC_INIT_BAD = NULL; KC_ENTRY_MUST = 0;
        fill_pairs_bulk(); built = 0;
        uint8_t *inc = NULL; KC_KEEP_BAD = &inc; KC_INIT_BAD = P->bad; KC_PIDX = pidx; KC_PN = P->n; KC_ENTRY_MUST = 1u << (n - 1);
        fill_pairs_bulk();
        if (memcmp(full, inc, (size_t)nm * nm)) { fprintf(stderr, "extend_range_k_i: incremental pair table differs from the full one (size %d)\n", n); exit(3); }
        free(full); if (keep_bad) *keep_bad = inc; else free(inc);
    } else {
        KC_KEEP_BAD = keep_bad;
        if (P) { KC_INIT_BAD = P->bad; KC_PIDX = pidx; KC_PN = P->n; KC_ENTRY_MUST = 1u << (n - 1); }
        fill_pairs_bulk();
    }
    KC_KEEP_BAD = NULL; KC_INIT_BAD = NULL; KC_PIDX = NULL; KC_PN = 0; KC_ENTRY_MUST = 0;
}
/* refuted case letters: D, K, I, and the window test's R -- with --window-log-compact split by stage: B (empty column range),
 * C (capacity pre-filter), S (root structure check), R (search), E (search at the end-check node limit) */
#define WP_REFUTED(c) ((c) == 'D' || (c) == 'K' || (c) == 'R' || (c) == 'I' || (c) == 'B' || (c) == 'C' || (c) == 'S' || (c) == 'E')
static int g_wp_compact = 0;   /* --window-log-compact: stage letters and the compact line format */
/* one window case: D (refuted above), K (kappa < d), else the window test: R / P / U. Needs wc_begin / NODE_LIMIT set. */
static char wp_test_case(int q, int n, int kv, int capped) {
    int d = g_wp_d[q];
    if (g_wp_in >> d & 1) {
        #pragma omp atomic
        g_wp_dead_skip[n]++;
        return 'D'; }
    /* 2026-11-14 twin-cap guard (Fable prune review A1; plans/ge66_degrees.md "twincap"): kappa weighs a self-compatible
     * row by its twin count capped at MUCAP, so with some weight at the cap (maxmu >= MUCAP, maxmu of the kappa() just run)
     * kv is only a lower bound and "kv < d" proves nothing for d > MUCAP -- then the window test decides instead. */
    if (!capped && kv < d) {
        if (kappa_mu_exact(d)) return 'K';                             /* fewer than d pairwise-compatible rows */
        #pragma omp atomic
        g_twincap_k_skip++;
    }
    int endc = g_wp_end_nl && n == g_wp_N - 1 - d;
    long nl = NODE_LIMIT; if (endc) NODE_LIMIT = g_wp_end_nl;   /* end check */
    int hi = g_wp_L - 1; if (g_wp_hi > 0 && g_wp_hi < hi) hi = g_wp_hi;   /* --window-hi */
    int lo = n + d + 1 - g_wp_L;
    if (g_wp_lo > 0 && n + d + 1 + g_wp_lo - g_wp_N > lo) lo = n + d + 1 + g_wp_lo - g_wp_N;   /* --window-lo */
    if (g_wp_ext) { lo = n; hi = d; }   /* --window-extremal (2026-11-15): case d's own window d : n : d (= per-case L = d + 1) */
    int r = wc_window(d, lo, hi, 1);
    NODE_LIMIT = nl;
    if (r == 0 && g_wp_compact) return wc_stage == 'R' && endc ? 'E' : wc_stage;
    return r == 1 ? 'P' : r == 0 ? 'R' : 'U';
}
static int d0_kappa(graph *G, int n, const AllowedSet *d0, int *limited, int *capped, int *selfok, int *maxmu_out,
                    const KTbl *P, const int *pidx, uint8_t **keep_bad, int **keep_wt, int *wprune) {
    struct timespec t0, t1; clock_gettime(CLOCK_MONOTONIC, &t0);
    nb = n; graph_to_adj32(G, n, Bg);
    mk = d0->allowed; nm = d0->count;
    OMEGA = g_d0_omega; ALPHA = g_d0_alpha_t; MINREG = g_d0_k; KMAXREG = g_d0_maxreg;
    MUCAP = g_kmucap; NODE_LIMIT = KAPPA_NL; KC_CAP = g_kcap[n]; FASTCOMPAT = 1; CHECKCOMPAT = g_kc_check; BULKCOMPAT = !g_kc_no_bulk;
    KC_COLCLIQUE = g_kc_colclique;
    GPUCOMPAT = g_kc_gpu; long fb0 = gpu_fallbacks;
    long id_n = (long)nm * nm; pl = malloc(id_n ? id_n : 1); memset(pl, 0xFF, id_n ? id_n : 1); built = 0;
    int so = 0, kv = 0; maxmu = 1;
    if (nm && (BULKCOMPAT || P || keep_bad)) d0_table(n, P, pidx, keep_bad);   /* the whole pair table at once (2026-10-11) */
    if (gpu_fallbacks != fb0) {
        #pragma omp atomic
        g_gpu_fallbacks++;
    }
    KC_KEEP_WT = keep_wt;
    if (nm) kv = kappa(&so);
    g_kmu_last = nm ? maxmu : 0; g_kcap_last = MUCAP;   /* twin-cap guard: this graph's values (wp_test_case) */
    KC_KEEP_WT = NULL;
    *limited = nm && nodes > NODE_LIMIT;
    *capped = nm && KC_CAP && kv >= KC_CAP;
    *selfok = so; *maxmu_out = nm ? maxmu : 0;
    if (wprune) *wprune = 0;
    /* --window-prune: every applicable case d. Since 2026-11-17 also when the kappa search hit its node limit (*limited): the rows and
     * the pair table are complete, so the window test is exact; only K is off (kv is then a lower bound, as when capped). Before,
     * such a graph got no test and no record (kept, extended, unrecorded: T30 / T29 per-quarter V1 found 2 seeds and 7 order-12
     * children per quarter). */
    if (wprune && g_wp_nd && n >= g_wp_from && nm) {
        long nl0 = NODE_LIMIT; int app = 0, pr = 0, unk = 0;
        int kunsure = *capped || *limited;   /* kv only a lower bound: "kappa < d" proves nothing (wp_test_case's K off) */
        MUWIN = 1; CLIQUEB = 1; DEMANDB = 1; TRIW = TRIPROP = g_wp_triple; QUADW = g_wp_quad; STRUCTT = g_wp_struct; STRUCTROOT = g_wp_sroot; SRFAST = g_wp_srfast; PREFILTER = 1; EAMIN = 0; EAMAX = 1 << 20;
        int tmax = 0; for (int q = 0; q < g_wp_nd; q++) if (g_wp_d[q] > tmax) tmax = g_wp_d[q];
        wc_begin(tmax);
        if (g_wp_triple) {   /* the pair table's caught bits for the triple check */
            if (keep_bad && *keep_bad) { wc_pairbad = malloc((size_t)nm * nm); memcpy(wc_pairbad, *keep_bad, (size_t)nm * nm); }
            else { built = 0; KC_KEEP_BAD = &wc_pairbad; fill_pairs_bulk(); KC_KEEP_BAD = NULL; }
        }
        NODE_LIMIT = g_wp_nl;
        g_wp_did = 1; g_wp_out = 0; for (int q = 0; q < 8; q++) g_wp_res[q] = '-';
        if (g_wp_force_q >= 0) {   /* --window-end-deletions: only the forced case, at the end-check node limit */
            for (int q = 0; q < g_wp_nd; q++) if (n <= g_wp_N - 1 - g_wp_d[q]) g_wp_res[q] = '.';
            if (g_wp_force_nl) NODE_LIMIT = g_wp_force_nl;
            char c = wp_test_case(g_wp_force_q, n, kv, kunsure); g_wp_res[g_wp_force_q] = c;
            if (WP_REFUTED(c)) g_wp_out |= 1u << g_wp_d[g_wp_force_q];
            app = 1;   /* never pruned as a graph of the run: an auxiliary test */
        }
        else if (!g_wp_nested) for (int q = 0; q < g_wp_nd; q++) { int d = g_wp_d[q];
            if (n > g_wp_N - 1 - d) continue;                         /* B of order N - 1 - d is smaller than n */
            app++;
            char c = wp_test_case(q, n, kv, kunsure); g_wp_res[q] = c;
            if (WP_REFUTED(c)) { pr++; g_wp_out |= 1u << d; } else if (c == 'U') unk++;
            if (c == 'P' && !g_wp_all) { for (int q2 = q + 1; q2 < g_wp_nd; q2++) if (n <= g_wp_N - 1 - g_wp_d[q2]) g_wp_res[q2] = '.'; break; }   /* one case passes: keep (later cases not tested: '.') */
        }
        else {   /* --window-nested: the smallest case decides; larger cases only as end checks at their final order */
            int qm = g_wp_qmin;
            for (int q = 0; q < g_wp_nd; q++) if (n <= g_wp_N - 1 - g_wp_d[q]) app++;
            char cm = wp_test_case(qm, n, kv, kunsure); g_wp_res[qm] = cm;
            if (WP_REFUTED(cm)) {
                pr = app;
                for (int q = 0; q < g_wp_nd; q++) { int d = g_wp_d[q]; if (n > g_wp_N - 1 - d) continue;
                    g_wp_out |= 1u << d; if (q != qm) g_wp_res[q] = (g_wp_in >> d & 1) ? 'D' : 'I'; }
            } else {
                if (cm == 'U') unk++;
                for (int q = 0; q < g_wp_nd; q++) { int d = g_wp_d[q]; if (q == qm || n > g_wp_N - 1 - d) continue;
                    char c = (n == g_wp_N - 1 - d || (g_wp_in >> d & 1)) ? wp_test_case(q, n, kv, kunsure) : 'n';
                    g_wp_res[q] = c; if (WP_REFUTED(c)) { pr++; g_wp_out |= 1u << d; } }
            }
        }
        NODE_LIMIT = nl0; wc_end();
        #pragma omp atomic
        g_wp_tested[n]++;
#ifdef MUT_ANYCUT
        if (app && pr > 0) { *wprune = 1;          /* test mutant (tests/test_extend_extremal.sh): cut when ANY case is refuted */
#else
        if (app && pr == app) { *wprune = 1;
#endif
            #pragma omp atomic
            g_wp_pruned[n]++; }
        else if (unk) {
            #pragma omp atomic
            g_wp_unknown[n]++; }
    }
    free(pl); pl = NULL; mk = NULL;
    clock_gettime(CLOCK_MONOTONIC, &t1);
    double dt = (t1.tv_sec - t0.tv_sec) + (t1.tv_nsec - t0.tv_nsec) * 1e-9;
    #pragma omp atomic
    g_kappa_time += dt;
    return kv;
}

/* --window-log line for a graph of order n with canonical form cg (sampled by a hash of the canonical graph6) */
static void wp_log_line_dec(graph *cg, int n, int kv, int kcap, const char *dec);
static void wp_log_line(graph *cg, int n, int kv, int kcap, int pruned) { wp_log_line_dec(cg, n, kv, kcap, pruned ? "pruned" : "kept"); }
static void wp_log_line_dec(graph *cg, int n, int kv, int kcap, const char *dec) {
    char gb[128]; graph_to_g6(cg, n, gb); unsigned long h = 1469598103934665603UL;
    for (char *q = gb; *q; q++) h = (h ^ (unsigned char)*q) * 1099511628211UL;
    if (g_wp_log_every > 1 && h % (unsigned long)g_wp_log_every != 0) return;
    char cs[160], kb[16]; int pos = 0;
    for (int q = 0; q < g_wp_nd; q++) pos += snprintf(cs + pos, sizeof cs - pos, g_wp_compact ? "%d%c" : q ? ",%d:%c" : "%d:%c", g_wp_d[q], g_wp_res[q]);
    if (kv < 0) snprintf(kb, sizeof kb, "?"); else snprintf(kb, sizeof kb, "%d%s", kv, kcap ? "+" : "");
    #pragma omp critical(window_log)
    { if (g_wp_compact) fprintf(g_wp_log, "%d %s %s %s %c\n", n + (g_wp_log_inline ? 1000 : 0), gb, kb, cs, dec[0]);
      else fprintf(g_wp_log, "%d %s kappa=%s cases=%s decision=%s\n", n + (g_wp_log_inline ? 1000 : 0), gb, kb, cs, dec); }
}
/* certificate record for a graph dropped before the window code by its kappa: no depth-0 rows (kappa 0, kbound 0:
 * "kappa=0") or the incremental prefilter (kappa < kbound: "kappa=<kbound"). Each applicable case is D (inherited) or K
 * when kappa < d is proved (kbound <= d; 0 rows: always), else X (not refuted by this; the verifier flags a pruned X) */
static uint32_t wp_log_kappa_drop(graph *cg, int n, uint32_t din, int kbound, int norows) {
    if (!g_wp_nd || n < g_wp_from) return 0;
    int app = 0; uint32_t bits = 0;
    for (int q = 0; q < g_wp_nd; q++) { int d = g_wp_d[q]; g_wp_res[q] = '-';
        if (n > g_wp_N - 1 - d) continue;
        app++; g_wp_res[q] = (din >> d & 1) ? 'D' : (norows || kbound <= d) ? 'K' : 'X';
        if (g_wp_res[q] != 'X') bits |= 1u << d; }
    if (!app || !g_wp_log) return bits;
    char gb[128]; graph_to_g6(cg, n, gb); unsigned long h = 1469598103934665603UL;
    for (char *q = gb; *q; q++) h = (h ^ (unsigned char)*q) * 1099511628211UL;
    if (g_wp_log_every > 1 && h % (unsigned long)g_wp_log_every != 0) return bits;
    char cs[160], kb[16]; int pos = 0;
    for (int q = 0; q < g_wp_nd; q++) pos += snprintf(cs + pos, sizeof cs - pos, g_wp_compact ? "%d%c" : q ? ",%d:%c" : "%d:%c", g_wp_d[q], g_wp_res[q]);
    if (norows) snprintf(kb, sizeof kb, "0"); else snprintf(kb, sizeof kb, "<%d", kbound);
    #pragma omp critical(window_log)
    { if (g_wp_compact) fprintf(g_wp_log, "%d %s %s %s p\n", n + (g_wp_log_inline ? 1000 : 0), gb, kb, cs);
      else fprintf(g_wp_log, "%d %s kappa=%s cases=%s decision=pruned\n", n + (g_wp_log_inline ? 1000 : 0), gb, kb, cs); }
    return bits;
}
/* every case applicable at order n (n <= N - 1 - d, n >= --window-prune-from) is in dead (and at least one applies);
 * fills g_wp_res with D / - for the log */
static int wp_all_dead(int n, uint32_t dead) {
    if (!g_wp_nd || n < g_wp_from || !dead) return 0;
    int app = 0, dd = 0, dm = g_wp_d[g_wp_qmin], mdead = g_wp_nested && n <= g_wp_N - 1 - dm && (dead >> dm & 1);
    for (int q = 0; q < g_wp_nd; q++) { int d = g_wp_d[q]; g_wp_res[q] = '-';
        if (n > g_wp_N - 1 - d) continue;
        app++; if (dead >> d & 1) { dd++; g_wp_res[q] = 'D'; } else if (mdead) { dd++; g_wp_res[q] = 'I'; } }
    return app && dd == app;
}
/* the bits of every case applicable at order n (for a graph dropped because the smallest case is dead, --window-nested) */
static uint32_t wp_app_bits(int n) {
    uint32_t b = 0; for (int q = 0; q < g_wp_nd; q++) if (n <= g_wp_N - 1 - g_wp_d[q]) b |= 1u << g_wp_d[q];
    return b;
}
/* end checks: at the final order N - 1 - d of case d, count the graph and whether d is open (not refuted) */
static void wp_end_check(int n, uint32_t dead) {
    if (!g_wp_nd || n < g_wp_from) return;
    for (int q = 0; q < g_wp_nd; q++) { int d = g_wp_d[q]; if (n != g_wp_N - 1 - d) continue;
        #pragma omp atomic
        g_wp_end_reached[d]++;
        if (!(dead >> d & 1)) {
            #pragma omp atomic
            g_wp_end_open[d]++; } }
}
/* --window-case-table: canonical form (n <= 11) packed into 64 bits: n in bits 56-59, the upper triangle below */
static uint64_t wt_pack(graph *cg, int n) {
    uint64_t key = (uint64_t)n << 56; int b = 0;
    for (int i = 0; i < n; i++) for (int j = i + 1; j < n; j++, b++) if (ISELEMENT(GRAPHROW(cg, i, M), j)) key |= 1ULL << b;
    return key;
}
static long wt_slot(uint64_t key) {
    uint64_t h = key * 0x9E3779B97F4A7C15ULL; h ^= h >> 29;
    long i = (long)(h & (uint64_t)(g_wt_cap - 1));
    while (g_wt_key[i] && g_wt_key[i] != key) i = (i + 1) & (g_wt_cap - 1);
    return i;
}
/* --window-case-table-save FILE / --window-case-table-bin FILE (2026-10-22): the loaded table (the hash arrays exactly as
 * wt_load builds them) written once as a binary snapshot, and mapped read-only by later runs instead of parsing and
 * canonicalising the text table (~12 s and ~200 MB per process for the T <= 31 tables). Opt-in; the lookups are the
 * same, and processes on one host share the mapped pages. Header: magic "WTBIN01", order, graph count, capacity; then
 * cap uint64 keys and cap uint32 refuted-case masks (little-endian x86-64, the fleet's machines). */
struct wt_bin_hdr { char magic[8]; int32_t order, pad; int64_t n, cap; };
/* WTBIN02 (2026-11-17, S5b): the same with the window family it was made in (L, hi (0 = none), ext); written by every save. */
struct wt_bin_hdr2 { char magic[8]; int32_t order, L, hi, ext; int64_t n, cap; };
/* the loaded table's family: header if known, else --window-case-table-family; both given and different -> refused */
static int wt_family(int *L, int *hi, int *ext) {
    if (g_wt_ext >= 0 && g_wtf_ext >= 0 && (g_wt_ext != g_wtf_ext || g_wt_L != g_wtf_L || g_wt_hi != g_wtf_hi)) {
        fprintf(stderr, "--window-case-table-family: differs from the snapshot header (L=%d hi=%d ext=%d)\n", g_wt_L, g_wt_hi, g_wt_ext); exit(1); }
    if (g_wt_ext >= 0) { *L = g_wt_L; *hi = g_wt_hi; *ext = g_wt_ext; return 1; }
    if (g_wtf_ext >= 0) { *L = g_wtf_L; *hi = g_wtf_hi; *ext = g_wtf_ext; return 1; }
    return 0;
}
static void wt_save(const char *fn) {
    if (!g_wt_key) { fprintf(stderr, "--window-case-table-save needs --window-case-table\n"); exit(1); }
    int fL, fhi, fext;
    if (!wt_family(&fL, &fhi, &fext)) { fprintf(stderr, "--window-case-table-save: the table's window family is unknown -- give --window-case-table-family\n"); exit(1); }
    char tmp[4096]; snprintf(tmp, sizeof tmp, "%s.tmp%d", fn, (int)getpid());
    FILE *f = fopen(tmp, "wb"); if (!f) { perror(tmp); exit(1); }
    struct wt_bin_hdr2 h; memset(&h, 0, sizeof h); memcpy(h.magic, "WTBIN02", 8); h.order = g_wt_order; h.n = g_wt_n; h.cap = g_wt_cap;
    h.L = fL; h.hi = fhi; h.ext = fext;
    if (fwrite(&h, sizeof h, 1, f) != 1 || fwrite(g_wt_key, sizeof *g_wt_key, g_wt_cap, f) != (size_t)g_wt_cap ||
        fwrite(g_wt_ref, sizeof *g_wt_ref, g_wt_cap, f) != (size_t)g_wt_cap || fclose(f) != 0) {
        fprintf(stderr, "--window-case-table-save: write failed: %s\n", tmp); unlink(tmp); exit(1); }
    if (rename(tmp, fn) != 0) { perror(fn); unlink(tmp); exit(1); }
    fprintf(stderr, "--window-case-table-save: %ld graphs of order %d, %ld slots -> %s\n", g_wt_n, g_wt_order, g_wt_cap, fn);
}
static void wt_map(const char *fn) {
    if (g_wt_key) { fprintf(stderr, "--window-case-table-bin: only one case table (text or binary)\n"); exit(1); }
    int fd = open(fn, O_RDONLY); if (fd < 0) { perror(fn); exit(1); }
    struct stat st; if (fstat(fd, &st) != 0) { perror(fn); exit(1); }
    struct wt_bin_hdr2 h; memset(&h, 0, sizeof h); size_t hs = 0;   /* WTBIN01 (no family) or WTBIN02 */
    char mg[8] = {0};
    if (pread(fd, mg, 8, 0) == 8 && memcmp(mg, "WTBIN02", 8) == 0) hs = sizeof h;
    else if (memcmp(mg, "WTBIN01", 8) == 0) hs = sizeof(struct wt_bin_hdr);
    if (hs == sizeof h) { if (pread(fd, &h, sizeof h, 0) != (ssize_t)sizeof h) hs = 0; }
    else if (hs) { struct wt_bin_hdr h1; if (pread(fd, &h1, sizeof h1, 0) != (ssize_t)sizeof h1) hs = 0;
        else { memcpy(h.magic, h1.magic, 8); h.order = h1.order; h.n = h1.n; h.cap = h1.cap; h.ext = -1; } }
    if (!hs || st.st_size < (off_t)hs || h.cap < 1024 || (h.cap & (h.cap - 1)) || h.order < 1 || h.order > 11 ||
        st.st_size != (off_t)(hs + (size_t)h.cap * (sizeof *g_wt_key + sizeof *g_wt_ref))) {
        fprintf(stderr, "--window-case-table-bin: %s is not a case-table snapshot (or is truncated)\n", fn); exit(1); }
    char *p = mmap(NULL, st.st_size, PROT_READ, MAP_SHARED, fd, 0);
    if (p == MAP_FAILED) { perror("mmap"); exit(1); }
    close(fd);
    g_wt_key = (uint64_t *)(p + hs); g_wt_ref = (uint32_t *)(p + hs + (size_t)h.cap * sizeof *g_wt_key);
    g_wt_cap = h.cap; g_wt_n = h.n; g_wt_order = h.order;   /* read-only: lookups never write the table */
    if (hs == sizeof h) { g_wt_L = h.L; g_wt_hi = h.hi; g_wt_ext = h.ext ? 1 : 0; }
    fprintf(stderr, "--window-case-table: %ld graphs of order %d from %s (mapped", g_wt_n, g_wt_order, fn);
    if (g_wt_ext == 1) fprintf(stderr, "; family extremal)\n");
    else if (g_wt_ext == 0) fprintf(stderr, "; family L=%d hi=%d)\n", g_wt_L, g_wt_hi);
    else fprintf(stderr, "; WTBIN01, family not recorded)\n");
}
static void wt_load(const char *fn) {
    FILE *f = fopen(fn, "r"); if (!f) { perror(fn); exit(1); }
    char mg[8] = {0};                                      /* a snapshot given as the table: map it (2026-10-22) */
    if (fread(mg, 1, 8, f) == 8 && (memcmp(mg, "WTBIN01", 8) == 0 || memcmp(mg, "WTBIN02", 8) == 0)) { fclose(f); wt_map(fn); return; }
    rewind(f);
    long lines = 0; char line[4096];
    while (fgets(line, sizeof line, f)) if (line[0] > ' ') lines++;
    rewind(f);
    g_wt_cap = 1024; while (g_wt_cap < 2 * lines) g_wt_cap *= 2;
    g_wt_key = calloc(g_wt_cap, sizeof *g_wt_key); g_wt_ref = calloc(g_wt_cap, sizeof *g_wt_ref);
    if (!g_wt_key || !g_wt_ref) { fprintf(stderr, "--window-case-table: out of memory (%ld slots)\n", g_wt_cap); exit(1); }
    while (fgets(line, sizeof line, f)) {
        int k; char g6[128], cases[256], kb[32];
        if (line[0] <= ' ') continue;
        char *cp = strstr(line, " cases=");
        if (cp) { if (sscanf(line, "%d %127s", &k, g6) != 2 || sscanf(cp + 7, "%255s", cases) != 1) {
                fprintf(stderr, "--window-case-table: bad line: %s", line); exit(1); } }
        else {   /* compact line "<k> <g6> <kappa> <d><c><d><c>... <p|k|a>": rewrite the cases as "d:c,d:c,..." */
            char cc[256];
            if (sscanf(line, "%d %127s %31s %255s", &k, g6, kb, cc) != 4) { fprintf(stderr, "--window-case-table: bad line: %s", line); exit(1); }
            int o = 0; for (char *c = cc; *c && o < 240; ) { if (!isdigit((unsigned char)*c)) { fprintf(stderr, "--window-case-table: bad line: %s", line); exit(1); }
                int d = (int)strtol(c, &c, 10); if (!*c) { fprintf(stderr, "--window-case-table: bad line: %s", line); exit(1); }
                o += snprintf(cases + o, sizeof cases - o, o ? ",%d:%c" : "%d:%c", d, *c); c++; }
            cases[o] = 0; }
        if (k > 11 || (g_wt_order && k != g_wt_order)) { fprintf(stderr, "--window-case-table: graphs of one order <= 11 wanted (%d)\n", k); exit(1); }
        g_wt_order = k;
        uint32_t ref = 0;
        for (char *c = cases; *c; ) { int d = atoi(c); char *col = strchr(c, ':'); if (!col) break;
            char v = col[1]; if (WP_REFUTED(v) && d >= 0 && d < 32) ref |= 1u << d;
            c = strchr(col, ','); if (!c) break; c++; }
        int n; graph *g = g6_to_graph(g6, &n);
        if (!g || n != k) { fprintf(stderr, "--window-case-table: bad graph6 %s\n", g6); exit(1); }
        NautyBuffers *b = create_nauty_buffers(n); graph cg[MAX_VERTICES * M];
        canonicalize_graph(g, n, cg, b); free_nauty_buffers(b); free(g);
        long i = wt_slot(wt_pack(cg, n));
        if (!g_wt_key[i]) { g_wt_key[i] = wt_pack(cg, n); g_wt_n++; }
        g_wt_ref[i] |= ref;
    }
    fclose(f);
    fprintf(stderr, "--window-case-table: %ld graphs of order %d from %s\n", g_wt_n, g_wt_order, fn);
}
/* the cases refuted for some one-vertex deletion of g (order n = table order + 1) */
static uint32_t wt_deletions(graph *g, int n) {
    uint32_t dead = 0; NautyBuffers *b = create_nauty_buffers(n - 1);
    for (int v = 0; v < n; v++) {
        graph h[MAX_VERTICES * M], cg[MAX_VERTICES * M]; memset(h, 0, sizeof h);
        for (int i = 0, ii = 0; i < n; i++) { if (i == v) continue;
            for (int j = 0, jj = 0; j < n; j++) { if (j == v) continue; if (ISELEMENT(GRAPHROW(g, i, M), j)) ADDELEMENT(GRAPHROW(h, ii, M), jj); jj++; }
            ii++; }
        canonicalize_graph(h, n - 1, cg, b);
        long i = wt_slot(wt_pack(cg, n - 1));
        if (g_wt_key[i]) { dead |= g_wt_ref[i];
            #pragma omp atomic
            g_wt_hits++;
        } else {
            #pragma omp atomic
            g_wt_miss++;
        }
    }
    free_nauty_buffers(b);
    return dead;
}

/* --window-table-subgraphs [MAX] (2026-10-18): a graph of order n (table order t < n - 1, n <= MAX, default 14) ORs in the
 * refuted cases of all C(n, t) order-t induced subgraphs (case table lookups; canonical forms computed here) -- a case
 * refuted for an induced subgraph is refuted for the graph. Counted: lookups, hits that refute something, misses. */
static int g_wp_subgraphs = 0, g_wp_sub_max = 14;
static long g_wsub_graphs = 0, g_wsub_lookups = 0, g_wsub_miss = 0;
static uint32_t wt_subgraphs(graph *g, int n) {
    int t = g_wt_order; if (t < 1 || t >= n - 1) return 0;
    uint32_t dead = 0; NautyBuffers *b = create_nauty_buffers(t);
    int c[MAX_VERTICES]; for (int i = 0; i < t; i++) c[i] = i;   /* the kept vertices, a t-subset in lexicographic order */
    long look = 0, miss = 0;
    for (;;) {
        graph h[MAX_VERTICES * M], cg[MAX_VERTICES * M]; memset(h, 0, sizeof h);
        for (int i = 0; i < t; i++) for (int j = 0; j < t; j++) if (ISELEMENT(GRAPHROW(g, c[i], M), c[j])) ADDELEMENT(GRAPHROW(h, i, M), j);
        canonicalize_graph(h, t, cg, b);
        long i = wt_slot(wt_pack(cg, t)); look++;
        if (g_wt_key[i]) dead |= g_wt_ref[i]; else miss++;
        int k = t - 1; while (k >= 0 && c[k] == n - t + k) k--;
        if (k < 0) break;
        c[k]++; for (int j = k + 1; j < t; j++) c[j] = c[j - 1] + 1;
    }
    free_nauty_buffers(b);
    #pragma omp atomic
    g_wsub_graphs++;
    #pragma omp atomic
    g_wsub_lookups += look;
    #pragma omp atomic
    g_wsub_miss += miss;
    return dead;
}

/* --window-row-order degree */
static void wp_sort_rows(graph *g, int n, AllowedSet *s) {
    if (!g_wp_roworder || !s || s->count < 2) return;
    uint32_t a[MAX_VERTICES]; graph_to_adj32(g, n, a);
    int ord[MAX_VERTICES], pos[MAX_VERTICES];
    for (int v = 0; v < n; v++) ord[v] = v;
    for (int i = 1; i < n; i++) { int v = ord[i], j = i;   /* insertion sort by (degree, index) */
        while (j > 0 && (__builtin_popcount(a[ord[j - 1]]) > __builtin_popcount(a[v]) ||
                         (__builtin_popcount(a[ord[j - 1]]) == __builtin_popcount(a[v]) && ord[j - 1] > v))) { ord[j] = ord[j - 1]; j--; }
        ord[j] = v; }
    for (int i = 0; i < n; i++) pos[ord[i]] = i;
    uint64_t *t = malloc(sizeof(uint64_t) * (size_t)s->count);
    for (int i = 0; i < s->count; i++) { uint32_t m = s->allowed[i], key = 0;
        for (uint32_t q = m; q; q &= q - 1) key |= 1u << pos[__builtin_ctz(q)];
        t[i] = ((uint64_t)key << 32) | m; }
    qsort(t, (size_t)s->count, sizeof(uint64_t), kinc_cmp64);
    for (int i = 0; i < s->count; i++) s->allowed[i] = (uint32_t)t[i];
    free(t);
}
/* --window-end-deletions: is case q refuted for some one-vertex deletion of g (order n)? Iterative deepening over all the
 * deletions: every deletion at the start limit (--window-end-deletion-node-limit, default 1e5), then the still-UNKNOWN ones
 * at 3x, ... up to the end-check limit (--window-end-node-limit, default 1e6); a deletion that PASSes is dropped (it never
 * refutes). Stops at the first refuting deletion and logs its record (decision=aux, or its no-row kappa drop). Restores
 * the caller's thread-local window state. */
static int wp_deletion_refutes(graph *g, int n, int q, int k, int mps) {
    char saved[8]; memcpy(saved, g_wp_res, 8); int did = g_wp_did; uint32_t in = g_wp_in, out = g_wp_out;
    int found = 0;
    #pragma omp atomic
    g_wp_enddel_tried++;
    graph h[MAX_VERTICES][MAX_VERTICES * M], hc[MAX_VERTICES][MAX_VERTICES * M];
    AllowedSet *hd0[MAX_VERTICES], *ini[MAX_VERTICES]; int live[MAX_VERTICES];
    for (int v = 0; v < n; v++) {
        memset(h[v], 0, sizeof h[v]);
        for (int i = 0, ii = 0; i < n; i++) { if (i == v) continue;
            for (int j = 0, jj = 0; j < n; j++) { if (j == v) continue; if (ISELEMENT(GRAPHROW(g, i, M), j)) ADDELEMENT(GRAPHROW(h[v], ii, M), jj); jj++; }
            ii++; }
        NautyBuffers *b = create_nauty_buffers(n - 1); canonicalize_graph(h[v], n - 1, hc[v], b); free_nauty_buffers(b);
        ini[v] = create_full_allowed_set(k - 1); find_allowed_patterns(h[v], n - 2, k, ini[v], mps);
        hd0[v] = d0_compute(h[v], n - 1, ini[v], k, mps, 0); wp_sort_rows(h[v], n - 1, hd0[v]);
        live[v] = 1;
        if (hd0[v]->count == 0 && !found) { wp_log_kappa_drop(hc[v], n - 1, 0, 0, 1); found = 1; }   /* no row: kappa 0 */
    }
    long top = g_wp_end_nl ? g_wp_end_nl : 1000000, lim = g_wp_enddel_nl ? g_wp_enddel_nl : 100000;
    if (lim > top) lim = top;
    for (;;) {
        int any = 0;
        for (int v = 0; v < n && !found; v++) { if (!live[v]) continue;
            int lm = 0, cap = 0, sc = -1, mu = -1, wpr = 0; g_wp_force_q = q; g_wp_force_nl = lim; g_wp_in = 0; g_wp_did = 0;
            int kv = d0_kappa(h[v], n - 1, hd0[v], &lm, &cap, &sc, &mu, NULL, NULL, NULL, NULL, &wpr);
            g_wp_force_q = -1; g_wp_force_nl = 0;
            char c = g_wp_did ? g_wp_res[q] : 'U';
            if (WP_REFUTED(c)) { found = 1; if (g_wp_log) wp_log_line_dec(hc[v], n - 1, kv, cap, "aux"); }
            else if (c == 'U') any = 1; else live[v] = 0;   /* PASS: never refutes */
        }
        if (found || !any || lim >= top) break;
        lim = lim * 3 > top ? top : lim * 3;
    }
    for (int v = 0; v < n; v++) { free_allowed_set(hd0[v]); free_allowed_set(ini[v]); }
    memcpy(g_wp_res, saved, 8); g_wp_did = did; g_wp_in = in; g_wp_out = out;
    if (found) {
        #pragma omp atomic
        g_wp_enddel_closed++;
    }
    return found;
}

static GraphList *generate_children_with_allowed(
        graph *parent_original, graph *parent_canon,
        int n, int k,
        AllowedSet *parent_allowed,
        AllowedSet **child_allowed_out,
        DepthStats *stats,
        int central_edges,
        int max_pattern_size,
        int no_complement_pruning,
        int skip_canonical_parent,
        int omega, int alpha, int max_d_non_neigh, int max_d_neigh,
        const TwoVertexBound *tv) {
    int new_n = n + 1;

    int parent_edges = 0;
    for (int u = 0; u < n; u++)
        parent_edges += __builtin_popcountl(parent_original[u]);
    parent_edges /= 2;

    int half_max_edges = new_n * (new_n - 1) / 4;

    //S6(5,5) Candidate Generation
    uint32_t *candidates = malloc(2 * parent_allowed->count * sizeof(uint32_t));
    int candidate_count = 0;
    uint32_t new_bit = 1U << (n - 1);
    uint64_t current_graph_mask = (1ULL << n) - 1;

    uint64_t std_adj[MAX_VERTICES];
    if (tv->enabled && n > tv->min_limit) build_std_adjacency(parent_original, n, std_adj);

    if (n <= max_d_neigh && n <= max_d_non_neigh) {
        // FAST PATH: n is small enough that degrees and non-degrees
        // can never mathematically exceed either bound.
        // Skip popcount and degree math completely.
        for (int i = 0; i < parent_allowed->count; i++) {
            uint32_t val = parent_allowed->allowed[i];
            uint32_t val_with_bit = val | new_bit;

            // 1. Check Candidate 1 (val)
            if (!two_vertex_pruned(val, std_adj, n, tv)) {
                if (!has_K(val, parent_original, omega - 1)) {
                    uint64_t non_neighbors1 = (~val) & current_graph_mask;
                    if (!has_I(non_neighbors1, parent_original, alpha - 1)) {
                        candidates[candidate_count++] = val;
                    }
                }
            }

            // 2. Check Candidate 2 (val_with_bit)
            if (!two_vertex_pruned(val_with_bit, std_adj, n, tv)) {
                if (!has_K(val_with_bit, parent_original, omega - 1)) {
                    uint64_t non_neighbors2 = (~val_with_bit) & current_graph_mask;
                    if (!has_I(non_neighbors2, parent_original, alpha - 1)) {
                        candidates[candidate_count++] = val_with_bit;
                    }
                }
            }
        }
    } else {
        // BOUNDED PATH: n exceeds at least one bound. Degree checks are now
        // mathematically required.
        uint32_t capped_deg = 0, capped_non = 0;     /* existing vertices already at a cap */
        if (g_cap_override) {
            for (int v = 0; v < n; v++) {
                int dv = __builtin_popcountl(parent_original[v]);
                if (dv >= max_d_neigh) capped_deg |= 1u << v;
                if (n - 1 - dv >= max_d_non_neigh) capped_non |= 1u << v;
            }
        }
        for (int i = 0; i < parent_allowed->count; i++) {
            uint32_t val = parent_allowed->allowed[i];
            uint32_t val_with_bit = val | new_bit;
            int ok1 = 1, ok2 = 1;
            if (g_cap_override) {
                if ((val & capped_deg) || (capped_non & ~val)) ok1 = 0;
                if ((val_with_bit & capped_deg) || (capped_non & ~val_with_bit)) ok2 = 0;
            }

            // 1. Check Candidate 1 (val)
            int d1 = __builtin_popcount(val);
            if (ok1 && d1 <= max_d_neigh && (n - d1) <= max_d_non_neigh) {
                if (!two_vertex_pruned(val, std_adj, n, tv)) {
                    if (!has_K(val, parent_original, omega - 1)) {
                        uint64_t non_neighbors1 = (~val) & current_graph_mask;
                        if (!has_I(non_neighbors1, parent_original, alpha - 1)) {
                            candidates[candidate_count++] = val;
                        }
                    }
                }
            }

            // 2. Check Candidate 2 (val_with_bit)
            int d2 = d1 + 1;
            if (ok2 && d2 <= max_d_neigh && (n - d2) <= max_d_non_neigh) {
                if (!two_vertex_pruned(val_with_bit, std_adj, n, tv)) {
                    if (!has_K(val_with_bit, parent_original, omega - 1)) {
                        uint64_t non_neighbors2 = (~val_with_bit) & current_graph_mask;
                        if (!has_I(non_neighbors2, parent_original, alpha - 1)) {
                            candidates[candidate_count++] = val_with_bit;
                        }
                    }
                }
            }
        }
    }
    stats->total_generated += candidate_count;
    if (g_forbid_any) {
        int kept = 0;
        for (int c = 0; c < candidate_count; c++)
            if (!forbid_hit(candidates[c], parent_original, n)) candidates[kept++] = candidates[c];
            else { __atomic_add_fetch(&g_forbid_rejected, 1, __ATOMIC_RELAXED); }
        candidate_count = kept;
    }


    filter_candidates_by_new_forbidden_patterns(
        parent_original, n, k, candidates, &candidate_count, stats, max_pattern_size);

    AllowedSet *child_allowed = create_allowed_set(candidate_count > 0 ? candidate_count : 1);
    if (candidate_count > 0) {
        memcpy(child_allowed->allowed, candidates, candidate_count * sizeof(uint32_t));
    }
    child_allowed->count = candidate_count;
    *child_allowed_out = child_allowed;

    GraphList *result = create_graph_list(new_n, 64);
    if (candidate_count == 0) { free(candidates); return result; }

    stats->after_prefiltered += candidate_count;

    /* Edge count filter (skipped in --no-complement-pruning mode) */
    if (!no_complement_pruning) {
        int wi = 0;
        for (int i = 0; i < candidate_count; i++) {
            int child_e = parent_edges + __builtin_popcount(candidates[i]);
            int keep = central_edges ? (child_e == half_max_edges)
                                     : (child_e <= half_max_edges);
            if (keep)
                candidates[wi++] = candidates[i];
            else
                stats->after_edge_filtered++;
        }
        candidate_count = wi;
    }

    /* Min-degree candidate filter.  The canonical-parent check below accepts a child Y only if deleting vertex 0 of
     * canonical(Y) leaves a graph isomorphic to the parent, and nauty's canonical labelling puts a vertex of minimum
     * degree at position 0, so the deleted vertex is always a minimum-degree vertex of Y.  Hence every accepted class
     * Y is also produced by the candidate whose new vertex plays that minimum-degree vertex (same parent, neighbourhood
     * = its neighbourhood in Y), and candidates whose new vertex has a degree above the child's minimum are only ever
     * duplicates of an accepted class or rejected: dropping them before the (expensive) canonicalisation loses no graph
     * and leaves the output of every seed unchanged.  Ties are kept and left to the canonical-parent check.
     * The new vertex's degree d = |N| is at most every other child degree iff d <= the parent's minimum degree m, or
     * d == m + 1 and N contains every minimum-degree vertex of the parent.
     * Only valid together with the canonical-parent check (with --skip-canonical-parent every parent emits its own copy
     * of a graph and the filter would change which copies appear), and relies on nauty's minimum-degree-first labelling
     * (default partition, no invariant: B. D. McKay, personal communication to the user, confirms that nauty's canonical
     * labelling puts a minimum-degree vertex at position 0).
     * Verified identical to the unfiltered search on the complete n=8 -> n=10 universe (4,245,197 graphs), per seed, at
     * larger n and for (omega,alpha) = (5,6), (6,5), (5,5); see gluing/tests/test_min_degree_filter.sh. */
    if (g_min_degree_filter && !skip_canonical_parent) {
        int min_deg = MAX_VERTICES;
        int degrees[n];
        uint32_t min_mask = 0;
        for (int u = 0; u < n; u++) {
            degrees[u] = __builtin_popcountl(parent_original[u]);
            if (degrees[u] < min_deg) min_deg = degrees[u];
        }
        for (int u = 0; u < n; u++)
            if (degrees[u] == min_deg) min_mask |= (1U << u);

        int wi = 0;
        for (int i = 0; i < candidate_count; i++) {
            int nd = __builtin_popcount(candidates[i]);
            if (nd <= min_deg)
                candidates[wi++] = candidates[i];
            else if (nd == min_deg + 1 && (candidates[i] & min_mask) == min_mask)
                candidates[wi++] = candidates[i];
            else
                stats->after_edge_count_filtered++;
        }
        candidate_count = wi;
    }

    /* Build, canonicalize, sort, dedup, check canonical parent */
    size_t gsz = new_n * M;
    graph *graph_pool = calloc(candidate_count * gsz, sizeof(setword));
    graph *canon_pool = calloc(candidate_count * gsz, sizeof(setword));
    NautyBuffers *bufs = create_nauty_buffers(new_n);
    CanonEntry *sg = malloc(candidate_count * sizeof(CanonEntry));
    setword nvbit = bit[n];

    for (int i = 0; i < candidate_count; i++) {
        uint32_t s = candidates[i];
        graph *gn = &graph_pool[i * gsz];
        graph *cn = &canon_pool[i * gsz];
        for (int u = 0; u < n; u++) gn[u] = parent_original[u];
        setword new_row = 0;
        uint32_t ts = s;
        while (ts) { int v = __builtin_ctz(ts); new_row |= bit[v]; gn[v] |= nvbit; ts &= ts-1; }
        gn[n] = new_row;
        canonicalize_graph(gn, new_n, cn, bufs);
        sg[i].canon = cn; sg[i].original = gn;
    }

    tls_canon_n = new_n;
    qsort(sg, candidate_count, sizeof(CanonEntry), compare_canon_entries);
    free(candidates);

    for (int i = 0; i < candidate_count; i++) {
        if (i > 0 && memcmp(sg[i].canon, sg[i-1].canon, gsz * sizeof(setword)) == 0) {
            stats->duplicates_removed++; continue;
        }
        if (!skip_canonical_parent &&
                !is_canonical_parent(sg[i].canon, new_n, parent_canon, n, bufs)) {
            stats->not_canonical_parent_removed++; continue;
        }
        add_to_graph_list(result, sg[i].canon, sg[i].original);
        stats->unique_count++;
    }

    free(sg); free(graph_pool); free(canon_pool);
    free_nauty_buffers(bufs);
    return result;
}

/* ============================================================
 * compute_complement
 * ============================================================ */

static graph *compute_complement(graph *g, int n) {
    graph *c = calloc(n * M, sizeof(set));
    for (int u = 0; u < n; u++)
        for (int v = u+1; v < n; v++)
            if (!has_edge(g, u, v)) add_edge(c, u, v);
    return c;
}

/* ============================================================
 * recurse_range — DFS recursion (with complement optimization)
 * ============================================================ */

static void recurse_range(
        graph *parent_orig, graph *parent_canon,
        int cur_n,           /* current number of vertices */
        int end_n,           /* target number of vertices (inclusive) */
        int save_from,       /* write output for sizes >= this */
        int k,
        FILE *out_file,      /* shared output file */
        long *counts,        /* counts[n] = graphs at size n; OMP atomic */
        AllowedSet *parent_allowed,
        DepthStats *thread_stats,
        int central_edges,
        int max_k_to,        /* use g_max_pattern_size up to this depth, full beyond */
        int no_complement_pruning,
        int skip_canonical_parent,
        int omega, int alpha, int max_d_non_neigh, int max_d_neigh,
        const TwoVertexBound *tv,
        AllowedSet *self_d0) {   /* --depth0: depth-0 masks of this graph (NULL otherwise) */

/* --- Periodic Progress Logging (no-op unless --log-progress was passed) --- */
    static __thread int log_throttle = 0;
    if (g_log_file && ++log_throttle > 100000) {
        log_throttle = 0;
        time_t now = time(NULL);
        if (now - g_last_log_time >= LOG_INTERVAL_SECONDS) {
            #pragma omp critical(progress_log)
            {
                if (now - g_last_log_time >= LOG_INTERVAL_SECONDS) {
                    char tbuf[64];
                    struct tm *tm_info = localtime(&now);
                    strftime(tbuf, sizeof(tbuf), "%Y-%m-%d %H:%M:%S", tm_info);
                    
                    fprintf(g_log_file, "[%s] --- Progress Update ---\n", tbuf);
                    for (int sn = 1; sn <= end_n; sn++) {
                        long current_count;
                        #pragma omp atomic read
                        current_count = counts[sn];
                        if (current_count > 0) {
                            fprintf(g_log_file, "[%s] size %d: %ld\n", tbuf, sn, current_count);
                        }
                    }
                    fflush(g_log_file);
                    g_last_log_time = now;
                }
            }
        }
    }
    /* --------------------------------- */


    if (cur_n >= end_n) return;

    /* Children will have cur_n+1 vertices. Use restricted max pattern size while
     * cur_n <= max_k_to (the transition level cur_n==max_k_to uses restricted
     * mps; survivors get a full per-child rebuild below).  Use full mps for
     * cur_n > max_k_to, where all parents are already guaranteed clean. */
    int mps = (max_k_to > 0 && cur_n > max_k_to)
              ? g_full_max_pattern_size : g_max_pattern_size;

    /* Early-exit: if parent already has more than (cur_n+1)*cur_n/4 edges,
     * no lower-form child is possible.  Skip in --no-complement-pruning mode
     * where all edge counts are valid. */
    if (!no_complement_pruning) {
        int pe = 0;
        for (int u = 0; u < cur_n; u++) pe += __builtin_popcountl(parent_orig[u]);
        pe /= 2;
        if (pe > (cur_n + 1) * cur_n / 4) return;
    }

    AllowedSet *child_allowed;
    GraphList *children = generate_children_with_allowed(
        parent_orig, parent_canon, cur_n, k,
        parent_allowed, &child_allowed, &thread_stats[cur_n + 1],
        central_edges, mps, no_complement_pruning, skip_canonical_parent,
        omega, alpha, max_d_non_neigh, max_d_neigh, tv);

    for (int i = 0; i < children->count; i++) {
        graph *cc = children->canonical_graphs[i];
        graph *co = children->original_graphs[i];
        int cn = children->n;  /* = cur_n + 1 */

        /* At the transition level the restricted allowed set may have admitted
         * children with regular induced subgraphs of size > g_max_pattern_size
         * (both inherited from invalid parents and newly created via the new
         * vertex).  Check only sizes above g_max_pattern_size since smaller
         * sizes are already guaranteed clean by the incremental construction. */
        if (max_k_to > 0 && cur_n == max_k_to) {
            struct timespec _t0, _t1;
            clock_gettime(CLOCK_MONOTONIC, &_t0);
            bool has_regular = false;
            for (int s = g_max_pattern_size + 1; s <= cn; s++) {
                if (any_regular_subset_of_size(co, cn, s)) {
                    has_regular = true;
                    break;
                }
            }
            clock_gettime(CLOCK_MONOTONIC, &_t1);
            double _dt = (_t1.tv_sec - _t0.tv_sec) + (_t1.tv_nsec - _t0.tv_nsec) * 1e-9;
            #pragma omp atomic
            g_post_pass_time_by_n[cn] += _dt;
            if (has_regular) continue;
        }

        /* At the transition level, rebuild this child's allowed set with full
         * mps so downstream recursion sees a clean, fully-checked starting
         * point.  For all other levels use the shared child_allowed. */
        AllowedSet *effective_child_allowed;
        AllowedSet *per_child_full = NULL;
        if (max_k_to > 0 && cur_n == max_k_to) {
            per_child_full = create_full_allowed_set(k - 1);
            find_allowed_patterns(co, cn - 1, k, per_child_full, g_full_max_pattern_size);
            effective_child_allowed = per_child_full;
        } else {
            effective_child_allowed = child_allowed;
        }

        int child_edges = 0;
        for (int u = 0; u < cn; u++)
            child_edges += __builtin_popcountl(co[u]);
        child_edges /= 2;

        /* Count the lower-form graph plus its upper-form complement, except
         * when 4*edges == cn*(cn-1): the complement has the same edge count
         * and will be counted as its own direct canonical child.
         * In --no-complement-pruning mode every output graph is counted once. */
        #pragma omp atomic
        counts[cn] += no_complement_pruning ? 1
                      : ((4 * child_edges != cn * (cn - 1)) ? 2 : 1);

        if (g_track_stats) {
            int stat_mindeg = cn, stat_maxdeg = 0;
            int stat_degs[MAX_VERTICES];
            for (int v = 0; v < cn; v++) {
                int d = __builtin_popcountl(co[v]);
                stat_degs[v] = d;
                if (d < stat_mindeg) stat_mindeg = d;
                if (d > stat_maxdeg) stat_maxdeg = d;
            }
            /* Capped at cn (the graph's own size) -- NOT omega-1/alpha-1.
             * That tighter cap was tried first on the assumption that the
             * search guarantees K_omega/I_alpha-freeness at every
             * intermediate level, but empirical verification (networkx,
             * independent of this codebase) found real K_4's in completions
             * at cn=6 with --omega 4 -- whatever guarantee holds, it isn't
             * "every intermediate completion is already K_omega-free", so
             * capping the search there silently truncated the true value.
             * cn is always a valid, unconditional upper bound for any
             * clique/independent set in an n-vertex graph -- exact_clique_
             * number's loop already stops at the first failing size, so this
             * only costs more when the true value is actually large, not for
             * the common small-omega/alpha case. */
            int stat_omega = stats_exact_clique_number(co, cn, cn);
            int stat_alpha = stats_exact_indep_number(co, cn, cn);
            bool stat_self_comp = track_stats_is_self_complementary(
                co, cn, child_edges, stat_omega, stat_alpha, stat_degs);
            track_stats_record(cn, stat_omega, stat_alpha, stat_mindeg, stat_maxdeg,
                                child_edges, stat_self_comp);

            if (!no_complement_pruning && 4 * child_edges != cn * (cn - 1)) {
                /* The complement is also being counted (the +1 above) --
                 * derive its tuple algebraically instead of a second
                 * expensive clique search: complementation swaps
                 * omega/alpha, mirrors each degree d -> n-1-d, and
                 * edges' = C(n,2) - edges. Self-complementary status is
                 * identical either way (G's complement is self-comp iff G
                 * is). */
                int comp_edges = cn * (cn - 1) / 2 - child_edges;
                track_stats_record(cn, stat_alpha, stat_omega,
                                    cn - 1 - stat_maxdeg, cn - 1 - stat_mindeg,
                                    comp_edges, stat_self_comp);
            }
        }

        /* --depth0: this child's depth-0 masks; prune / filter output (see the block comment above
         * d0_compute). recurse_child = 0 drops the whole subtree. */
        AllowedSet *child_d0 = NULL;
        int recurse_child = 1, print_child = (cn >= save_from), kv = -1, klim = 0, kcap = 0, ksc = -1, kmu = -1;
        uint32_t wp_din = g_wp_dead[cn - 1];   /* cases refuted for the parent or above */
        if (g_wp_subgraphs && g_wt_key && g_wp_nd && cn >= g_wp_from && cn <= g_wp_sub_max && cn > g_wt_order + 1)
            wp_din |= wt_subgraphs(co, cn);   /* --window-table-subgraphs: every order-t induced subgraph */
        g_wp_dead[cn] = wp_din;
        if (g_d0 && wp_all_dead(cn, wp_din)) {   /* every applicable case already refuted: no test, no children */
            recurse_child = 0, print_child = 0;
            if (g_wp_nested) g_wp_dead[cn] |= wp_app_bits(cn);   /* the smallest case is dead: all are (I) */
            #pragma omp atomic
            g_wp_dead_drop[cn]++;
            if (g_wp_log) wp_log_line(cc, cn, -1, 0, 1);
        } else if (g_d0) {
            child_d0 = d0_compute(co, cn, self_d0, k, mps, 1); wp_sort_rows(co, cn, child_d0);
            #pragma omp atomic
            g_d0_count[cn]++;
            if (child_d0->count > 0) {
                #pragma omp atomic
                g_d0_survive[cn]++;
            }
            /* --kappa-incremental-from: the parent's table (if it kept one) and whether this child keeps its own */
            KTbl *kP = NULL; int *kpidx = NULL; uint8_t *kbad = NULL; int *kwt = NULL;
            if (g_kinc_from && cn - 1 >= g_kinc_from && self_d0 && g_kt[cn - 1].key == self_d0 && g_kt[cn - 1].bad) {
                kP = &g_kt[cn - 1]; kpidx = kinc_pidx(kP, child_d0, cn); if (!kpidx) kP = NULL;
            }
            int want_tbl = g_kinc_from && cn >= g_kinc_from && cn < end_n;
            int want_wt = want_tbl && g_kappa_prune_from && cn + 1 >= g_kappa_prune_from && g_kmin_prune[cn + 1] > 0;
            if (child_d0->count == 0 && g_d0_prune) { recurse_child = 0, print_child = 0;
                g_wp_dead[cn] |= wp_log_kappa_drop(cc, cn, wp_din, 0, 1); }   /* no depth-0 rows: kappa 0 (certificate record) */
            else if (g_kappa_min && ((print_child && g_kmin_out[cn] > 0) ||
                                     (g_kappa_prune_from && cn >= g_kappa_prune_from && g_kmin_prune[cn] > 0))) {
                /* need: kappa below it drops the child (neither written nor extended) */
                int prune_here = g_kappa_prune_from && cn >= g_kappa_prune_from && g_kmin_prune[cn] > 0;
                int rec_thr = cn < end_n ? (prune_here ? g_kmin_prune[cn] : 0) : (1 << 20);
                int out_thr = (1 << 20);
                if (print_child) { out_thr = g_kmin_out[cn] > 0 ? g_kmin_out[cn] : 0;
                    if (prune_here && g_kmin_prune[cn] > out_thr) out_thr = g_kmin_prune[cn]; }
                int need = rec_thr < out_thr ? rec_thr : out_thr;
                if (kP && kP->wt && need > 0 && need < (1 << 20) && kinc_prefilter(kP, kpidx, child_d0->count, need, cn - 1)) {
                    recurse_child = 0, print_child = 0;
                    #pragma omp atomic
                    g_kinc_pref[cn]++;
                    g_wp_dead[cn] |= wp_log_kappa_drop(cc, cn, wp_din, need, 0);   /* kappa < need proved (certificate record) */
                    goto kinc_done;
                }
                int wpr = 0; g_wp_did = 0; g_wp_in = wp_din;
                kv = d0_kappa(co, cn, child_d0, &klim, &kcap, &ksc, &kmu, kP, kpidx, want_tbl ? &kbad : NULL, want_tbl ? &kwt : NULL, &wpr);
                if (wpr) recurse_child = 0, print_child = 0;
                if (g_wp_did) g_wp_dead[cn] = wp_din | g_wp_out;
                if (g_wp_did && g_wp_end_dels) for (int q = 0; q < g_wp_nd; q++) {   /* an UNKNOWN end check: try the deletions */
                    int d = g_wp_d[q];
                    if (cn != g_wp_N - 1 - d || (g_wp_dead[cn] >> d & 1) || g_wp_res[q] != 'U') continue;
                    if (wp_deletion_refutes(co, cn, q, k, mps)) { g_wp_res[q] = 'D'; g_wp_dead[cn] |= 1u << d; }
                }
                if (g_wp_did && g_wp_end_dels && !wpr) {   /* the deletions may have closed every applicable case: then pruned */
                    uint32_t ab = wp_app_bits(cn);
                    if (ab && (g_wp_dead[cn] & ab) == ab) { wpr = 1; recurse_child = 0, print_child = 0;
                        #pragma omp atomic
                        g_wp_pruned[cn]++; }
                }
                if (g_wp_log && g_wp_did) wp_log_line(cc, cn, kv, kcap || klim, wpr);   /* certificate record ("+": kv a lower bound) */
                if (kP) {
                    #pragma omp atomic
                    g_kinc_incr[cn]++;
                } else if (want_tbl) {
                    #pragma omp atomic
                    g_kinc_full[cn]++;
                }
                #pragma omp atomic
                g_kappa_hist[cn][kv < 63 ? kv : 63]++;
                if (klim) {
                    #pragma omp atomic
                    g_kappa_limit_hits[cn]++;
                }
                if (kcap) {
                    #pragma omp atomic
                    g_kappa_capped[cn]++;
                }
                if (!klim) {   /* twin-cap guard (2026-11-14): a threshold above the cap needs this child's maxmu below it */
                    if (kv < g_kmin_out[cn]) {
                        if (kappa_mu_exact_n(g_kmin_out[cn], kmu, cn)) print_child = 0;
                        else {
                            #pragma omp atomic
                            g_twincap_kmin_skip++; }
                    }
                    if (g_kappa_prune_from && cn >= g_kappa_prune_from && kv < g_kmin_prune[cn]) {
                        if (kappa_mu_exact_n(g_kmin_prune[cn], kmu, cn)) recurse_child = 0, print_child = 0;
                        else {
                            #pragma omp atomic
                            g_twincap_kmin_skip++; }
                    }
                }
            } else if (want_tbl && child_d0->count > 0) {
                d0_table_only(co, cn, child_d0, kP, kpidx, &kbad, want_wt ? &kwt : NULL);
                if (kP) {
                    #pragma omp atomic
                    g_kinc_incr[cn]++;
                } else {
                    #pragma omp atomic
                    g_kinc_full[cn]++;
                }
            }
          kinc_done:
            if (want_tbl && recurse_child && kbad) {   /* keep this child's table for its own children */
                KTbl *t = &g_kt[cn]; kt_clear(t);
                t->key = child_d0; t->n = child_d0->count; t->bad = kbad; t->wt = kwt; kbad = NULL; kwt = NULL;
            }
            free(kbad); free(kwt); free(kpidx);
        }
        if (g_d0) wp_end_check(cn, g_wp_dead[cn]);
        if (print_child) {
            char buf[128];
            graph_to_g6(cc, cn, buf);
            if (!g_d0) {
                #pragma omp critical(extend_range_output)
                fprintf(out_file, "%d %s\n", cn, buf);
            } else {
                /* masks relabelled to the canonical labelling of the printed g6 (lab[i] = original
                 * vertex at canonical position i) */
                NautyBuffers *lb = create_nauty_buffers(cn);
                graph *chk = malloc((size_t)cn * M * sizeof(setword));
                canonicalize_graph(co, cn, chk, lb);
                if (memcmp(chk, cc, (size_t)cn * M * sizeof(setword)) != 0) {
                    fprintf(stderr, "depth0: canonical relabelling mismatch\n"); exit(2);
                }
                size_t cap = 160 + strlen(buf) + 12 * (size_t)child_d0->count;   /* prefix + g6 + masks (<= 11 chars each) */
                char *line = malloc(cap); int pos = 0;
                if (g_d0_nomasks)
                    pos += snprintf(line + pos, cap - pos, "%d %s kappa=%d%s self_compatible=%d maxmu=%d nmasks=%d",
                                    cn, buf, kv, (klim || kcap) ? "+" : "", ksc, kmu, child_d0->count);
                else
                    pos += snprintf(line + pos, cap - pos, "%d %s kappa=%d%s self_compatible=%d maxmu=%d masks=",
                                    cn, buf, kv, (klim || kcap) ? "+" : "", ksc, kmu);
                for (int q = 0; !g_d0_nomasks && q < child_d0->count; q++) {
                    uint32_t m = child_d0->allowed[q], cmk = 0;
                    for (int i2 = 0; i2 < cn; i2++) if (m >> lb->lab[i2] & 1) cmk |= 1u << i2;
                    pos += snprintf(line + pos, cap - pos, q ? ",%u" : "%u", cmk);
                }
                #pragma omp critical(extend_range_output)
                fprintf(out_file, "%s\n", line);
                free(line); free(chk); free_nauty_buffers(lb);
            }
        }

        if (cn < end_n) {
            if (recurse_child)
                recurse_range(co, cc, cn, end_n, save_from, k,
                          out_file, counts, effective_child_allowed, thread_stats,
                          central_edges, max_k_to, no_complement_pruning,
                          skip_canonical_parent, omega, alpha, max_d_non_neigh, max_d_neigh, tv, child_d0);
        }

        /* Complement path: recurse into complement(C) so that upper-form graphs
         * are available as canonical parents at the next depth level.
         * Skip when 4*edges == cn*(cn-1): complement(C) has the same edge
         * count and will appear as a direct canonical child of its own
         * canonical parent — recursing here too would produce duplicates.
         * Skip entirely when central_edges: the complement of a central graph
         * is generally not central, and we only follow the central path.
         * Skip entirely when --no-complement-pruning: all graphs are processed
         * directly and there is no complement pairing. */
        if (!no_complement_pruning && cn < end_n && !central_edges) {
            if (4 * child_edges != cn * (cn - 1)) {
                graph *comp_orig = compute_complement(co, cn);
                NautyBuffers *cb = create_nauty_buffers(cn);
                graph *comp_canon = malloc(cn * M * sizeof(set));
                canonicalize_graph(comp_orig, cn, comp_canon, cb);
                free_nauty_buffers(cb);

                bool truly_self_comp =
                    (memcmp(comp_canon, cc, (size_t)cn * M * sizeof(set)) == 0);

                if (!truly_self_comp) {
                    bool skip_comp = false;
                    AllowedSet *comp_allowed;
                    if (max_k_to > 0 && cur_n == max_k_to) {
                        /* Validate complement at transition: it may have
                         * inherited a regular induced subgraph from the same
                         * tainted parent chain. */
                        for (int s = g_max_pattern_size + 1; s <= cn && !skip_comp; s++)
                            if (any_regular_subset_of_size(comp_orig, cn, s))
                                skip_comp = true;
                        if (!skip_comp) {
                            comp_allowed = create_full_allowed_set(k - 1);
                            find_allowed_patterns(comp_orig, cn - 1, k, comp_allowed,
                                                  g_full_max_pattern_size);
                        }
                    } else {
                        comp_allowed = create_complement_allowed(effective_child_allowed, cn - 1);
                    }
                    if (!skip_comp) {
                        g_wp_dead[cn] = 0;   /* the complement is another graph: nothing refuted for it yet */
                        recurse_range(comp_orig, comp_canon, cn, end_n, save_from, k,
                                      out_file, counts, comp_allowed, thread_stats,
                                      central_edges, max_k_to, no_complement_pruning,
                                      skip_canonical_parent, omega, alpha, max_d_non_neigh, max_d_neigh, tv, NULL);
                        free_allowed_set(comp_allowed);
                    }
                }

                free(comp_orig);
                free(comp_canon);
            }
        }

        if (per_child_full) free_allowed_set(per_child_full);
        if (child_d0 && g_kt[cn].key == child_d0) kt_clear(&g_kt[cn]);
        if (child_d0) free_allowed_set(child_d0);
    }

    free_allowed_set(child_allowed);
    free_graph_list(children);
}

/* Process one input graph: initialise allowed set then recurse. */
static void process_one_graph(
        graph *g_orig, graph *g_canon,
        int n, int end_n, int save_from, int k,
        FILE *out_file, long *counts,
        DepthStats *thread_stats, int central_edges, int max_k_to,
        int no_complement_pruning, int skip_canonical_parent,
        int omega, int alpha, int max_d_non_neigh, int max_d_neigh,
        const TwoVertexBound *tv) {

    /* Initial graph has n vertices; first children have n+1. */
    int mps = (max_k_to > 0 && n > max_k_to) ? g_full_max_pattern_size : g_max_pattern_size;
    AllowedSet *initial = create_full_allowed_set(k - 1);
    find_allowed_patterns(g_orig, n - 1, k, initial, mps);
    AllowedSet *self_d0 = NULL;
    if (g_d0) self_d0 = d0_compute(g_orig, n, initial, k, mps, 0);   /* seed's own depth-0 masks (from the generator's set) */
    if (g_d0) wp_sort_rows(g_orig, n, self_d0);
    if (g_d0 && g_kinc_from && n >= g_kinc_from && n < end_n && self_d0->count > 0) {   /* the seed's table */
        uint8_t *bad = NULL; int *wt = NULL;
        int want_wt = g_kappa_prune_from && n + 1 >= g_kappa_prune_from && g_kmin_prune[n + 1] > 0;
        d0_table_only(g_orig, n, self_d0, NULL, NULL, &bad, want_wt ? &wt : NULL);
        KTbl *t = &g_kt[n]; kt_clear(t); t->key = self_d0; t->n = self_d0->count; t->bad = bad; t->wt = wt;
        #pragma omp atomic
        g_kinc_full[n]++;
    }
    int keep_seed = !g_d0 || !g_d0_prune || self_d0->count > 0;
    uint32_t dead = 0;
    if (!keep_seed && g_wp_nd)   /* no depth-0 rows: kappa 0, every applicable case K -- recorded like any other rejection */
        dead = wp_log_kappa_drop(g_canon, n, 0, 0, 1);
    if (keep_seed && g_wt_key && n == g_wt_order + 1) {   /* --window-case-table: the deletions' refuted cases */
        dead = wt_deletions(g_orig, n);
        if (wp_all_dead(n, dead)) { keep_seed = 0; if (g_wp_nested) dead |= wp_app_bits(n);
            #pragma omp atomic
            g_wp_seed_drop_tab++;
            if (g_wp_log) wp_log_line(g_canon, n, -1, 0, 1); }
    }
    if (keep_seed && g_wp_seeds && g_d0 && g_wp_nd && n >= g_wp_from) {   /* --window-seeds: test the input graph */
        int lim = 0, cap = 0, sc = -1, mu = -1, wpr = 0, kv = 0;
        g_wp_did = 0; g_wp_in = dead;
        if (self_d0->count > 0) kv = d0_kappa(g_orig, n, self_d0, &lim, &cap, &sc, &mu, NULL, NULL, NULL, NULL, &wpr);
        else {   /* no depth-0 rows: kappa 0, every case refuted (K) unless already D */
            g_wp_did = 1; g_wp_out = 0; int app = 0;
            for (int q = 0; q < g_wp_nd; q++) { int d = g_wp_d[q]; g_wp_res[q] = '-';
                if (n > g_wp_N - 1 - d) continue;
                app++; g_wp_res[q] = (dead >> d & 1) ? 'D' : 'K'; g_wp_out |= 1u << d; }
            wpr = app > 0;
        }
        #pragma omp atomic
        g_wp_seed_tested++;
        if (g_wp_did) dead |= g_wp_out;
        if (g_wp_log && g_wp_did) wp_log_line(g_canon, n, kv, cap || lim, wpr);   /* "+": kv a lower bound (capped or node-limited) */
        if (wpr) { keep_seed = 0;
            #pragma omp atomic
            g_wp_seed_pruned++; }
    }
    g_wp_dead[n] = dead;
    if (g_d0 && (g_wt_key || g_wp_seeds)) wp_end_check(n, dead);
    if (keep_seed && n < end_n)
        recurse_range(g_orig, g_canon, n, end_n, save_from, k,
                  out_file, counts, initial, thread_stats, central_edges, max_k_to,
                  no_complement_pruning, skip_canonical_parent, omega, alpha, max_d_non_neigh, max_d_neigh, tv, self_d0);
    if (self_d0 && g_kt[n].key == self_d0) kt_clear(&g_kt[n]);
    if (self_d0) free_allowed_set(self_d0);
    free_allowed_set(initial);
}

/* ============================================================
 * main
 * ============================================================ */

static void usage(const char *prog) {
    fprintf(stderr,
        "Usage: %s <k> <input.g6> <output_base> --to M --omega n --alpha m\n"
        "           [--save-from S] [--threads N] [--max-k MAX_K] [--skip-base-check]\n"
        "\n"
        "  k            : regularity parameter\n"
        "  input.g6     : input graphs (already k-clean, canonical)\n"
        "  output_base  : writes output_base.g6 with lines: SIZE g6_string\n"
        "  --to M       : extend to M vertices (absolute)\n"
        "  --omega n    : (mandatory) reject candidates whose new-vertex neighborhood\n"
        "                        contains a clique of size n-1 (e.g. n=4 -> K3)\n"
        "  --alpha m    : (mandatory) reject candidates whose new-vertex non-neighborhood\n"
        "                        contains an independent set of size m-1 (e.g. m=4 -> I3)\n"
        "  --save-from S: write output only for sizes >= S (default: M)\n"
        "  --threads N  : OMP thread count (default: OMP_NUM_THREADS or 1)\n"
        "  --max-k K    : max subgraph size to check (default: 22)\n"
        "  --max-to N   : apply --max-k only up to N vertices; use full check beyond\n"
        "  --central-edges: only output graphs with floor(n*(n-1)/4) edges\n"
        "  --no-complement-pruning: process all input graphs verbatim; output every\n"
        "                        valid extension as-is (no complement pairing or\n"
        "                        edge-count half-plane filtering) (default). This ALSO\n"
        "                        disables auto-seeding each input graph's complement as\n"
        "                        a second starting point (same flag gates both). Running\n"
        "                        this way, input.g6 itself must not have complements\n"
        "                        pruned out -- include both a graph and its complement\n"
        "                        as separate lines if the upper-form region matters,\n"
        "                        or coverage will silently be lower-form-only.\n"
        "  --complement-pruning: enable complement pairing / edge-count filtering,\n"
        "                        including auto-seeding each input graph's complement.\n"
        "                        Requires degree-bound pruning to stay off (the default):\n"
        "                        not confirmed correct together when omega != alpha\n"
        "  --degree-bound: enable max_d_non_neigh/max_d_neigh single-vertex degree-based\n"
        "                        pruning (default: off -- benchmarking found little to no\n"
        "                        advantage over plain FAST PATH; see gluing/gluing.md)\n"
        "  --no-degree-bound: disable it again; only useful after --degree-bound, since\n"
        "                        off is already the default\n"
        "  --two-vertex-pruning: enable the second, independent degree-bound method that\n"
        "                        compares the new vertex against every already-placed\n"
        "                        vertex (limit_a/limit_b/limit_c from Tk(omega-2,alpha),\n"
        "                        Tk(omega-1,alpha-1), Tk(omega,alpha-2) respectively;\n"
        "                        default: off -- same finding as --degree-bound). Combine\n"
        "                        with --degree-bound to compare either method alone,\n"
        "                        neither (the default), or both together.\n"
        "  --depth0     : also compute each graph's depth-0 masks for the target (omega, alpha+1)\n"
        "                        in the B role (a second allowed-set chain); output lines become\n"
        "                        'SIZE g6 kappa=K self_compatible=S maxmu=M masks=m1,m2,...' (masks\n"
        "                        in the g6's labelling; -1 = not computed), plus STATS lines.\n"
        "  --no-masks   : with --depth0: write 'nmasks=K' instead of 'masks=m1,...' (kappa etc. unchanged;\n"
        "                        the lists are cheap to regenerate for the graphs that are kept).\n"
        "  --prune-depth0: (implies --depth0) drop graphs with no depth-0 mask and their\n"
        "                        whole subtree (sound: the property is hereditary).\n"
        "  --kappa-min T: (implies --depth0) compute kappa (kappa_core.h) for saved graphs and\n"
        "                        write only those with kappa >= T (node-limit hits are kept).\n"
        "  --kappa-min-at S:T,...: per-size thresholds instead (e.g. 13:6,14:5,15:4); sizes not\n"
        "                        listed are written without a threshold unless --kappa-min is given.\n"
        "  --kappa-prune-from N: with --kappa-min, also compute kappa at sizes >= N and drop\n"
        "                        subtrees of graphs with kappa < T (sound: hereditary property P_T).\n"
        "  --kappa-mu-cap C: kappa's twin weight cap (default 14; tests of the twin-cap guard use a small C). A K\n"
        "                        refutation / kappa drop for a threshold d > C needs every weight below C.\n"
        "  --kappa-cap C / --kappa-cap-at S:C,...: stop kappa's search once kappa >= C (all sizes / per size;\n"
        "                        --kappa-cap-at entries override --kappa-cap). Below C kappa is exact; at or above,\n"
        "                        it is written as the lower bound 'kappa=K+' (K >= C). C must be >= the size's\n"
        "                        write and prune thresholds (checked), so the graphs written are unchanged; pick\n"
        "                        C >= any threshold later uses of the output will apply at that size.\n"
        "  --kappa-incremental-from L: (with --depth0 / --kappa-min*) graphs of size >= L keep kappa's pair table\n"
        "                        for their children: a child is first bounded by its parent's table (kappa(child) <=\n"
        "                        the parent's clique on the rows the child's rows restrict to; below every threshold\n"
        "                        that keeps it -> dropped, STATS n kappa_prefiltered), else its table starts from the\n"
        "                        parent's and adds only the patterns through the new vertex. Same graphs written; with\n"
        "                        --gpu the incremental tables run on the GPU too. --check-incremental: also build\n"
        "                        every incremental table in full and compare (exit 3 on a difference).\n"
        "  --kappa-colour-clique: kappa's clique by a colouring branch and bound (same kappa values; fewer\n"
        "                        nodes, so node-limit hits can differ).\n"
        "  --gpu        : (binaries built with -DKC_GPU and kappa_gpu.cu) build kappa's pair table on the CUDA\n"
        "                        devices (threads spread over them; same table, so the same output). Graphs with\n"
        "                        more rows than the kernel takes use the CPU table (counted on stderr).\n"
        "  --no-bulk-compat: build kappa's row-pair table pair by pair (the pre-2026-10-11 path;\n"
        "                        same results, ~2x slower overall). --check-compat: compare every\n"
        "                        pair with the direct test (slow; exit 3 on a mismatch).\n"
        "  --track-stats: compute structural stats (omega, joint (omega,alpha,\n"
        "                        mindeg,maxdeg,edges), and a matching self-complementary\n"
        "                        breakdown) for EVERY completion, not just size >=\n"
        "                        save_from, emitted as STATS lines alongside COUNT lines.\n"
        "                        Default: off -- exact omega/alpha needs a real,\n"
        "                        exhaustive clique/independent-set search per graph (up\n"
        "                        to the graph's own size), not free. See\n"
        "                        track_stats_plan.md.\n"
        "  --skip-canonical-parent: do not filter children by canonical parent check;\n"
        "                        output may contain duplicates across parents\n"
        "  --no-min-degree-filter: turn off the min-degree candidate filter. By default,\n"
        "                        whenever the canonical parent check is on, candidates whose\n"
        "                        new vertex has a degree above the child's minimum degree are\n"
        "                        dropped before canonicalisation (the parent check would\n"
        "                        discard them anyway; the output is identical, about 3-5x\n"
        "                        faster). Never applied with --skip-canonical-parent.\n"
        "  --skip-base-check: ignored (provided for compatibility)\n"
        "  --log-progress: write per-size running counts to <output_base>.log\n"
        "                        every ~10s (default: off, no log file written)\n"
        "  --max-deg D --max-nondeg E: (together) every vertex degree <= D and non-degree <= E, new and existing\n"
        "                        vertices (overrides the degree bounds; not with --complement-pruning)\n"
        "  --forbid FILE: g6 graphs that are also forbidden as induced subgraphs (one per line)\n"
        "  --check-d0: check the incremental depth-0 tests against the full ones on every candidate (exit 3)\n"
        " Window prune (2026-10-17; with --depth0 / --kappa-min*; the direct-B window test of window_core.h on each graph's\n"
        " rows and pair table; see the comment above g_wp_d in the source):\n"
        "  --window-prune D1,D2,..: window cases d (vertex v of degree d, B = its non-neighbourhood); a graph of size k\n"
        "                        is dropped when every case it applies to (k <= N - 1 - d) fails d : k+d+1-L : L-1\n"
        "  --window-order N: the target order N (required with --window-prune)\n"
        "  --window-L L: every target vertex has at most L - 1 neighbours and non-neighbours (default 20)\n"
        "  --window-hi H: cap the window's upper degree bound at H (min(L - 1, H); 2026-11-02)\n"
        "  --window-lo LO: every target vertex has >= LO neighbours: final lower bound max(N - L, LO) (2026-11-23)\n"
        "  --window-prune-from K: test sizes >= K only\n"
        "  --window-node-limit X: the window search's node limit (default 1e5; over it = UNKNOWN = kept)\n"
        "  --window-triple / --window-quad / --window-struct / --window-struct-root / --window-struct-root-fast:\n"
        "                        pool_filter's --triple-prop / --quad-window / --struct-test / --struct-root /\n"
        "                        --struct-root-fast inside the window test\n"
        "  --window-seeds: window-test the input graphs too; --window-all-cases: test every case (no stop at a PASS)\n"
        "  --window-nested: refuted(d) implies refuted(d') for d < d' at the same order; test the smallest case\n"
        "  --window-extremal: case d tests d:n:d at order n (extremal vertex; 2026-11-15); refuses --window-nested / -L / -hi,\n"
        "      needs --window-all-cases with several cases, thresholds <= the smallest applicable case\n"
        "  --window-row-order degree: rows sorted with vertices in degree order (search order only)\n"
        "  --window-end-node-limit X: the node limit at a case's final order (the end check)\n"
        "  --window-end-deletions / --window-end-deletion-node-limit X: retry an UNKNOWN end check on the deletions\n"
        "  --window-case-table FILE / --window-case-table-bin FILE / --window-case-table-save FILE: refuted cases of\n"
        "                        order-k graphs (a --window-log file or its binary snapshot) passed to their extensions\n"
        "  --window-case-table-family L=<L>[,hi=<H>] | extremal: the window family a text table / WTBIN01 snapshot was made in\n"
        "                        (required with those; saved into WTBIN02; refused unless looser than the run's window)\n"
        "  --window-table-subgraphs [MAX]: OR in the refuted cases of every table-order induced subgraph\n"
        "  --window-log FILE|@out / --window-log-every K / --window-log-compact: record the window decisions\n",
        prog);
    exit(1);
}

int main(int argc, char **argv) {
    if (argc < 5) usage(argv[0]);

    int k = atoi(argv[1]);
    const char *wt_save_fn = NULL;   /* --window-case-table-save */
    const char *infile  = argv[2];
    const char *outbase = argv[3];

    int end_n                 = 0;
    int save_from             = -1;
    int n_threads             = 0;
    int central_edges         = 0;
    int max_k_to              = -1;  /* -1 = apply --max-k everywhere */
    /* Complement-pairing assumes the forbidden-pattern check is
     * complement-symmetric, which only holds when omega == alpha (see
     * commit history); default OFF, opt in with --complement-pruning,
     * and only when degree-bound pruning is also off (the default --
     * see the --degree-bound rejection check below). */
    int no_complement_pruning = 1;
    int skip_canonical_parent = 0;
    int log_progress          = 0;  /* default: no progress logging */
    int omega = -1;  /* mandatory: has_K(n-1) clique-size bound */
    int alpha = -1;  /* mandatory: has_I(m-1) independent-set-size bound */
    int max_k_given = 0;  /* was --max-k passed? (distinct from g_max_pattern_size's default) */
    /* Both pruning methods default OFF: benchmarking showed neither gives much
     * advantage over plain FAST PATH in the combos tried so far (see commit
     * history / gluing.md). Opt in with --degree-bound / --two-vertex-pruning
     * to compare again for a new omega/alpha combo. */
    int no_degree_bound = 1;         /* default: degree-bound (max_d_non_neigh/max_d_neigh) pruning OFF */
    int cap_deg = -1, cap_nondeg = -1;
    int two_vertex_pruning = 0;      /* default: OFF */
    int complement_pruning_requested = 0;  /* was --complement-pruning passed? */

    for (int i = 4; i < argc; i++) {
        if (strcmp(argv[i], "--to") == 0 && i + 1 < argc)
            end_n = atoi(argv[++i]);
        else if (strcmp(argv[i], "--save-from") == 0 && i + 1 < argc)
            save_from = atoi(argv[++i]);
        else if (strcmp(argv[i], "--threads") == 0 && i + 1 < argc)
            n_threads = atoi(argv[++i]);
        else if (strcmp(argv[i], "--max-k") == 0 && i + 1 < argc) {
            g_max_pattern_size = atoi(argv[++i]);
            max_k_given = 1;
        }
        else if (strcmp(argv[i], "--forbid") == 0 && i + 1 < argc) {
            FILE *ff = fopen(argv[++i], "r");
            if (!ff) { fprintf(stderr, "--forbid: cannot open %s\n", argv[i]); exit(1); }
            char fl[64]; int nf = 0;
            while (fgets(fl, sizeof fl, ff)) { fl[strcspn(fl, "\r\n ")] = 0; if (fl[0]) { forbid_add_graph(fl); nf++; } }
            fclose(ff);
            fprintf(stderr, "  --forbid: %d extra forbidden induced subgraph(s) from %s\n", nf, argv[i]);
        }
        else if (strcmp(argv[i], "--max-to") == 0 && i + 1 < argc)
            max_k_to = atoi(argv[++i]);
        else if (strcmp(argv[i], "--central-edges") == 0)
            central_edges = 1;
        else if (strcmp(argv[i], "--no-complement-pruning") == 0)
            no_complement_pruning = 1;
        else if (strcmp(argv[i], "--complement-pruning") == 0) {
            no_complement_pruning = 0;
            complement_pruning_requested = 1;
        }
        else if (strcmp(argv[i], "--skip-canonical-parent") == 0)
            skip_canonical_parent = 1;
        else if (strcmp(argv[i], "--no-min-degree-filter") == 0)
            g_min_degree_filter = 0;
        else if (strcmp(argv[i], "--skip-base-check") == 0)
            ; /* ignored */
        else if (strcmp(argv[i], "--log-progress") == 0)
            log_progress = 1;
        else if (strcmp(argv[i], "--omega") == 0 && i + 1 < argc)
            omega = atoi(argv[++i]);
        else if (strcmp(argv[i], "--alpha") == 0 && i + 1 < argc)
            alpha = atoi(argv[++i]);
        else if (strcmp(argv[i], "--no-degree-bound") == 0)
            no_degree_bound = 1;
        else if (strcmp(argv[i], "--degree-bound") == 0)
            no_degree_bound = 0;
        else if (strcmp(argv[i], "--max-deg") == 0 && i + 1 < argc)
            cap_deg = atoi(argv[++i]);
        else if (strcmp(argv[i], "--max-nondeg") == 0 && i + 1 < argc)
            cap_nondeg = atoi(argv[++i]);
        else if (strcmp(argv[i], "--two-vertex-pruning") == 0)
            two_vertex_pruning = 1;
        else if (strcmp(argv[i], "--track-stats") == 0)
            g_track_stats = true;
        else if (strcmp(argv[i], "--depth0") == 0)
            g_d0 = 1;
        else if (strcmp(argv[i], "--prune-depth0") == 0)
            g_d0 = 1, g_d0_prune = 1;
        else if (strcmp(argv[i], "--no-masks") == 0)
            g_d0_nomasks = 1;
        else if (strcmp(argv[i], "--kappa-min") == 0 && i + 1 < argc)
            g_d0 = 1, g_kappa_min = atoi(argv[++i]);
        else if (strcmp(argv[i], "--kappa-min-at") == 0 && i + 1 < argc) {
            g_d0 = 1; if (!g_kappa_min) g_kappa_min = -1;          /* -1: only sizes listed */
            char *spec = argv[++i];
            for (char *tok = strtok(spec, ","); tok; tok = strtok(NULL, ",")) {
                int sz, t;
                if (sscanf(tok, "%d:%d", &sz, &t) != 2 || sz < 1 || sz > MAX_VERTICES || t < 1) {
                    fprintf(stderr, "--kappa-min-at: bad entry '%s' (want SIZE:T,...)\n", tok); return 1; }
                g_kmin_out[sz] = t;
            }
        }
        else if (strcmp(argv[i], "--kappa-incremental-from") == 0 && i + 1 < argc) {
            g_kinc_from = atoi(argv[++i]);
            if (g_kinc_from < 1) { fprintf(stderr, "--kappa-incremental-from: want a size >= 1\n"); return 1; }
        }
        else if (strcmp(argv[i], "--check-incremental") == 0)
            g_kinc_check = 1;
        else if (strcmp(argv[i], "--kappa-colour-clique") == 0)
            g_kc_colclique = 1;
        else if (strcmp(argv[i], "--window-prune") == 0 && i + 1 < argc) {
            for (char *q = strtok(argv[++i], ","); q; q = strtok(NULL, ",")) {
                if (g_wp_nd == 8 || atoi(q) < 1) { fprintf(stderr, "--window-prune: want up to 8 degrees >= 1\n"); return 1; }
                g_wp_d[g_wp_nd++] = atoi(q); } }
        else if (strcmp(argv[i], "--window-order") == 0 && i + 1 < argc) g_wp_N = atoi(argv[++i]);
        else if (strcmp(argv[i], "--window-prune-from") == 0 && i + 1 < argc) g_wp_from = atoi(argv[++i]);
        else if (strcmp(argv[i], "--window-L") == 0 && i + 1 < argc) { g_wp_L = atoi(argv[++i]); g_wp_L_set = 1; }
        else if (strcmp(argv[i], "--window-extremal") == 0) g_wp_ext = 1;
        else if (strcmp(argv[i], "--window-hi") == 0 && i + 1 < argc) g_wp_hi = atoi(argv[++i]);
        else if (strcmp(argv[i], "--window-lo") == 0 && i + 1 < argc) g_wp_lo = atoi(argv[++i]);
        else if (strcmp(argv[i], "--window-node-limit") == 0 && i + 1 < argc) g_wp_nl = atol(argv[++i]);
        else if (strcmp(argv[i], "--window-triple") == 0) g_wp_triple = 1;
        else if (strcmp(argv[i], "--window-quad") == 0) g_wp_quad = g_wp_triple = 1;     /* pool_filter --quad-window */
        else if (strcmp(argv[i], "--window-struct") == 0) g_wp_struct = g_wp_triple = 1; /* pool_filter --struct-test */
        else if (strcmp(argv[i], "--window-struct-root") == 0) g_wp_sroot = g_wp_triple = 1; /* pool_filter --struct-root */
        else if (strcmp(argv[i], "--window-struct-root-fast") == 0) g_wp_sroot = g_wp_triple = g_wp_srfast = 1; /* pool_filter --struct-root-fast */
        else if (strcmp(argv[i], "--window-log-compact") == 0) g_wp_compact = 1;
        else if (strcmp(argv[i], "--window-log") == 0 && i + 1 < argc) {
            if (strcmp(argv[++i], "@out") == 0) g_wp_log_inline = 1;   /* into the main output, set after it is opened */
            else { g_wp_log = fopen(argv[i], "w"); if (!g_wp_log) { fprintf(stderr, "cannot write %s\n", argv[i]); return 1; } } }
        else if (strcmp(argv[i], "--window-log-every") == 0 && i + 1 < argc) g_wp_log_every = atol(argv[++i]);
        else if (strcmp(argv[i], "--window-seeds") == 0) g_wp_seeds = 1;
        else if (strcmp(argv[i], "--window-all-cases") == 0) g_wp_all = 1;
        else if (strcmp(argv[i], "--window-nested") == 0) g_wp_nested = 1;
        else if (strcmp(argv[i], "--window-end-node-limit") == 0 && i + 1 < argc) g_wp_end_nl = atol(argv[++i]);
        else if (strcmp(argv[i], "--window-row-order") == 0 && i + 1 < argc) {
            if (strcmp(argv[++i], "degree") == 0) g_wp_roworder = 1;
            else if (strcmp(argv[i], "generated") == 0) g_wp_roworder = 0;
            else { fprintf(stderr, "--window-row-order: degree or generated\n"); return 1; } }
        else if (strcmp(argv[i], "--window-end-deletions") == 0) g_wp_end_dels = 1;
        else if (strcmp(argv[i], "--window-table-subgraphs") == 0) {
            g_wp_subgraphs = 1;
            if (i + 1 < argc && argv[i + 1][0] >= '0' && argv[i + 1][0] <= '9') g_wp_sub_max = atoi(argv[++i]); }
        else if (strcmp(argv[i], "--window-end-deletion-node-limit") == 0 && i + 1 < argc) g_wp_enddel_nl = atol(argv[++i]);
        else if (strcmp(argv[i], "--window-case-table") == 0 && i + 1 < argc) wt_load(argv[++i]);
        else if (strcmp(argv[i], "--window-case-table-bin") == 0 && i + 1 < argc) wt_map(argv[++i]);
        else if (strcmp(argv[i], "--window-case-table-save") == 0 && i + 1 < argc) wt_save_fn = argv[++i];
        else if (strcmp(argv[i], "--window-case-table-family") == 0 && i + 1 < argc) {
            const char *s = argv[++i]; int L = 0, H = 0;
            if (strcmp(s, "extremal") == 0) { g_wtf_ext = 1; g_wtf_L = 0; g_wtf_hi = 0; }
            else if ((sscanf(s, "L=%d,hi=%d", &L, &H) == 2 && H > 0) || (sscanf(s, "L=%d", &L) == 1 && !strchr(s, ','))) {
                if (L < 2 || L > 64) { fprintf(stderr, "--window-case-table-family: bad L in %s\n", s); return 1; }
                g_wtf_ext = 0; g_wtf_L = L; g_wtf_hi = H; }
            else { fprintf(stderr, "--window-case-table-family: want L=<L>[,hi=<H>] or extremal, got %s\n", s); return 1; } }
        else if (strcmp(argv[i], "--check-d0") == 0)
            g_d0_check = 1;
        else if (strcmp(argv[i], "--kappa-mu-cap") == 0 && i + 1 < argc) {
            g_kmucap = atoi(argv[++i]);
            if (g_kmucap < 1 || g_kmucap > 30) { fprintf(stderr, "--kappa-mu-cap must be in 1..30\n"); return 1; } }
        else if (strcmp(argv[i], "--kappa-cap") == 0 && i + 1 < argc) {
            g_kcap[0] = atoi(argv[++i]); g_kcap_any = 1;    /* [0]: default for sizes not in --kappa-cap-at */
            if (g_kcap[0] < 1) { fprintf(stderr, "--kappa-cap: want C >= 1\n"); return 1; }
        }
        else if (strcmp(argv[i], "--kappa-cap-at") == 0 && i + 1 < argc) {
            char *spec = argv[++i];
            for (char *tok = strtok(spec, ","); tok; tok = strtok(NULL, ",")) {
                int sz, c;
                if (sscanf(tok, "%d:%d", &sz, &c) != 2 || sz < 1 || sz > MAX_VERTICES || c < 1) {
                    fprintf(stderr, "--kappa-cap-at: bad entry '%s' (want SIZE:C,...)\n", tok); return 1; }
                g_kcap[sz] = c; g_kcap_any = 1;
            }
        }
        else if (strcmp(argv[i], "--kappa-prune-from") == 0 && i + 1 < argc)
            g_kappa_prune_from = atoi(argv[++i]);
        else if (strcmp(argv[i], "--gpu") == 0) {
#ifdef KC_GPU
            g_kc_gpu = 1;
            if (kgpu_devices() <= 0) { fprintf(stderr, "--gpu: no CUDA device\n"); return 1; }
#else
            fprintf(stderr, "--gpu: this binary was built without CUDA (-DKC_GPU)\n"); return 1;
#endif
        }
        else if (strcmp(argv[i], "--no-bulk-compat") == 0)
            g_kc_no_bulk = 1;
        else if (strcmp(argv[i], "--check-compat") == 0)
            g_kc_check = 1;
        else { fprintf(stderr, "Unknown option: %s\n", argv[i]); usage(argv[0]); }
    }

    if (end_n <= 0) { fprintf(stderr, "--to M is required\n"); usage(argv[0]); }
    if (wt_save_fn) { wt_save(wt_save_fn); return 0; }   /* --window-case-table-save: write the snapshot, nothing else */
    if (omega < 0) { fprintf(stderr, "--omega n is required\n"); usage(argv[0]); }
    if (alpha < 0) { fprintf(stderr, "--alpha m is required\n"); usage(argv[0]); }
    if (save_from < 0) save_from = end_n;
    if (g_kappa_prune_from && !g_kappa_min) { fprintf(stderr, "--kappa-prune-from needs --kappa-min\n"); return 1; }
    if (g_wp_nd && (!g_kappa_min || !g_kappa_prune_from || !g_wp_N)) {
        fprintf(stderr, "--window-prune needs --kappa-min / --kappa-min-at with --kappa-prune-from, and --window-order\n"); return 1; }
    if ((g_wp_seeds || g_wp_all || g_wt_key) && !g_wp_nd) {
        fprintf(stderr, "--window-seeds / --window-all-cases / --window-case-table need --window-prune\n"); return 1; }
    for (int q = 0; q < g_wp_nd; q++) if (g_wp_d[q] >= 32) { fprintf(stderr, "--window-prune: degrees < 32 wanted\n"); return 1; }
    for (int q = 0; q < g_wp_nd; q++) if (g_wp_d[q] < g_wp_d[g_wp_qmin]) g_wp_qmin = q;
    if (g_wp_nested && !g_wp_nd) { fprintf(stderr, "--window-nested needs --window-prune\n"); return 1; }
    if (g_wp_lo) {   /* --window-lo guards (2026-11-23) */
        int hi = g_wp_L - 1; if (g_wp_hi > 0 && g_wp_hi < hi) hi = g_wp_hi;
        if (!g_wp_nd || g_wp_lo < 0) { fprintf(stderr, "--window-lo needs --window-prune and LO >= 1\n"); return 1; }
        if (g_wp_ext || g_wp_nested || g_wt_key || wt_save_fn) {
            fprintf(stderr, "--window-lo: refused with --window-extremal / --window-nested / --window-case-table* (they know only L and hi)\n"); return 1; }
        if (g_wp_lo > hi) { fprintf(stderr, "--window-lo %d above the window's upper bound %d: every graph would be refuted\n", g_wp_lo, hi); return 1; }
    }
    if (g_wp_ext) {   /* --window-extremal guards (B1) */
        if (!g_wp_nd) { fprintf(stderr, "--window-extremal needs --window-prune\n"); return 1; }
        if (g_wp_nested || g_wp_L_set || g_wp_hi) { fprintf(stderr, "--window-extremal: refused with --window-nested / --window-L / --window-hi (no nesting; its windows replace L and hi)\n"); return 1; }
        if (g_wp_nd > 1 && !g_wp_all) { fprintf(stderr, "--window-extremal with several cases needs --window-all-cases\n"); return 1; }
    } else if (g_wp_nd) {   /* guard 2 in the global family: hi = min(L - 1, H) must be >= every case */
        int hi = g_wp_L - 1; if (g_wp_hi > 0 && g_wp_hi < hi) hi = g_wp_hi;
        for (int q = 0; q < g_wp_nd; q++) if (g_wp_d[q] > hi) {
            fprintf(stderr, "--window-prune: case %d exceeds the window's upper bound %d (min(L - 1, --window-hi)): the vertex itself would violate it\n", g_wp_d[q], hi); return 1; }
    }
    if (g_wt_key) {   /* case-table family guard (S5b; see g_wt_L): looser -> tighter only */
        int tL, thi, text;
        if (!wt_family(&tL, &thi, &text)) {
            fprintf(stderr, "--window-case-table: the table's window family is unknown (text table or WTBIN01 snapshot) -- give --window-case-table-family L=<L>[,hi=<H>] | extremal\n"); return 1; }
        if (text && !g_wp_ext) { fprintf(stderr, "--window-case-table: an extremal-family table (d:k:d) does not transfer to a global-family run\n"); return 1; }
        if (!text && !g_wp_ext) {
            int thie = tL - 1; if (thi > 0 && thi < thie) thie = thi;
            int rhie = g_wp_L - 1; if (g_wp_hi > 0 && g_wp_hi < rhie) rhie = g_wp_hi;
            if (tL < g_wp_L || thie < rhie) {
                fprintf(stderr, "--window-case-table: table family L=%d hi=%d is tighter than the run's L=%d hi=%d (refutations transfer only looser -> tighter)\n", tL, thie, g_wp_L, rhie); return 1; } }
        if (!text && g_wp_ext) {   /* d : k : d lies inside d : k+d+1-L_t : hi_t iff d <= hi_t for every case */
            int thie = tL - 1; if (thi > 0 && thi < thie) thie = thi;
            for (int q = 0; q < g_wp_nd; q++) if (g_wp_d[q] > thie) {
                fprintf(stderr, "--window-case-table: case %d exceeds the table family's upper bound %d\n", g_wp_d[q], thie); return 1; } }
    }
    if (g_kcap_any && !g_kappa_min) { fprintf(stderr, "--kappa-cap needs --kappa-min or --kappa-min-at\n"); return 1; }
    if (g_kappa_min) {
        for (int n = 1; n <= end_n; n++)
            if (!g_kmin_out[n] && g_kappa_min > 0) g_kmin_out[n] = g_kappa_min;   /* --kappa-min default */
        int run = 0;                                    /* smallest threshold of written sizes >= n */
        for (int n = end_n; n >= 1; n--) {
            if (n >= save_from) {
                int t = g_kmin_out[n];                  /* 0: size n written regardless -> no pruning below */
                run = (n == end_n) ? t : (t < run ? t : run);
            }
            g_kmin_prune[n] = run;
        }
        for (int n = 1; n <= MAX_VERTICES; n++) if (!g_kcap[n]) g_kcap[n] = g_kcap[0];
        for (int n = 1; n <= end_n; n++) {
            int wr = n >= save_from ? g_kmin_out[n] : 0;                                   /* thresholds kappa decides */
            int pr = (g_kappa_prune_from && n >= g_kappa_prune_from) ? g_kmin_prune[n] : 0;  /* at size n (see the caller) */
            int need = wr > pr ? wr : pr;
            if (g_kcap[n] && g_kcap[n] < need) {
                fprintf(stderr, "--kappa-cap: cap %d at size %d is below its threshold %d\n", g_kcap[n], n, need); return 1; }
        }
        fprintf(stderr, "  kappa thresholds (size:write/prune):");
        for (int n = save_from < 1 ? 1 : save_from; n <= end_n; n++) fprintf(stderr, " %d:%d/%d", n, g_kmin_out[n], g_kmin_prune[n]);
        if (g_kappa_prune_from) fprintf(stderr, "  (pruning from size %d)", g_kappa_prune_from);
        fprintf(stderr, "\n");
        /* thresholds <= the smallest case applicable at o: kappa < t refutes exactly the cases d >= t, so dropping a graph for
         * kappa < t with a smaller case d < t still open is unsound. Under --window-extremal since B1 (2026-11-15); in every
         * window family since 2026-11-17 (Fable T29-combo S5a: T30's 11:15,... copied to the L = 18 cases 14,16 was silent). */
        if (g_wp_nd) for (int o = 1; o <= end_n; o++) {
            int dmin = 1 << 20; for (int q = 0; q < g_wp_nd; q++) if (o <= g_wp_N - 1 - g_wp_d[q] && g_wp_d[q] < dmin) dmin = g_wp_d[q];
            int wr = o >= save_from ? g_kmin_out[o] : 0, pr = (g_kappa_prune_from && o >= g_kappa_prune_from) ? g_kmin_prune[o] : 0;
            int t = wr > pr ? wr : pr;
            if (dmin < (1 << 20) && t > dmin) {
                fprintf(stderr, "%s: kappa threshold %d at order %d exceeds the smallest case %d applicable there\n",
                        g_wp_ext ? "--window-extremal" : "--window-prune", t, o, dmin); return 1; } }
        if (g_kcap_any) {
            fprintf(stderr, "  kappa caps (size:cap):");
            for (int n = save_from < 1 ? 1 : save_from; n <= end_n; n++) fprintf(stderr, " %d:%d", n, g_kcap[n]);
            fprintf(stderr, "\n");
        }
    }
    if (g_d0) {
        g_d0_omega = omega; g_d0_alpha_t = alpha + 1; g_d0_k = k;
        g_d0_maxreg = max_k_given ? g_max_pattern_size : (1 << 20);
        int s0 = (k % 2 == 0) ? k : k + 1;                    /* smallest even forbidden size >= k */
        if (s0 < 4) s0 = 4;
        g_d0_match = (s0 <= g_d0_maxreg) ? (s0 - 2) / 2 : -1;  /* -1: no 1-regular forbidden set */
        if (g_d0_match < 0) g_d0_match = 1 << 20;               /* never matches */
        if (!no_complement_pruning || max_k_to > 0 || alpha > k - 1 || omega < 3 || end_n > KC_MAXN - 3) {
            fprintf(stderr, "--depth0 needs --no-complement-pruning (default), no --max-to, alpha <= k-1, "
                            "omega >= 3 and --to <= %d\n", KC_MAXN - 3);
            return 1;
        }
    }

    if (g_min_degree_filter && skip_canonical_parent)
        fprintf(stderr, "min-degree candidate filter: off (--skip-canonical-parent).\n");
    else if (!g_min_degree_filter)
        fprintf(stderr, "min-degree candidate filter: off (--no-min-degree-filter).\n");

    /* Complement-pairing (see the struct/edge-count/recursion sites gated on
     * no_complement_pruning) assumes the forbidden-pattern check is
     * complement-symmetric. That assumption -- and the degree-bound pruning
     * below -- have only been confirmed correct for omega == alpha; for
     * omega != alpha both independently under-count unless disabled. Since
     * we can't yet tell the two cases apart automatically, complement
     * pruning is only permitted when degree-bound pruning is also off
     * (the default -- this only rejects if --degree-bound was explicitly
     * requested alongside --complement-pruning). */
    if (complement_pruning_requested && !no_degree_bound) {
        fprintf(stderr, "--complement-pruning requires degree-bound pruning to stay off: "
                        "complement pairing is not confirmed correct together with "
                        "degree-bound pruning (both currently under-count for omega != "
                        "alpha). Drop --degree-bound.\n");
        usage(argv[0]);
    }

    /* max_d_non_neigh/max_d_neigh replace the old compile-time MAX_D/MAX_D_NEIGH
     * constants -- looked up from Tk(k, omega, alpha, max_k) since they now
     * depend on the (mandatory) --omega/--alpha flags and on whether
     * --max-k was passed at all (a distinct Tk entry from any specific
     * --max-k value). Default OFF (no_degree_bound defaults to 1): the lookup
     * is skipped entirely and FAST PATH runs unconditionally (no degree-based
     * pruning at all) unless --degree-bound is passed -- benchmarking found
     * little to no advantage over plain FAST PATH; see gluing/gluing.md.
     *
     * Which Tk(...) feeds which bound (fixed 2026-08-27; was swapped before,
     * silently under-counting whenever omega != alpha -- verified against
     * all six known Tk table entries, see commit history):
     *
     * The new vertex v splits the candidate's existing vertices into a
     * neighbourhood N (the vertices v connects to) and an anti-neighbourhood
     * N-bar (the vertices v doesn't connect to). We want the result to stay
     * K_omega-free, so N -- which together with v would form K_omega if it
     * contained K_(omega-1) -- must not contain K_(omega-1). We've already
     * worked out the Tk value at which that becomes inevitable, so we can
     * immediately ban any N of size Tk(omega-1, alpha) or greater, without
     * even running has_K on it:
     *
     * N is a subset of the parent, which is already known I_alpha-free, so N
     * inherits I_alpha-freeness for free. By the Ramsey pigeonhole, once
     * |N| >= Tk(omega-1, alpha) a set that size can no longer stay both
     * I_alpha-free and K_(omega-1)-free -- and since it's forced to stay
     * I_alpha-free (inherited), it's forced to contain K_(omega-1) instead,
     * guaranteeing has_K would return true. Hence
     * max_d_neigh = Tk(omega-1, alpha) - 1, and any candidate with
     * d1 > max_d_neigh is banned outright.
     *
     * A symmetric argument bans N-bar of size Tk(omega, alpha-1) or greater
     * (avoiding I_alpha instead of K_omega): N-bar is a subset of the
     * parent, so it inherits K_omega-freeness for free. Once
     * |N-bar| >= Tk(omega, alpha-1) it can no longer stay both K_omega-free
     * and I_(alpha-1)-free, so (being forced K_omega-free by inheritance)
     * it's forced to contain I_(alpha-1) instead, guaranteeing has_I would
     * return true. Hence max_d_non_neigh = Tk(omega, alpha-1) - 1, and any
     * candidate with (n - d1) > max_d_non_neigh is banned outright. */
    int max_d_non_neigh, max_d_neigh;
    if (no_degree_bound) {
        fprintf(stderr, "running FAST PATH unconditionally (no single-vertex degree-based "
                        "pruning; pass --degree-bound to enable it).\n");
        max_d_non_neigh = INT_MAX;
        max_d_neigh = INT_MAX;
    } else {
        int tk_max_k = max_k_given ? g_max_pattern_size : TK_NO_MAX_K;
        int t_for_neigh     = Tk(k, omega - 1, alpha,     tk_max_k);
        int t_for_non_neigh = Tk(k, omega,     alpha - 1, tk_max_k);
        if (t_for_neigh == TK_NOT_FOUND || t_for_non_neigh == TK_NOT_FOUND) {
            if (max_k_given)
                fprintf(stderr, "Tk not defined for k=%d omega=%d alpha=%d max_k=%d -- "
                                "no known degree bound, running FAST PATH unconditionally "
                                "(no degree-based pruning).\n", k, omega, alpha, g_max_pattern_size);
            else
                fprintf(stderr, "Tk not defined for k=%d omega=%d alpha=%d (no max_k) -- "
                                "no known degree bound, running FAST PATH unconditionally "
                                "(no degree-based pruning).\n", k, omega, alpha);
            max_d_non_neigh = INT_MAX;
            max_d_neigh = INT_MAX;
        } else {
            max_d_neigh     = t_for_neigh - 1;
            max_d_non_neigh = t_for_non_neigh - 1;
        }
    }

    if (cap_deg >= 0 || cap_nondeg >= 0) {
        if (cap_deg < 0 || cap_nondeg < 0) { fprintf(stderr, "--max-deg and --max-nondeg must be given together\n"); return 1; }
        if (complement_pruning_requested) { fprintf(stderr, "--max-deg/--max-nondeg not supported with --complement-pruning\n"); return 1; }
        max_d_neigh = cap_deg; max_d_non_neigh = cap_nondeg; g_cap_override = 1;
        fprintf(stderr, "  degree caps override: every vertex degree <= %d, non-degree <= %d (new AND existing vertices)\n", cap_deg, cap_nondeg);
    }

    /* Two-vertex neighbourhood pruning (--two-vertex-pruning, default off):
     * a second, independent degree-bound method -- see the derivation
     * comment above two_vertex_pruned() near has_K/has_I. Each of the
     * three limits is looked up separately; a missing Tk() entry leaves
     * just that limit unbounded (INT_MAX) rather than disabling the whole
     * method, since the other two sub-checks may still be well-defined. */
    TwoVertexBound tv = { 0, INT_MAX, INT_MAX, INT_MAX, INT_MAX, INT_MAX, INT_MAX, INT_MAX };
    if (two_vertex_pruning) {
        tv.enabled = 1;
        int tk_max_k = max_k_given ? g_max_pattern_size : TK_NO_MAX_K;
        int t_a = Tk(k, omega - 2, alpha,     tk_max_k);
        int t_b = Tk(k, omega - 1, alpha - 1, tk_max_k);
        int t_c = Tk(k, omega,     alpha - 2, tk_max_k);
        const char *mk_desc = max_k_given ? "" : " (no max_k)";
        if (t_a == TK_NOT_FOUND)
            fprintf(stderr, "Tk not defined for k=%d omega=%d alpha=%d%s -- "
                            "two-vertex limit_a unbounded\n", k, omega - 2, alpha, mk_desc);
        else
            tv.limit_a = t_a - 1;
        if (t_b == TK_NOT_FOUND)
            fprintf(stderr, "Tk not defined for k=%d omega=%d alpha=%d%s -- "
                            "two-vertex limit_b unbounded\n", k, omega - 1, alpha - 1, mk_desc);
        else
            tv.limit_b = t_b - 1;
        if (t_c == TK_NOT_FOUND)
            fprintf(stderr, "Tk not defined for k=%d omega=%d alpha=%d%s -- "
                            "two-vertex limit_c unbounded\n", k, omega, alpha - 2, mk_desc);
        else
            tv.limit_c = t_c - 1;
        /* gate_a/gate_c: the true activation threshold is limit+1 (A/C's
         * max possible size given n placed vertices is n-1, excluding v
         * itself), tighter than limit_a/limit_c alone -- see the struct
         * comment above two_vertex_pruned(). Guard against INT_MAX+1
         * overflow: an unbounded limit just stays unbounded. */
        tv.gate_a = (tv.limit_a == INT_MAX) ? INT_MAX : tv.limit_a + 1;
        tv.gate_b = (tv.limit_b == INT_MAX) ? INT_MAX : tv.limit_b + 1;
        tv.gate_c = (tv.limit_c == INT_MAX) ? INT_MAX : tv.limit_c + 1;
        tv.min_limit = tv.gate_a;
        if (tv.gate_b < tv.min_limit) tv.min_limit = tv.gate_b;
        if (tv.gate_c < tv.min_limit) tv.min_limit = tv.gate_c;
    }

    fprintf(stderr, "extend_range: k=%d, to=%d, save-from=%d, max-pattern-size=%d%s, SIMD=%s%s%s%s%s\n",
            k, end_n, save_from, g_max_pattern_size,
            max_k_to > 0 ? " (restricted)" : "",
            SIMD_NAME, central_edges ? ", central-edges" : "",
            no_complement_pruning ? ", no-complement-pruning" : "",
            skip_canonical_parent ? ", skip-canonical-parent" : "",
            two_vertex_pruning ? ", two-vertex-pruning" : "");
    if (max_k_to > 0)
        fprintf(stderr, "  max-pattern-size applies up to n=%d; full check beyond\n", max_k_to);
    if (two_vertex_pruning)
        fprintf(stderr, "  two-vertex pruning: limit_a=%d limit_b=%d limit_c=%d "
                        "(gate_a=%d gate_b=%d gate_c=%d, min=%d)\n",
                tv.limit_a, tv.limit_b, tv.limit_c, tv.gate_a, tv.gate_b, tv.gate_c, tv.min_limit);

#ifdef USE_OPENMP
    if (n_threads > 0) omp_set_num_threads(n_threads);
    fprintf(stderr, "  OMP threads: %d\n", omp_get_max_threads());
#endif

    /* Read all input graphs */
    FILE *fin = fopen(infile, "r");
    if (!fin) { perror(infile); exit(1); }

    /* Count lines first */
    int total = 0;
    { char line[4096]; while (fgets(line, sizeof(line), fin)) if (line[0] > ' ') total++; }
    rewind(fin);

    /* Allocate up to 2× total (each graph + its complement). */
    graph **orig_graphs  = malloc(2 * total * sizeof(graph *));
    graph **canon_graphs = malloc(2 * total * sizeof(graph *));
    int    *graph_sizes  = malloc(2 * total * sizeof(int));
    int n_read = 0;

    {
        char line[4096];
        while (fgets(line, sizeof(line), fin)) {
            int len = strlen(line);
            while (len > 0 && (line[len-1]=='\n'||line[len-1]=='\r'||line[len-1]==' ')) len--;
            line[len] = '\0';
            if (len == 0) continue;
            int n;
            graph *g = g6_to_graph(line, &n);
            if (!g) { fprintf(stderr, "Bad g6 line: %s\n", line); continue; }
            graph_sizes[n_read] = n;
            orig_graphs[n_read] = g;
            NautyBuffers *tb = create_nauty_buffers(n);
            graph *gc = calloc(n * M, sizeof(graph));
            canonicalize_graph(g, n, gc, tb);
            canon_graphs[n_read] = gc;
            n_read++;

            /* Reconstruct the full set from lower-form input: enqueue the
             * complement so upper-form canonical parents are covered.
             * Prune eagerly: if comp_edges > (n+1)*n/4 the complement can
             * never produce a lower-form child (recurse_range would return
             * immediately anyway).
             * Skipped in --no-complement-pruning mode: input is used verbatim. */
            int g_edges = 0;
            for (int u = 0; u < n; u++) g_edges += __builtin_popcountl(g[u]);
            g_edges /= 2;
            int comp_edges = n * (n - 1) / 2 - g_edges;
            free_nauty_buffers(tb);
            if (!no_complement_pruning &&
                    comp_edges > n * (n - 1) / 4 && comp_edges <= (n + 1) * n / 4) {
                graph *co = compute_complement(g, n);
                graph *cc = calloc(n * M, sizeof(graph));
                NautyBuffers *tb2 = create_nauty_buffers(n);
                canonicalize_graph(co, n, cc, tb2);
                free_nauty_buffers(tb2);
                if (memcmp(cc, gc, (size_t)n * M * sizeof(set)) != 0) {
                    graph_sizes[n_read] = n;
                    orig_graphs[n_read]  = co;
                    canon_graphs[n_read] = cc;
                    n_read++;
                } else {
                    free(co);
                    free(cc);
                }
            }
        }
    }
    fclose(fin);
    fprintf(stderr, "  Input: %d graphs (lower-form + complements)\n", n_read);

    /* Open output file */
    char outpath[4096];
    snprintf(outpath, sizeof(outpath), "%s.g6", outbase);
    FILE *fout = fopen(outpath, "w");
    if (fout && g_wp_log_inline) g_wp_log = fout;   /* --window-log @out */
    if (!fout) { perror(outpath); exit(1); }

    /* Open log file (only if --log-progress was passed; g_log_file stays
     * NULL otherwise, and the periodic-logging block below is a no-op) */
    if (log_progress) {
        char logpath[4096];
        snprintf(logpath, sizeof(logpath), "%s.log", outbase);
        g_log_file = fopen(logpath, "a");
        if (!g_log_file) { perror(logpath); exit(1); }
        g_last_log_time = time(NULL);
    }


    /* Shared counts array */
    long counts[MAX_VERTICES];
    memset(counts, 0, sizeof(counts));

    time_t t_start = time(NULL);

    #pragma omp parallel for schedule(dynamic, 1) default(none) \
        shared(orig_graphs, canon_graphs, graph_sizes, n_read, end_n, save_from, k, fout, counts, central_edges, max_k_to, no_complement_pruning, skip_canonical_parent, omega, alpha, max_d_non_neigh, max_d_neigh, tv)
    for (int i = 0; i < n_read; i++) {
        DepthStats thread_stats[MAX_VERTICES];
        memset(thread_stats, 0, sizeof(thread_stats));
        process_one_graph(orig_graphs[i], canon_graphs[i],
                          graph_sizes[i], end_n, save_from, k,
                          fout, counts, thread_stats, central_edges, max_k_to,
                          no_complement_pruning, skip_canonical_parent,
                          omega, alpha, max_d_non_neigh, max_d_neigh, &tv);
    }

    /* Write per-size counts to output file so coord.py can aggregate them
     * across all workers and batches into a persistent counts file. */
    for (int n = 1; n <= end_n; n++)
        if (counts[n] > 0)
            fprintf(fout, "COUNT %d %ld\n", n, counts[n]);

    /* --track-stats: STATS lines for every size touched, covering ALL
     * completions (not just size >= save_from). worker.py pulls these out
     * separately from graph-result lines the same way it already does for
     * COUNT lines. See track_stats_plan.md / stats_common.h. */
    if (g_track_stats) {
        for (int n = 1; n <= end_n; n++) {
            for (int o = 0; o <= n; o++)
                if (g_omega_hist[n][o] > 0)
                    fprintf(fout, "STATS %d omega %d %ld\n", n, o, g_omega_hist[n][o]);

            if (g_quint_hist[n]) {
                for (int bidx = 0; bidx < STATS_HASH_BUCKETS; bidx++)
                    for (QuintEntry *e = g_quint_hist[n][bidx]; e; e = e->next)
                        fprintf(fout, "STATS %d quint %d %d %d %d %d %ld\n",
                                n, e->omega, e->alpha, e->mindeg, e->maxdeg, e->edges, e->count);
            }
            if (g_selfcomp_quad_hist[n]) {
                for (int bidx = 0; bidx < STATS_HASH_BUCKETS; bidx++)
                    for (QuadEntry *e = g_selfcomp_quad_hist[n][bidx]; e; e = e->next)
                        fprintf(fout, "STATS %d selfcomp_quad %d %d %d %d %ld\n",
                                n, e->omega, e->alpha, e->mindeg, e->maxdeg, e->count);
            }
        }
    }

    /* Unconditional completion marker -- see src/extend_bipartite_fixed.c for
     * why (COUNT lines alone can't tell a genuinely-empty result apart from
     * one where the process died before finishing; see also the OOM-truncated
     * batches incident, gluing/JOURNAL.md 2026-08-29, and the analogous
     * bipartite incident, work/bipartite/B4_strategy.md 2026-08-27). */
    if (g_d0) {   /* STATS lines (worker.py keeps them apart from graph lines) */
        for (int n = 1; n <= end_n; n++) {
            if (g_d0_count[n]) {   /* "STATS size tag [key...] count": keyless counters merge by summing */
                fprintf(fout, "STATS %d depth0_checked %ld\n", n, g_d0_count[n]);
                fprintf(fout, "STATS %d depth0_mask %ld\n", n, g_d0_survive[n]);
            }
            for (int kk = 0; kk < 64; kk++)
                if (g_kappa_hist[n][kk]) fprintf(fout, "STATS %d kappa %d %ld\n", n, kk, g_kappa_hist[n][kk]);
            if (g_kappa_limit_hits[n]) fprintf(fout, "STATS %d kappa_limit %ld\n", n, g_kappa_limit_hits[n]);
            if (g_kappa_capped[n]) fprintf(fout, "STATS %d kappa_capped %ld\n", n, g_kappa_capped[n]);
            if (g_kinc_pref[n]) fprintf(fout, "STATS %d kappa_prefiltered %ld\n", n, g_kinc_pref[n]);
        }
    }
    fprintf(fout, "DONE %d\n", n_read);
    fclose(fout);

#ifdef TV_STATS
    if (two_vertex_pruning)
        fprintf(stderr, "  two-vertex stats: calls=%ld rejects=%ld max_a=%d max_b=%d max_c=%d "
                        "(limit_a=%d limit_b=%d limit_c=%d)\n",
                g_tv_calls, g_tv_rejects, g_tv_max_a, g_tv_max_b, g_tv_max_c,
                tv.limit_a, tv.limit_b, tv.limit_c);
#endif

    time_t elapsed = time(NULL) - t_start;

    fprintf(stderr, "\nPer-depth timing (seconds):\n");
    fprintf(stderr, "  %4s  %10s  %10s  %10s\n", "n", "pattern", "filter", "post-pass");
    for (int n = 1; n <= end_n; n++) {
        if (g_pattern_time_by_n[n] > 0 || g_filter_time_by_n[n] > 0 ||
                g_post_pass_time_by_n[n] > 0)
            fprintf(stderr, "  %4d  %10.3f  %10.3f  %10.3f\n",
                    n, g_pattern_time_by_n[n], g_filter_time_by_n[n],
                    g_post_pass_time_by_n[n]);
    }

    fprintf(stderr, "\nCounts by size:\n");
    for (int n = 1; n <= end_n; n++)
        if (counts[n] > 0)
            fprintf(stderr, "  size %d: %ld\n", n, counts[n]);
    if (g_d0) {
        fprintf(stderr, "\nDepth-0 (target omega=%d alpha=%d, matching %d):  size: graphs checked, with a mask%s\n",
                g_d0_omega, g_d0_alpha_t, g_d0_match, g_kappa_min ? "; kappa histogram of those computed" : "");
        for (int n = 1; n <= end_n; n++) {
            if (!g_d0_count[n]) continue;
            fprintf(stderr, "  size %d: %ld, %ld", n, g_d0_count[n], g_d0_survive[n]);
            for (int kk = 0; kk < 64; kk++) if (g_kappa_hist[n][kk]) fprintf(stderr, "  k%d:%ld", kk, g_kappa_hist[n][kk]);
            if (g_kappa_limit_hits[n]) fprintf(stderr, "  (node-limit %ld)", g_kappa_limit_hits[n]);
            if (g_kappa_capped[n]) fprintf(stderr, "  (capped at %d: %ld)", g_kcap[n], g_kappa_capped[n]);
            if (g_kinc_from && (g_kinc_pref[n] || g_kinc_incr[n] || g_kinc_full[n]))
                fprintf(stderr, "  (tables: %ld incremental, %ld full; %ld prefiltered)", g_kinc_incr[n], g_kinc_full[n], g_kinc_pref[n]);
            fprintf(stderr, "\n");
        }
        fprintf(stderr, "  depth-0 time %.1fs, kappa time %.1fs (summed over threads)\n", g_d0_time, g_kappa_time);
        if (g_kappa_min || g_wp_nd)   /* 2026-11-14 twin-cap guard: decisions not made because a row weight hit the cap */
            fprintf(stderr, "Twin-cap guard: %ld K refutations, %ld kappa-threshold drops, %ld prefilter drops not made (a twin weight at the cap)\n",
                    g_twincap_k_skip, g_twincap_kmin_skip, g_twincap_kinc_skip);
        if (g_wp_nd) { fprintf(stderr, "Window prune (order %d, L %d, hi %d,", g_wp_N, g_wp_L, g_wp_hi > 0 && g_wp_hi < g_wp_L - 1 ? g_wp_hi : g_wp_L - 1);
            if (g_wp_lo) fprintf(stderr, " lo %d,", g_wp_lo);
            fprintf(stderr, " cases");
            for (int q = 0; q < g_wp_nd; q++) fprintf(stderr, " %d", g_wp_d[q]);
            fprintf(stderr, "%s, node limit %ld):  size: tested, pruned, unknown\n", g_wp_triple ? (g_wp_quad || g_wp_struct ? (g_wp_quad ? (g_wp_struct ? ", triple, quad, struct" : ", triple, quad") : ", triple, struct") : ", triple") : "", g_wp_nl);
            if (g_wp_sroot) fprintf(stderr, "  (with the root structure check, --window-struct-root%s)\n", g_wp_srfast ? "-fast" : "");
            for (int n = 1; n <= MAX_VERTICES; n++) if (g_wp_tested[n])
                fprintf(stderr, "  size %d: %ld, %ld, %ld\n", n, g_wp_tested[n], g_wp_pruned[n], g_wp_unknown[n]);
            for (int n = 1; n <= MAX_VERTICES; n++) if (g_wp_dead_drop[n] || g_wp_dead_skip[n])
                fprintf(stderr, "  size %d: %ld dropped untested (every case refuted above), %ld case tests skipped (D)\n", n, g_wp_dead_drop[n], g_wp_dead_skip[n]);
            if (g_wt_key) fprintf(stderr, "  case table (order %d, %ld graphs): %ld deletion lookups found, %ld missing; %ld inputs dropped\n",
                                  g_wt_order, g_wt_n, g_wt_hits, g_wt_miss, g_wp_seed_drop_tab);
            if (g_wp_seeds) fprintf(stderr, "  --window-seeds: %ld inputs tested, %ld pruned\n", g_wp_seed_tested, g_wp_seed_pruned);
            for (int q = 0; q < g_wp_nd; q++) { int d = g_wp_d[q];
                fprintf(stderr, "  end check, case %d at order %d: %ld graphs reached, %ld open (case not refuted)%s\n", d, g_wp_N - 1 - d,
                        g_wp_end_reached[d], g_wp_end_open[d], g_wp_N - 1 - d > end_n ? " [order beyond --to: not checked]" : ""); }
            if (g_wp_nested) fprintf(stderr, "  --window-nested: case %d decides; larger cases tested only at their final order\n", g_wp_d[g_wp_qmin]);
            if (g_wp_ext) fprintf(stderr, "  --window-extremal: case d's window is d:n:d at order n (the L / hi above are not used)\n");
            if (g_wp_end_dels) fprintf(stderr, "  --window-end-deletions: %ld UNKNOWN end checks retried on deletions, %ld closed\n", g_wp_enddel_tried, g_wp_enddel_closed);
            if (g_wp_subgraphs) fprintf(stderr, "  --window-table-subgraphs (orders up to %d): %ld graphs, %ld subgraph lookups, %ld missing\n", g_wp_sub_max, g_wsub_graphs, g_wsub_lookups, g_wsub_miss); }
        if (g_kc_gpu) fprintf(stderr, "  --gpu: %ld graph(s) used the CPU pair table (too many rows for the kernel)\n", g_gpu_fallbacks);
    }
    fprintf(stderr, "Elapsed: %lds\n", (long)elapsed);
    if (g_wp_log && !g_wp_log_inline) fclose(g_wp_log);   /* @out: the main output, closed above */

    for (int i = 0; i < n_read; i++) {
        free(orig_graphs[i]);
        free(canon_graphs[i]);
    }
    free(orig_graphs); free(canon_graphs); free(graph_sizes);
    if (g_log_file) fclose(g_log_file);
    return 0;
}
