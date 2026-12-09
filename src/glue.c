/*
 * glue.c -- bipartite crossing-edge DFS ("gluing") for T_k(omega, alpha).
 *
 * A second, independent method for the same search extend_range_k_i.c
 * performs by vertex-addition. Instead of building a graph one vertex at
 * a time, take two already-complete graphs from smaller spaces and fuse
 * them through one new central vertex u:
 *
 *   Seed A: a graph of size a from T_k(omega-1, alpha)  -- becomes N(u)
 *   Seed B: a graph of size b from T_k(omega, alpha-1)  -- becomes N-bar(u)
 *   Output size n = a + b + 1.
 *
 * u connects to all of A, none of B. A's and B's internal edges are
 * locked exactly as given. The DFS searches only over the a*b crossing
 * edges between A and B -- see gluing/gluing.md and the design plan for
 * the full derivation.
 *
 * Correctness note (see plan): u can never complete a K_omega or an
 * I_alpha -- A's own max clique is <= omega-2 (A is K_(omega-1)-free) so
 * any clique through u (connected only to A) is <= omega-1; symmetric
 * argument on B/independent-sets. So the clique/independent-set checks
 * below never need to reason about u at all -- they check A union B
 * directly, u excluded. u is NOT excluded from the regular-induced-
 * subgraph check (nothing protects {u} union S, S subset of B, from
 * accidentally being regular).
 *
 * Vertex numbering: B occupies [0, b), u is at index b, A occupies
 * [b+1, b+1+a) in processing order. This makes every "active" prefix
 * {0..b+i} used by the incremental checks start at 0, matching the bit
 * conventions of any_regular_subset_of_size (src/extend_range.c) and
 * has_K_rec/has_I_rec (extend_range_k_i.c) directly -- the one exception
 * (the up-front u-union-A check) is explicitly reindexed into its own
 * small graph before calling the zero-based checker, rather than risk
 * mixing offset and non-offset bit conventions (see the bug class this
 * session already found twice in extend_range_k_i.c's two-vertex bound).
 *
 * Two DIFFERENT, each internally-consistent bit conventions are used and
 * must never be mixed:
 *   - Nauty's own bit[]/GRAPHROW convention (regularity checks below,
 *     mirroring any_regular_subset_of_size and include/common_regular.h).
 *   - Plain 1ULL<<v candidate masks combined with ISELEMENT-based edge
 *     tests (clique/independent-set search below, mirroring has_K_rec/
 *     has_I_rec in extend_range_k_i.c) -- never AND a plain mask directly
 *     against a raw graph row.
 *
 * Usage:
 *   glue <k> --omega N --alpha M [--max-k K] <A_pool.g6> <B_pool.g6> \
 *        <output.g6> [--stop-on-first-match]
 *
 * A_pool.g6 / B_pool.g6: bare g6 lines (no size prefix), all graphs in a
 * pool file the same size -- exactly the format split_by_size.py produces.
 * Iterates the full A-pool x B-pool cross product. Output: one bare g6
 * line per valid completion (every output graph is the same fixed size
 * n, so no size prefix is written).
 */

#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "nauty.h"
#include "gtools.h"
#include "glue_patterns.h"

#define TK_NO_MAX_K (-1)

/* Distinct from the generic exit(1) used for bad args/file errors
 * elsewhere in this file: worker.py's run_binary() treats rc==1 as
 * "ok, no output" for other binaries' conventions, so a fatal
 * dead-up-front (see fatal_dead_up_front() below) needs its own code
 * to be told apart and surfaced as the hard stop it actually is,
 * rather than silently swallowed as a normal empty result. */
#define EXIT_DEAD_UP_FRONT 3

/* ============================================================
 * Progress logging (--log PATH, default off). Every line is prefixed
 * with a timestamp and this process's PID. Throttled to once per
 * LOG_INTERVAL_SECONDS -- the DFS's inner mask loop is checked every
 * call, so a naive per-call fprintf would be far too frequent.
 *
 * The PID is needed because --log's own filename timestamp only has
 * 1-second granularity (see below) -- worker.py routinely starts
 * several glue processes on the same host within the same second, and
 * they then share one log file (each fprintf+fflush call is one
 * buffered write, so O_APPEND keeps concurrent lines from interleaving
 * mid-line, but with no PID there was no way to tell which process's
 * lines were which once more than one was genuinely slow at once --
 * observed 2026-09-04 diagnosing a hard pair at the n=43 T6(5,6)
 * threshold, see gluing/TODO.md).
 * ============================================================ */
static FILE *g_log_file = NULL;
static time_t g_last_log_time = 0;
static const int LOG_INTERVAL_SECONDS = 10;

static void log_line(const char *fmt, ...) {
    if (!g_log_file) return;
    time_t now = time(NULL);
    struct tm *tm_info = localtime(&now);
    char tbuf[32];
    strftime(tbuf, sizeof(tbuf), "%Y-%m-%d %H:%M:%S", tm_info);
    fprintf(g_log_file, "[%s] [pid %d] ", tbuf, (int)getpid());
    va_list args;
    va_start(args, fmt);
    vfprintf(g_log_file, fmt, args);
    va_end(args);
    fprintf(g_log_file, "\n");
    fflush(g_log_file);
}

/* g6 I/O, complement_graph, GraphPool, and load_pool now live in
 * glue_patterns.h, shared with glue_preprocess.c -- see that file's
 * own header comment. */

/* --pairs mode (coord.py's cross-join batching, see scripts/coord.py's
 * --left/--right and gluing/JOURNAL.md's cross-join design entry): each
 * line is one explicit "left_g6 right_g6" pair, not a whole pool to be
 * crossed with a separately-deployed fixed pool. Fills poolA/poolB as
 * PARALLEL arrays (poolA->items[i] pairs with poolB->items[i] for the
 * same i, always poolA->count == poolB->count) rather than the
 * intended-as-a-cross-product pools load_pool() builds -- main()'s pair
 * loop iterates them with a single index in --pairs mode instead of the
 * usual nested ia/ib loop. Always safe memory-wise: a worker's batch
 * file is always small and transient by construction (coord.py hands
 * out --batch-sized chunks), same as any other worker-mode input file
 * today -- the large-file memory concern this design was built around
 * is entirely on coord.py's side (see _read_next_cross_join_batch()),
 * not here. */
static void load_pairs(const char *path, GraphPool *poolA, GraphPool *poolB) {
    *poolA = (GraphPool){ NULL, 0, -1 };
    *poolB = (GraphPool){ NULL, 0, -1 };
    FILE *f = fopen(path, "r");
    if (!f) { perror(path); exit(1); }
    int cap = 64;
    poolA->items = malloc(cap * sizeof(graph *));
    poolB->items = malloc(cap * sizeof(graph *));
    char line[8192];
    while (fgets(line, sizeof(line), f)) {
        int len = strlen(line);
        while (len > 0 && (line[len-1] == '\n' || line[len-1] == '\r')) len--;
        line[len] = '\0';
        if (len == 0) continue;
        /* Split on the first space: "left_g6 right_g6". g6 strings never
         * contain whitespace (confirmed against real pool files before
         * this format was chosen), so this is unambiguous. */
        char *sp = strchr(line, ' ');
        if (!sp) {
            fprintf(stderr, "Bad --pairs line in %s (expected \"left_g6 right_g6\"): %s\n",
                    path, line);
            continue;
        }
        *sp = '\0';
        char *left_tok = line;
        char *right_tok = sp + 1;
        while (*right_tok == ' ') right_tok++;
        int na = 0, nb = 0;
        graph *ga = g6_to_graph(left_tok, &na);
        graph *gb = right_tok[0] ? g6_to_graph(right_tok, &nb) : NULL;
        if (!ga || !gb) {
            fprintf(stderr, "Bad g6 in --pairs line in %s: %s %s\n", path, left_tok, right_tok);
            free(ga);
            free(gb);
            continue;
        }
        if (poolA->size < 0) poolA->size = na;
        else if (na != poolA->size) {
            fprintf(stderr, "Error: %s has mixed left-graph sizes (%d and %d) -- "
                    "every left graph must be the same size\n", path, poolA->size, na);
            exit(1);
        }
        if (poolB->size < 0) poolB->size = nb;
        else if (nb != poolB->size) {
            fprintf(stderr, "Error: %s has mixed right-graph sizes (%d and %d) -- "
                    "every right graph must be the same size\n", path, poolB->size, nb);
            exit(1);
        }
        if (poolA->count == cap) {
            cap *= 2;
            poolA->items = realloc(poolA->items, cap * sizeof(graph *));
            poolB->items = realloc(poolB->items, cap * sizeof(graph *));
        }
        poolA->items[poolA->count++] = ga;
        poolB->items[poolB->count++] = gb;
    }
    fclose(f);
}

/* ============================================================
 * Regularity checks (nauty bit[]/GRAPHROW convention throughout)
 * ============================================================ */

/* Any regular induced subgraph of exactly `size` vertices among the first
 * `n` (0..n-1)? Direct port of any_regular_subset_of_size (extend_range.c),
 * used only for the one-off up-front checks (small graphs, not called in
 * the hot DFS loop). */
static bool any_regular_subset(graph *g, int n, int size) {
    if (size < 2 || size > n) return false;
    /* Handshake lemma shortcut (matches is_regular_subset/count_all_regular
     * in include/common_regular.h): a k-regular graph on an odd number of
     * vertices forces k even (total edges n*k/2 must be an integer), so
     * for odd size we can reject on the first vertex's degree parity alone,
     * skipping the full O(size) consistency loop below. */
    bool size_odd = (size & 1) != 0;
    uint64_t subset = (1ULL << size) - 1;
    uint64_t limit = (1ULL << n);
    while (subset < limit) {
        uint64_t temp = subset;
        int v[MAX_VERTICES];
        setword nm = 0;
        for (int i = 0; i < size; i++) {
            v[i] = __builtin_ctzll(temp);
            nm |= bit[v[i]];
            temp &= temp - 1;
        }
        int d0 = __builtin_popcountl(*GRAPHROW(g, v[0], M) & nm);
        if (!(size_odd && (d0 & 1))) {
            bool regular = true;
            for (int i = 1; i < size; i++) {
                if (__builtin_popcountl(*GRAPHROW(g, v[i], M) & nm) != d0) { regular = false; break; }
            }
            if (regular) return true;
        }
        uint64_t c = subset & (uint64_t)(-(int64_t)subset);
        uint64_t r = subset + c;
        subset = (((r ^ subset) >> 2) / c) | r;
    }
    return false;
}

/* Any regular induced subgraph of exactly `size` vertices among the first
 * `active_n` (0..active_n-1) that includes vertex (active_n-1)? Same
 * enumeration as any_regular_subset, restricted to subsets containing the
 * top vertex -- the "only check subsets touching the vertex just locked
 * in" incremental optimization (see file header / design plan).
 *
 * A k-core-peeling restructuring (loop over each candidate degree d0,
 * peel the candidate pool to its d0-core before enumerating) was tried
 * here and reverted: mathematically sound (any d-regular subgraph is
 * necessarily contained in its own d-core, standard k-core argument),
 * but measured ~1.8x SLOWER in practice (193s vs 107s on the n=10
 * a=4,b=5 benchmark, reproduced twice) -- the extra per-d0 peeling
 * overhead outweighs the enumeration-size savings at the candidate-pool
 * sizes this workload actually has. Left as a cautionary note: verify
 * empirically before trusting a plausible-sounding pruning idea, same
 * lesson as the two-vertex pruning in extend_range_k_i.c. */
static bool any_regular_subset_containing_top(graph *g, int active_n, int size) {
    if (size < 2 || size > active_n) return false;
    int must = active_n - 1;
    int rest = active_n - 1;        /* candidates: 0 .. rest-1 */
    int choose = size - 1;
    if (choose > rest) return false;
    if (choose == 0) return false;  /* size==1 already excluded above */

    /* Handshake-lemma parity shortcut (matches any_regular_subset above):
     * this is the hot-loop version (called from every DFS node), so it
     * also skips building a v[] array: nm is built once from `subset`'s
     * bits (needed regardless, to get d0), and the consistency loop below
     * just re-walks the same bits directly rather than reading them back
     * out of a stored array. */
    bool size_odd = (size & 1) != 0;
    uint64_t subset = (1ULL << choose) - 1;
    uint64_t limit = (1ULL << rest);
    setword fixed = bit[must];
    while (subset < limit) {
        uint64_t temp = subset;
        setword nm = fixed;
        while (temp) {
            int w = __builtin_ctzll(temp);
            temp &= temp - 1;
            nm |= bit[w];
        }
        int d0 = __builtin_popcountl(*GRAPHROW(g, must, M) & nm);
        if (!(size_odd && (d0 & 1))) {
            bool regular = true;
            temp = subset;
            while (temp) {
                int w = __builtin_ctzll(temp);
                temp &= temp - 1;
                if (__builtin_popcountl(*GRAPHROW(g, w, M) & nm) != d0) { regular = false; break; }
            }
            if (regular) return true;
        }
        uint64_t c = subset & (uint64_t)(-(int64_t)subset);
        uint64_t r = subset + c;
        subset = (((r ^ subset) >> 2) / c) | r;
    }
    return false;
}

/* Case 1 (find_b_only_patterns_for_size, --b-only-pruning) and Case 2
 * (find_case2_patterns_for_size, --case2-pruning) and is_b_only_forbidden
 * now live in glue_patterns.h, shared with glue_preprocess.c -- see
 * that file's own header comment. MAX_B_PATTERNS moved there too. */

/* ============================================================
 * Case 3 (--case3-pruning, requires --b-only-pruning, default off):
 * subsets S = {p, vi} union T (T subset of B), for one already-placed
 * A-vertex p. See gluing/glue_forbidden_patterns.md "Case 3, refined"
 * for the derivation.
 *
 * Unlike Cases 1-2, this is branch-dependent -- p's realized crossing
 * mask and its fixed adjacency to vi (from A's own structure, both
 * already recorded in `adj`) differ per pair and per already-placed
 * vertex, so these patterns cannot be precomputed once per (A,B) pair.
 * They're computed fresh at every DFS node, for every already-placed
 * vertex, then discarded before the next node -- a real cost that
 * Cases 1-2 didn't have, which is exactly what this benchmark is
 * checking is worth paying.
 *
 * Key simplification: p's own degree in S is fully determined once T
 * is chosen (adjA(p,vi) + |T intersect m_p|, both already known) -- so
 * p directly fixes the target degree D for the whole subgraph, the
 * same role u's fixed degree-1 played in Case 2. From there each
 * T-member's required connection to vi is fully determined too:
 * needed = D - (T-member's internal-B degree within T) - (whether p
 * connects to it). If that's not exactly 0 or 1 for every member, no
 * valid completion exists for this T.
 * ============================================================ */
static void find_case3_patterns_for_size(graph *adj, int b, int p_global, int vi_global,
                                          int existing_size, uint64_t *mc_out, uint64_t *mnc_out,
                                          int *count, int max_patterns) {
    if (existing_size < 1 || existing_size > b) return;
    int adjA_p_vi = ISELEMENT(GRAPHROW(adj, p_global, M), vi_global) ? 1 : 0;
    int total_size = existing_size + 2;   /* p, vi, plus T */
    bool total_odd = (total_size & 1) != 0;

    /* p's crossing mask into B, plain-bit convention (matching T/subset
     * below) -- read via ISELEMENT, never by ANDing adj's row directly. */
    uint64_t m_p = 0;
    for (int j = 0; j < b; j++)
        if (ISELEMENT(GRAPHROW(adj, p_global, M), j)) m_p |= (1ULL << j);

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
        int D = adjA_p_vi + __builtin_popcountl(subset & m_p);
        bool valid = (D >= 0 && D <= existing_size + 1);
        if (valid && total_odd && (D & 1) == 1) valid = false;

        uint64_t mc = 0, mnc = 0;
        for (int i = 0; valid && i < existing_size; i++) {
            int w = v[i];
            int d_internal = __builtin_popcountl(*GRAPHROW(adj, w, M) & nm);
            int p_bit = (int)((m_p >> w) & 1ULL);
            int needed = D - d_internal - p_bit;
            if (needed != 0 && needed != 1) { valid = false; break; }
            if (needed == 1) mc |= (1ULL << w); else mnc |= (1ULL << w);
        }
        if (valid && *count < max_patterns) {
            mc_out[*count] = mc;
            mnc_out[*count] = mnc;
            (*count)++;
        }
        uint64_t c = subset & (uint64_t)(-(int64_t)subset);
        uint64_t r = subset + c;
        subset = (((r ^ subset) >> 2) / c) | r;
    }
}

/* ============================================================
 * Clique / independent-set search (plain 1ULL<<v candidate masks +
 * ISELEMENT edge tests, mirroring has_K_rec/has_I_rec in
 * extend_range_k_i.c -- never AND these masks directly against a raw
 * graph row).
 * ============================================================ */

static bool has_K_rec(uint64_t cand, const graph *adj, int remaining) {
    if (remaining <= 1) return cand != 0;
    uint64_t m = cand;
    while (m) {
        int v = __builtin_ctzll(m);
        m &= m - 1;
        uint64_t next = 0, t = m;
        while (t) {
            int w = __builtin_ctzll(t);
            t &= t - 1;
            if (ISELEMENT(adj + v * M, w)) next |= (1ULL << w);
        }
        if (has_K_rec(next, adj, remaining - 1)) return true;
    }
    return false;
}

static bool has_I_rec(uint64_t cand, const graph *adj, int remaining) {
    if (remaining <= 1) return cand != 0;
    uint64_t m = cand;
    while (m) {
        int v = __builtin_ctzll(m);
        m &= m - 1;
        uint64_t next = 0, t = m;
        while (t) {
            int w = __builtin_ctzll(t);
            t &= t - 1;
            if (!ISELEMENT(adj + v * M, w)) next |= (1ULL << w);
        }
        if (has_I_rec(next, adj, remaining - 1)) return true;
    }
    return false;
}

/* Does a K_omega exist within `pool` (plain-bit mask, u excluded by
 * construction) that includes vertex `must`? must's neighbours within
 * pool need to contain a K_(omega-1) for must to complete a K_omega. */
static bool has_K_containing(int must, uint64_t pool, const graph *adj, int omega) {
    uint64_t next = 0, t = pool;
    while (t) {
        int w = __builtin_ctzll(t);
        t &= t - 1;
        if (ISELEMENT(adj + must * M, w)) next |= (1ULL << w);
    }
    return has_K_rec(next, adj, omega - 1);
}

static bool has_I_containing(int must, uint64_t pool, const graph *adj, int alpha) {
    uint64_t next = 0, t = pool;
    while (t) {
        int w = __builtin_ctzll(t);
        t &= t - 1;
        if (!ISELEMENT(adj + must * M, w)) next |= (1ULL << w);
    }
    return has_I_rec(next, adj, alpha - 1);
}

/* ============================================================
 * Reindexed extraction (only needed for the up-front u-union-A check,
 * since A occupies [b+1, b+1+a) -- not zero-based like every other check
 * here. Copies edges into a fresh zero-based graph rather than risk
 * mixing offset and non-offset bit conventions.
 * ============================================================ */

static graph *extract_subgraph(graph *adj, int *global_idx, int count) {
    graph *g = calloc(count * M, sizeof(graph));
    for (int i = 0; i < count; i++)
        for (int j = 0; j < count; j++)
            if (i != j && ISELEMENT(adj + global_idx[i] * M, global_idx[j]))
                ADDELEMENT(GRAPHROW(g, i, M), j);
    return g;
}

/* ============================================================
 * The gluing DFS
 * ============================================================ */

typedef struct {
    int k, max_k;    /* max_k <= 0 means no upper limit */
    int omega, alpha;
    int a, b;        /* seed sizes */
    bool stop_on_first_match;
    FILE *out;
    long found_count;
    bool stop_now;   /* set once stop_on_first_match triggers, propagates out of the DFS */
    long pairs_tried, total_pairs;  /* for progress logging only, updated by main()'s pair loop */
    long masks_visited;  /* for progress logging only: total DFS mask positions
                           * visited so far for the *current* pair (reset to 0
                           * before each dfs(adj, ctx, 0) call in main()'s pair
                           * loop) -- monotonically increasing, unlike A-vertex
                           * (which oscillates with backtracking), so it's the
                           * one number that gives a real sense of how much
                           * search has actually happened. */

    /* B-only forbidden-pattern pruning (--b-only-pruning, default off,
     * see the section above dfs()). Buffers sized once (MAX_B_PATTERNS)
     * and reused across every pair; b_pattern_count is recomputed fresh
     * per pair since it depends on that pair's specific B. --case2-pruning
     * (requires --b-only-pruning) appends Case 2's patterns into the same
     * buffers/count, checked identically by is_b_only_forbidden. */
    bool b_only_pruning;
    bool case2_pruning;
    /* --case3-pruning (requires --b-only-pruning, default off, see the
     * section above dfs()): branch-dependent, computed fresh per DFS
     * node rather than once per pair. Appends temporarily on top of
     * b_pattern_count's pair-level baseline (Cases 1-2), restored
     * after each node so it never leaks into sibling calls. */
    bool case3_pruning;
    uint64_t *b_mc, *b_mnc;
    int b_pattern_count;
    /* Auto-mirror (see main(), --no-auto-mirror): when set, every found
     * completion is complemented onto a scratch copy before being written,
     * undoing the auto-mirror so the output file matches what a direct,
     * non-mirrored run of the originally-requested target would have
     * produced -- never mutates the shared DFS working buffer `adj`. */
    bool complement_output;
    /* --precompute-masks (requires --b-only-pruning, mutually exclusive
     * with --case3-pruning -- see main()'s validation and dfs()). Cases
     * 1-2's is_b_only_forbidden(mask, ...) result depends only on B, k,
     * and the candidate mask -- never on which A-vertex or what earlier
     * A-vertices did -- so it's identical for every A-vertex within a
     * pair. Without this flag, dfs() still re-scans and re-filters all
     * 2^b raw mask values against that same fixed pattern list on every
     * single A-vertex (O(a * 2^b * b_pattern_count) just for filtering,
     * before any of the expensive has_K/has_I/regularity checks even
     * run). With it, process_one_pair() does that scan-and-filter work
     * ONCE per pair, storing the surviving (non-forbidden) masks into
     * allowed_masks[0..allowed_mask_count), and dfs() just iterates that
     * list directly at every A-vertex instead. allowed_masks is
     * allocated once in main() (sized 2^b, b is fixed for the whole
     * run) and its contents rebuilt fresh each pair, same lifecycle as
     * b_mc/b_mnc above. */
    bool precompute_masks;
    uint64_t *allowed_masks;
    long allowed_mask_count;

    /* --degree-min/--degree-max (default off, both required together):
     * every vertex of a valid completion at this target/order must have
     * final degree in [degree_min, degree_max] -- a proven consequence
     * of the target's own additive recurrence (RESULTS.md rule 9 and
     * its generalization: every vertex is confined to `j+1` consecutive
     * degree values, `{P-1-j,...,P-1}`, one vertex short of the
     * recurrence's own critical size). An A-vertex's final degree
     * (1 + its fixed internal-A degree + however many B-vertices this
     * mask connects it to) is fully known the instant its own mask is
     * chosen, so a violation here is a same-mask, no-search reject --
     * cheaper than and checked before every other test in the per-mask
     * loop (see dfs()). a_deg[] is the fixed per-vertex internal-A
     * degree, recomputed once per pair (depends only on A, not B) --
     * same lifecycle as b_mc/b_mnc/allowed_masks above (allocated once
     * in main(), refilled per pair in process_one_pair()).
     * masks_degree_rejected is an always-on counter (not gated behind
     * GLUE_PROFILE, unlike g_masks_b_only_skipped) so this flag's real
     * effectiveness shows up directly in the final summary line.
     * B-side incremental pruning (a stronger, cross-A-vertex running-
     * total check across the whole DFS branch) is a separate,
     * not-yet-implemented idea -- see TODO.md's "Degree-range
     * filtering for gluing" entry. */
    bool degree_range_pruning;
    int degree_min, degree_max;
    int *a_deg;
    long masks_degree_rejected;

    /* --degree-b-side (default off, requires degree_range_pruning):
     * b_deg_running[w] tracks w's *current* degree (deg_B(w) fixed +
     * however many A-vertices have connected to it so far *in this DFS
     * branch*), initialized to deg_B(w) once per pair (process_one_pair())
     * and incremented/decremented as dfs() descends/backtracks -- same
     * lifecycle as adj's own edge ADD/DEL, just for a running count
     * instead of the graph itself. Two things become checkable
     * cumulatively that the A-side check (one mask at a time) can't see:
     * (1) a touched vertex's running degree already exceeding degree_max
     * -- every remaining completion down this branch is dead regardless
     * of what happens later; (2) *any* vertex (touched or not, since
     * remaining_after shrinks for everyone as the DFS gets deeper) whose
     * running degree plus every remaining A-vertex still to be placed
     * can no longer reach degree_min. Checked using only `mask` and the
     * running counts, before `adj` is ever touched for this mask -- a
     * rejection here costs nothing more than one increment/decrement
     * pair per touched vertex, no graph mutation at all.
     *
     * Benchmarked 2026-09-18 on two real, structurally different targets
     * (ge6_5_6 (15,17) at n=33; T_ge(4,5) at n=15) -- correct both times
     * (byte-for-byte identical output vs. the unfiltered baseline,
     * including on real non-zero output for the second target) but
     * *slower* both times (~7-8% overhead), with 0 masks ever rejected
     * by this check in either case. Root cause differed per target
     * ((15,17)'s DFS never got past depth 0 at all, so there was
     * nothing to accumulate; T_ge(4,5)'s tree was deep enough but its
     * degree window was too wide relative to real B-vertex degrees) --
     * see gluing/JOURNAL.md's "Implemented the B-side incremental
     * degree check..." and "Stronger correctness check..." entries for
     * the full derivation. Not recommended by default on any target
     * tested so far; kept available (not removed) since a target with
     * both real depth *and* a tight window could still benefit -- none
     * found yet. */
    bool degree_b_side;
    int *b_deg_running;
    long masks_b_side_rejected;
    /* The B graph b_mc/b_mnc/b_pattern_count/allowed_masks were last built
     * from. Those depend only on B (never on A), so consecutive pairs
     * sharing the same B pointer reuse them -- main()'s nested loop runs
     * B-outer so each B's setup happens once, not once per A. Pool items
     * are never freed during the loop, so pointer identity is a safe key.
     * Case 3 appends on top of the list but always restores the count. */
    const graph *b_cache_key;
    /* Graphs whose up-front check in build_base_graph() already passed:
     * u-union-B depends only on B, u-union-A only on A, so a pass is
     * reused for later pairs. Only passes are ever recorded -- a failing
     * graph is re-checked (and fatal) exactly where it would have been
     * anyway. u-union-B is keyed on the last B pointer (the loop runs
     * B-outer); u-union-A uses one flag per poolA index, sized in main(),
     * so it holds any number of A graphs. */
    const graph *ub_ok_key;
    unsigned char *ua_passed;
    /* --depth0-masks (requires --precompute-masks): after building a B's
     * Case 1/2 surviving-mask list, keep only masks that also pass the
     * depth-0 test on B + u + v (v adjacent to u and to the mask): no
     * K_omega or I_alpha through v, no regular induced subgraph of a
     * checked size through v. When any A-vertex v_i is placed, dfs()
     * already checks every subset of B + {u, v_i} containing v_i, so a
     * removed mask would be rejected there anyway -- output is unchanged;
     * the work moves from once per pair per A-vertex to once per B. */
    bool depth0_masks;
    long depth0_masks_in, depth0_masks_kept;

    /* --depth0-list (depth-0 runs only: one pool is data/K1/K1.g6).
     * Instead of one order-(p+2) completion per surviving mask, write one
     * line per pool graph: "<pool g6> <mask> <mask> ...", masks ascending,
     * bit i = new vertex adjacent to pool vertex i -- the format
     * extract_depth0_masks.sh produces and rc_pairs reads, at a fraction of
     * the size (order-14 ge6_4_6 pools average ~10 masks per graph). Every
     * completion, mirrored or not, has the pool graph at 0..n-3, u at n-2
     * and the new vertex at n-1, and the pool graph's own g6 rebuilt from
     * 0..n-3 is its input line exactly. process_one_pair() is called once
     * per pool graph here, so masks are gathered per pair and flushed at
     * the start of the next pair and at the end; pool graphs with no
     * surviving mask write nothing. found_count still counts masks. */
    bool depth0_list;
    char d0_g6[MAX_VERTICES * MAX_VERTICES];
    uint64_t *d0_masks;
    long d0_count, d0_cap, d0_lines;
} GlueCtx;

static int cmp_u64(const void *x, const void *y) {
    uint64_t a = *(const uint64_t *)x, b = *(const uint64_t *)y;
    return a < b ? -1 : a > b;
}
static void depth0_list_flush(GlueCtx *ctx) {
    if (!ctx->depth0_list || ctx->d0_count == 0) return;
    qsort(ctx->d0_masks, (size_t)ctx->d0_count, sizeof(uint64_t), cmp_u64);
    fputs(ctx->d0_g6, ctx->out);
    for (long i = 0; i < ctx->d0_count; i++)
        fprintf(ctx->out, " %llu", (unsigned long long)ctx->d0_masks[i]);
    fputc('\n', ctx->out);
    ctx->d0_lines++;
    ctx->d0_count = 0;
}
/* record completion g (the final, un-mirrored graph on n vertices) */
static void depth0_list_add(GlueCtx *ctx, graph *g, int n) {
    int p = n - 2;
    if (ctx->d0_count == 0) {
        graph sub[MAX_VERTICES * M];
        EMPTYGRAPH(sub, M, p);
        for (int i = 0; i < p; i++)
            for (int j = i + 1; j < p; j++)
                if (ISELEMENT(GRAPHROW(g, i, M), j)) { ADDELEMENT(GRAPHROW(sub, i, M), j); ADDELEMENT(GRAPHROW(sub, j, M), i); }
        graph_to_g6(sub, p, ctx->d0_g6);
    }
    uint64_t mask = 0;
    for (int i = 0; i < p; i++)
        if (ISELEMENT(GRAPHROW(g, n - 1, M), i)) mask |= 1ULL << i;
    if (ctx->d0_count == ctx->d0_cap) {
        ctx->d0_cap = ctx->d0_cap ? 2 * ctx->d0_cap : 1024;
        ctx->d0_masks = realloc(ctx->d0_masks, (size_t)ctx->d0_cap * sizeof(uint64_t));
    }
    ctx->d0_masks[ctx->d0_count++] = mask;
}

/* reg_size_max itself now lives in glue_patterns.h (takes max_k
 * directly rather than a whole GlueCtx, so it's usable from tools with
 * no DFS state at all) -- call sites below pass ctx->max_k. */

/* Profiling only (single-threaded investigation, not thread-safe -- no
 * locking/atomics): accumulates wall time and call counts for the two
 * per-node check families, to find out which one actually dominates
 * glue's DFS cost before considering any new pruning there. Zero-cost
 * when GLUE_PROFILE is undefined. */
#ifdef GLUE_PROFILE
static double g_time_clique_is = 0, g_time_regularity = 0;
static long g_calls_clique_is = 0, g_calls_regularity = 0, g_nodes_visited = 0;
static long g_masks_b_only_skipped = 0;
static double _now(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec * 1e-9;
}
#endif

static void dfs(graph *adj, GlueCtx *ctx, int i) {
    if (ctx->stop_now) return;
    int n = ctx->a + ctx->b + 1;
    if (i == ctx->a) {
        char buf[MAX_VERTICES * MAX_VERTICES];
        if (ctx->depth0_list) {
            graph tmp[MAX_VERTICES * M];
            memcpy(tmp, adj, (size_t)n * M * sizeof(graph));
            if (ctx->complement_output) complement_graph(tmp, n);
            depth0_list_add(ctx, tmp, n);
        } else if (ctx->complement_output) {
            graph tmp[MAX_VERTICES * M];
            memcpy(tmp, adj, (size_t)n * M * sizeof(graph));
            complement_graph(tmp, n);
            graph_to_g6(tmp, n, buf);
            fprintf(ctx->out, "%s\n", buf);
        } else {
            graph_to_g6(adj, n, buf);
            fprintf(ctx->out, "%s\n", buf);
        }
        ctx->found_count++;
        if (ctx->stop_on_first_match) ctx->stop_now = true;
        return;
    }

    int b = ctx->b;
    int vi = b + 1 + i;                              /* current A vertex, global index */
    uint64_t pool_before_vi = ((1ULL << b) - 1) |     /* B: [0, b) */
                              (((1ULL << i) - 1) << (b + 1)); /* processed A: [b+1, vi) */
    int active_n = vi + 1;                            /* {0..vi}, includes u at index b */

    /* Case 3 (branch-dependent, see the section above dfs()): computed
     * fresh at this node, appended temporarily on top of the pair-level
     * Case 1-2 patterns, restored afterward so it never leaks into
     * sibling calls or deeper levels (which get their own, different
     * set of already-placed vertices). */
    int case3_base_count = ctx->b_pattern_count;
    if (ctx->case3_pruning) {
        int size_max_b3 = reg_size_max(ctx->max_k, b + 2);
        for (int p = 0; p < i; p++) {
            int p_global = b + 1 + p;
            for (int existing_size = 1; existing_size + 2 <= size_max_b3; existing_size++) {
                if (existing_size + 2 < ctx->k) continue;
                find_case3_patterns_for_size(adj, b, p_global, vi, existing_size,
                                              ctx->b_mc, ctx->b_mnc, &ctx->b_pattern_count,
                                              MAX_B_PATTERNS);
            }
        }
    }

    /* precompute_masks: iterate only the pair-level-precomputed surviving
     * masks (built once in process_one_pair(), identical for every
     * A-vertex -- see GlueCtx's own comment) instead of re-scanning and
     * re-filtering all 2^b raw values here at every A-vertex. Mutually
     * exclusive with case3_pruning (enforced in main()), so the
     * is_b_only_forbidden() re-check below is correctly skipped in that
     * case -- there's nothing left it could still catch. */
    long mask_iter_count = ctx->precompute_masks ? ctx->allowed_mask_count : (long)(1ULL << b);
    for (long mask_i = 0; mask_i < mask_iter_count; mask_i++) {
        uint64_t mask = ctx->precompute_masks ? ctx->allowed_masks[mask_i] : (uint64_t)mask_i;
        /* Throttled progress check: counts every mask attempted (accepted
         * or rejected), not just successful recursive descents -- for a
         * shallow search (small `a`) most candidates are rejected before
         * ever recursing, so gating on recursive calls could go a long
         * time between checks despite the process being genuinely busy
         * (observed directly: a=3 ran 1m37s with zero progress lines
         * under the old, recursion-call-gated version). ctx->masks_visited
         * piggybacks on this same counter (one extra increment, no extra
         * pass) -- unlike A-vertex, which oscillates with backtracking,
         * this is monotonic within a pair, so it's the number that
         * actually conveys "how much search has happened," not just
         * "how deep is the current branch." */
        static long log_throttle = 0;
        ctx->masks_visited++;
        if (g_log_file && ++log_throttle > 100000) {
            log_throttle = 0;
            time_t now = time(NULL);
            if (now - g_last_log_time >= LOG_INTERVAL_SECONDS) {
                log_line("pair %ld/%ld  A-vertex %d/%d  positions visited (this pair): %ld  completions so far: %ld",
                          ctx->pairs_tried, ctx->total_pairs, i + 1, ctx->a, ctx->masks_visited, ctx->found_count);
                g_last_log_time = now;
            }
        }

        /* Cheapest possible check first: this A-vertex's final degree is
         * fully determined by this mask alone (see GlueCtx's own comment
         * on degree_range_pruning), so a same-mask reject here costs one
         * popcount and two comparisons -- no pattern-list scan, no
         * subgraph search. */
        if (ctx->degree_range_pruning) {
            int total_deg = 1 + ctx->a_deg[i] + __builtin_popcountll(mask);
            if (total_deg < ctx->degree_min || total_deg > ctx->degree_max) {
                ctx->masks_degree_rejected++;
                continue;
            }
        }

        /* B-side incremental check (see GlueCtx's own comment on
         * degree_b_side): tentatively apply this mask's effect on the
         * running per-B-vertex degree counts, check both directions,
         * and undo immediately if it fails -- self-contained, no `adj`
         * mutation involved either way. If it passes, the increment is
         * left in place; the matching decrement lives at the single
         * unconditional cleanup point below (same place `adj`'s own
         * edges get removed), reached whichever way the rest of this
         * mask's processing goes. */
        if (ctx->degree_b_side) {
            for (int j = 0; j < b; j++)
                if ((mask >> j) & 1ULL) ctx->b_deg_running[j]++;
            bool b_side_ok = true;
            int remaining_after = ctx->a - i - 1;
            for (int j = 0; j < b && b_side_ok; j++) {
                if (ctx->b_deg_running[j] > ctx->degree_max) b_side_ok = false;
                else if (ctx->b_deg_running[j] + remaining_after < ctx->degree_min) b_side_ok = false;
            }
            if (!b_side_ok) {
                for (int j = 0; j < b; j++)
                    if ((mask >> j) & 1ULL) ctx->b_deg_running[j]--;
                ctx->masks_b_side_rejected++;
                continue;
            }
        }

        if (!ctx->precompute_masks && (ctx->b_only_pruning || ctx->case3_pruning) &&
            is_b_only_forbidden(mask, ctx->b_mc, ctx->b_mnc, ctx->b_pattern_count)) {
#ifdef GLUE_PROFILE
            g_masks_b_only_skipped++;
#endif
            continue;
        }

        for (int j = 0; j < b; j++) {
            if ((mask >> j) & 1ULL) {
                ADDELEMENT(GRAPHROW(adj, vi, M), j);
                ADDELEMENT(GRAPHROW(adj, j, M), vi);
            }
        }

#ifdef GLUE_PROFILE
        g_nodes_visited++;
        double _t0 = _now();
#endif
        bool ok = !has_K_containing(vi, pool_before_vi, adj, ctx->omega)
               && !has_I_containing(vi, pool_before_vi, adj, ctx->alpha);
#ifdef GLUE_PROFILE
        g_time_clique_is += _now() - _t0;
        g_calls_clique_is++;
#endif
        if (ok) {
            int size_max = reg_size_max(ctx->max_k, active_n);
#ifdef GLUE_PROFILE
            double _t1 = _now();
#endif
            for (int size = ctx->k; size <= size_max && ok; size++)
                if (any_regular_subset_containing_top(adj, active_n, size))
                    ok = false;
#ifdef GLUE_PROFILE
            g_time_regularity += _now() - _t1;
            g_calls_regularity++;
#endif
        }

        if (ok) {
            dfs(adj, ctx, i + 1);
        }

        for (int j = 0; j < b; j++) {
            if ((mask >> j) & 1ULL) {
                DELELEMENT(GRAPHROW(adj, vi, M), j);
                DELELEMENT(GRAPHROW(adj, j, M), vi);
            }
        }
        if (ctx->degree_b_side) {
            for (int j = 0; j < b; j++)
                if ((mask >> j) & 1ULL) ctx->b_deg_running[j]--;
        }

        if (ctx->stop_now) { ctx->b_pattern_count = case3_base_count; return; }
    }
    ctx->b_pattern_count = case3_base_count;
}

/* Build the fixed (pre-crossing-edges) structure for one (A,B) pair and
 * run the up-front u-union-A / u-union-B regularity checks. Returns NULL
 * if either fails (pair is dead regardless of any crossing assignment).
 * check_ub/check_ua false skips a check already passed by this same
 * graph (see GlueCtx's ub_ok_key/ua_passed). */
static graph *build_base_graph(graph *A, int a, graph *B, int b, const GlueCtx *ctx,
                               bool check_ub, bool check_ua) {
    int n = a + b + 1;
    graph *adj = calloc(n * M, sizeof(graph));

    /* B at [0, b): copy internal edges verbatim (already zero-based). */
    for (int i = 0; i < b; i++)
        for (int j = 0; j < b; j++)
            if (i != j && ISELEMENT(B + i * M, j))
                ADDELEMENT(GRAPHROW(adj, i, M), j);

    /* A at [b+1, b+1+a): copy internal edges with the +b+1 offset. */
    for (int i = 0; i < a; i++)
        for (int j = 0; j < a; j++)
            if (i != j && ISELEMENT(A + i * M, j))
                ADDELEMENT(GRAPHROW(adj, b + 1 + i, M), b + 1 + j);

    /* u at index b: connect to all of A, nothing to B. */
    for (int i = 0; i < a; i++) {
        ADDELEMENT(GRAPHROW(adj, b, M), b + 1 + i);
        ADDELEMENT(GRAPHROW(adj, b + 1 + i, M), b);
    }

    /* u-union-B: indices [0, b] -- already zero-based, check directly. */
    int size_max_ub = reg_size_max(ctx->max_k, b + 1);
    for (int size = ctx->k; check_ub && size <= size_max_ub; size++) {
        if (any_regular_subset(adj, b + 1, size)) { free(adj); return NULL; }
    }

    if (!check_ua) return adj;

    /* u-union-A: indices {b} union [b+1, b+1+a) -- not zero-based, extract
     * into a fresh reindexed graph rather than risk mixing conventions. */
    int idx[MAX_VERTICES];
    idx[0] = b;
    for (int i = 0; i < a; i++) idx[i + 1] = b + 1 + i;
    graph *ua = extract_subgraph(adj, idx, a + 1);
    int size_max_ua = reg_size_max(ctx->max_k, a + 1);
    bool ua_dead = false;
    for (int size = ctx->k; size <= size_max_ua; size++) {
        if (any_regular_subset(ua, a + 1, size)) { ua_dead = true; break; }
    }
    free(ua);
    if (ua_dead) { free(adj); return NULL; }

    return adj;
}

/* build_base_graph()'s up-front u-union-A/u-union-B checks can never
 * fire for a *correctly* constructed pair -- A genuinely
 * K(omega-1)-free & I(alpha)-free, B genuinely K(omega)-free &
 * I(alpha-1)-free (see this file's header comment: u attaching to
 * either can never itself complete a K(omega) or I(alpha)). So unlike
 * an ordinary "0 completions" result, a dead-up-front pair is direct
 * proof the invocation itself is wrong -- the A/B pools are swapped,
 * or the wrong sizes/omega/alpha were passed -- not a fact about the
 * graphs being searched. Every other pair in this run is drawn from
 * the same two (mis-specified) pools and is exactly as untrustworthy,
 * so grinding through the rest of the batch just burns real compute
 * for a result nobody can use (confirmed in practice 2026-09-07 on
 * several `eq6_5_6` fleet splits -- see gluing/JOURNAL.md). Stop here,
 * immediately, rather than only reporting a count in the final
 * summary line once the whole (equally-wrong) batch has finished.
 * EXIT_DEAD_UP_FRONT is a distinct code specifically so worker.py can
 * tell this apart from the generic exit(1) used elsewhere in this
 * file for bad args/file errors (which it currently treats as an
 * ordinary "no output" result) and from a clean exit(0). */
static void fatal_dead_up_front(const GlueCtx *ctx, long pair_index) {
    fprintf(stderr,
        "glue: FATAL: pair %ld is dead up-front (a=%d, b=%d, omega=%d, "
        "alpha=%d, k=%d%s) -- this should never happen for a correctly "
        "constructed pair (see this file's header comment); the A/B "
        "pools are very likely swapped, or the wrong size/omega/alpha "
        "was passed. Stopping immediately -- every other pair in this "
        "run is drawn from the same pools and is equally untrustworthy.\n",
        pair_index, ctx->a, ctx->b, ctx->omega, ctx->alpha, ctx->k,
        ctx->complement_output ? ", auto-mirrored" : "");
    if (g_log_file) {
        time_t now = time(NULL);
        struct tm *tm_info = localtime(&now);
        char tbuf[32];
        strftime(tbuf, sizeof(tbuf), "%Y-%m-%d %H:%M:%S", tm_info);
        fprintf(g_log_file,
            "[%s] [pid %d] FATAL: pair %ld is dead up-front (a=%d, b=%d, "
            "omega=%d, alpha=%d, k=%d%s) -- stopping immediately, A/B "
            "pools very likely swapped\n",
            tbuf, (int)getpid(), pair_index, ctx->a, ctx->b, ctx->omega,
            ctx->alpha, ctx->k, ctx->complement_output ? ", auto-mirrored" : "");
        fflush(g_log_file);
    }
    exit(EXIT_DEAD_UP_FRONT);
}

/* One (A,B) pair's full DFS, factored out of main()'s pair loop so both
 * the usual nested ia/ib loop (a whole A pool crossed with a whole B
 * pool) and --pairs mode's flat single loop (explicit pairs, one per
 * input line) can share it verbatim -- identical work either way, only
 * how the (ga, gb) pair was arrived at differs. *pairs_dead_upfront is
 * incremented for the (unreachable in practice, see
 * fatal_dead_up_front()) case that call site is ever changed back to
 * a non-fatal one. */
static void process_one_pair(graph *ga, long ia, int a, graph *gb, int b, GlueCtx *ctx,
                              long *pairs_dead_upfront) {
    depth0_list_flush(ctx);          /* previous pool graph's mask line, if any */
    ctx->pairs_tried++;
    graph *adj = build_base_graph(ga, a, gb, b, ctx,
                                  gb != ctx->ub_ok_key, !ctx->ua_passed[ia]);
    if (!adj) {
        (*pairs_dead_upfront)++;
        fatal_dead_up_front(ctx, ctx->pairs_tried);  /* never returns */
    }
    ctx->ub_ok_key = gb;
    ctx->ua_passed[ia] = 1;
    if (ctx->degree_range_pruning) {
        /* Fixed per pair: A is fixed throughout this pair's whole DFS,
         * but changes from pair to pair -- same lifecycle as the
         * b_only_pruning block below, just keyed off A instead of B. */
        for (int i = 0; i < a; i++) {
            int d = 0;
            for (int j = 0; j < a; j++)
                if (i != j && ISELEMENT(ga + i * M, j)) d++;
            ctx->a_deg[i] = d;
        }
    }
    if (ctx->degree_b_side) {
        /* Reset to B's own fixed internal degree at the start of every
         * pair -- dfs()'s increment/decrement pairs keep this correct
         * for the whole DFS within a pair, but each new pair starts a
         * fresh running count from B's baseline (0 A-vertices connected
         * yet). */
        for (int w = 0; w < b; w++) {
            int d = 0;
            for (int j = 0; j < b; j++)
                if (w != j && ISELEMENT(gb + w * M, j)) d++;
            ctx->b_deg_running[w] = d;
        }
    }
    if (ctx->b_only_pruning && gb != ctx->b_cache_key) {
        /* Recomputed only when B changes (see b_cache_key). */
        ctx->b_cache_key = gb;
        ctx->b_pattern_count = 0;
        int size_max_b = reg_size_max(ctx->max_k, b + 1);
        for (int existing_size = 1; existing_size + 1 <= size_max_b; existing_size++) {
            if (existing_size + 1 < ctx->k) continue;
            find_b_only_patterns_for_size(gb, b, existing_size,
                                           ctx->b_mc, ctx->b_mnc, &ctx->b_pattern_count,
                                           MAX_B_PATTERNS);
        }
        if (ctx->case2_pruning) {
            int size_max_b2 = reg_size_max(ctx->max_k, b + 2);
            for (int existing_size = 2; existing_size + 2 <= size_max_b2; existing_size += 2) {
                if (existing_size + 2 < ctx->k) continue;
                find_case2_patterns_for_size(gb, b, existing_size,
                                              ctx->b_mc, ctx->b_mnc, &ctx->b_pattern_count,
                                              MAX_B_PATTERNS);
            }
        }
        if (ctx->precompute_masks) {
            /* Turn the pattern list into the actual list of surviving
             * masks, once per pair -- see GlueCtx's own comment on
             * precompute_masks/allowed_masks for why this is safe (the
             * result is identical for every A-vertex) and what it saves. */
            ctx->allowed_mask_count = 0;
            uint64_t limit = 1ULL << b;
            for (uint64_t mask = 0; mask < limit; mask++) {
                if (!is_b_only_forbidden(mask, ctx->b_mc, ctx->b_mnc, ctx->b_pattern_count))
                    ctx->allowed_masks[ctx->allowed_mask_count++] = mask;
            }
            if (ctx->depth0_masks) {
                /* Scratch graph: B at [0,b), u at b, v at b+1 (same
                 * numbering as dfs() at depth 0), u~v, u not~ B. */
                int n0 = b + 2, vv = b + 1;
                graph d0[MAX_VERTICES * M];
                memset(d0, 0, sizeof(graph) * (size_t)n0 * M);
                for (int i = 0; i < b; i++)
                    for (int j = 0; j < b; j++)
                        if (i != j && ISELEMENT(gb + i * M, j))
                            ADDELEMENT(GRAPHROW(d0, i, M), j);
                ADDELEMENT(GRAPHROW(d0, b, M), vv);
                ADDELEMENT(GRAPHROW(d0, vv, M), b);
                uint64_t bpool = (1ULL << b) - 1;
                int size_max0 = reg_size_max(ctx->max_k, n0);
                long kept = 0;
                for (long mi = 0; mi < ctx->allowed_mask_count; mi++) {
                    uint64_t mask = ctx->allowed_masks[mi];
                    for (int j = 0; j < b; j++)
                        if ((mask >> j) & 1ULL) {
                            ADDELEMENT(GRAPHROW(d0, vv, M), j);
                            ADDELEMENT(GRAPHROW(d0, j, M), vv);
                        }
                    bool ok = !has_K_containing(vv, bpool, d0, ctx->omega)
                           && !has_I_containing(vv, bpool, d0, ctx->alpha);
                    for (int size = ctx->k; ok && size <= size_max0; size++)
                        if (any_regular_subset_containing_top(d0, n0, size)) ok = false;
                    for (int j = 0; j < b; j++)
                        if ((mask >> j) & 1ULL) {
                            DELELEMENT(GRAPHROW(d0, vv, M), j);
                            DELELEMENT(GRAPHROW(d0, j, M), vv);
                        }
                    if (ok) ctx->allowed_masks[kept++] = mask;
                }
                ctx->depth0_masks_in += ctx->allowed_mask_count;
                ctx->depth0_masks_kept += kept;
                ctx->allowed_mask_count = kept;
            }
        }
    }
    ctx->masks_visited = 0;
    dfs(adj, ctx, 0);
    free(adj);
}

/* ============================================================
 * main
 * ============================================================ */

static void usage(const char *prog) {
    fprintf(stderr,
        "Standalone: %s <k> --omega N --alpha M [--max-k K] <A_pool.g6> <B_pool.g6> <output.g6>\n"
        "           [--stop-on-first-match] [--complement-a | --complement-b]\n"
        "Worker-compatible (for distributing one split across a coord.py/worker.py fleet --\n"
        "see gluing/gluing.md \"Running glue over distributed workers\"): auto-selected\n"
        "whenever --a-pool or --b-pool is given:\n"
        "  %s <k> <input.g6> <output_base> --omega N --alpha M [--max-k K]\n"
        "           (--a-pool FIXED_A.g6 | --b-pool FIXED_B.g6) [--stop-on-first-match]\n"
        "\n"
        "  k            : regularity parameter\n"
        "  --omega N    : (mandatory) target avoids K_N\n"
        "  --alpha M    : (mandatory) target avoids I_M\n"
        "  --max-k K    : max regular-subgraph size to check (default: no limit)\n"
        "  A_pool.g6    : bare g6 lines, all size a, from T_k(omega-1, alpha)\n"
        "  B_pool.g6    : bare g6 lines, all size b, from T_k(omega, alpha-1)\n"
        "  output.g6    : bare g6 lines, one per valid completion of size a+b+1\n"
        "  --a-pool/--b-pool FILE : the FIXED pool, loaded once (give exactly one).\n"
        "                        input.g6 is then the OTHER pool's batch, and\n"
        "                        output_base.g6 is written (note: .g6 appended --\n"
        "                        unlike the standalone mode's literal output.g6 path,\n"
        "                        this matches worker.py's own convention)\n"
        "  --pairs      : input.g6's lines are already explicit \"left_g6 right_g6\"\n"
        "                        pairs (coord.py's --left/--right cross-join mode) --\n"
        "                        one DFS per line, no separate fixed pool to load.\n"
        "                        Mutually exclusive with --a-pool/--b-pool.\n"
        "  --stop-on-first-match: stop the whole run (across all A x B pairs) at the\n"
        "                        first valid completion found (default: exhaustive --\n"
        "                        enumerate every valid completion for every pair)\n"
        "  --log PATH   : append timestamped progress lines every ~10s (pair N/total,\n"
        "                        current A-vertex, completions so far) -- e.g.\n"
        "                        gluing/runs/<name>.log. A run timestamp is inserted\n"
        "                        before PATH's extension (or appended, if none), so\n"
        "                        re-running with the same PATH never overwrites a\n"
        "                        previous run's log; the actual filename used is\n"
        "                        printed to stderr at startup. Default: no log file.\n"
        "  --no-auto-mirror : disable auto-mirroring (default: on). Whenever the A\n"
        "                        pool's graphs are larger than B's, DFS depth (ctx->a)\n"
        "                        makes A the slow side regardless of pool counts --\n"
        "                        by default glue transparently complements both pools,\n"
        "                        swaps omega/alpha, and checks T_k(alpha,omega) instead\n"
        "                        (an unconditional bijection, same threshold answer via\n"
        "                        Tk(m,n)=Tk(n,m)), complementing every output graph back\n"
        "                        before writing so the output file is unchanged either\n"
        "                        way -- just faster. Pass this flag to force the literal,\n"
        "                        non-mirrored computation instead.\n"
        "  --complement-b : (standalone mode, omega==alpha targets only) load B_pool.g6\n"
        "                        and complement each graph in it, instead of using it\n"
        "                        as-is -- lets B_pool.g6 be a T_k(omega-1,alpha) file\n"
        "                        (same kind of pool as A, just a different size) rather\n"
        "                        than needing a separately-generated T_k(omega,alpha-1)\n"
        "                        file, since the two are exactly complements of each\n"
        "                        other when omega==alpha. Free at runtime (O(n^2) per\n"
        "                        graph, once, at load time).\n"
        "  --complement-a : same, but complements A_pool.g6 instead of B_pool.g6.\n"
        "  --b-only-pruning: (default off) precompute forbidden crossing-mask patterns\n"
        "                        from B's own fixed structure alone (u excluded), once\n"
        "                        per (A,B) pair, and skip masks they rule out before the\n"
        "                        normal clique/IS/regularity checks. Verified ~36.6%%\n"
        "                        faster at a b=10 benchmark, see\n"
        "                        gluing/glue_forbidden_patterns.md.\n"
        "  --case2-pruning : (default off, requires --b-only-pruning) also derive\n"
        "                        patterns from subsets including u -- narrow in scope\n"
        "                        (only ever constrains degree-1/matching outcomes, since\n"
        "                        u's own degree in such a subset is always exactly 1).\n"
        "                        Verified ~55.5%% faster than baseline (Case 1+2 combined)\n"
        "                        at a b=10 benchmark, see gluing/glue_forbidden_patterns.md.\n"
        "  --case3-pruning : (default off, works standalone or combined with\n"
        "                        --b-only-pruning) derive patterns from subsets spanning\n"
        "                        an already-placed A-vertex plus the one being placed now\n"
        "                        -- branch-dependent, so computed fresh at every DFS node\n"
        "                        rather than once per pair, a real extra cost Cases 1-2\n"
        "                        don't have. Verified a net loss combined with Cases 1-2\n"
        "                        (~0.8%% slower despite fewer nodes -- the per-mask\n"
        "                        pattern-scan cost dominates); not recommended, see\n"
        "                        gluing/glue_forbidden_patterns.md.\n"
        "  --precompute-masks: (default off, requires --b-only-pruning, mutually\n"
        "                        exclusive with --case3-pruning) Cases 1-2's forbidden-\n"
        "                        mask test doesn't depend on which A-vertex is being\n"
        "                        placed, so without this flag every A-vertex re-scans and\n"
        "                        re-filters all 2^b raw masks against the same pattern\n"
        "                        list from scratch. This precomputes the actual list of\n"
        "                        surviving masks once per (A,B) pair instead, and every\n"
        "                        A-vertex just iterates that list directly -- same output\n"
        "                        either way (verified byte-identical). See\n"
        "                        gluing/glue_forbidden_patterns.md for benchmark numbers.\n"
        "  --depth0-list  : depth-0 runs only (one pool is data/K1/K1.g6): write one\n"
        "                   line per pool graph, \"<pool g6> <mask> <mask> ...\" (masks\n"
        "                   ascending, bit i = adjacent to pool vertex i), instead of\n"
        "                   one completion per mask; COUNT still counts masks\n"
        "  --depth0-masks : (default off, requires --precompute-masks) also apply the\n"
        "                        depth-0 test (no K_omega/I_alpha/regular subgraph through a\n"
        "                        new vertex v on B + u + v) when building each B's mask list,\n"
        "                        so every A-vertex chooses only from B's depth-0 masks. Output\n"
        "                        unchanged (dfs() applies the same checks at every level);\n"
        "                        a B that fails depth-0 gets an empty list.\n"
        "  --degree-min N --degree-max N: (default off, both required together)\n"
        "                        every vertex of a valid completion must have final\n"
        "                        degree in [N,M] -- a proven consequence of the target's\n"
        "                        own recurrence (RESULTS.md rule 9 and its\n"
        "                        generalization). An A-vertex's final degree is fully\n"
        "                        known the instant its own mask is picked, so this is a\n"
        "                        same-mask, no-search reject, checked before every other\n"
        "                        test in the per-mask loop. See TODO.md's \"Degree-range\n"
        "                        filtering for gluing\" entry for the derivation and how\n"
        "                        to compute N/M for a given target/order.\n"
        "  --degree-b-side: (default off, requires --degree-min/--degree-max) also track\n"
        "                        each B-vertex's running degree cumulatively across the\n"
        "                        whole DFS branch (not just one mask at a time): prunes\n"
        "                        the instant a touched vertex's running degree exceeds\n"
        "                        --degree-max, or the instant any vertex (touched or not)\n"
        "                        can no longer reach --degree-min given how many A-vertices\n"
        "                        remain. Checked using only the running counts -- no graph\n"
        "                        mutation, no search -- before the A-degree-passing mask\n"
        "                        is even applied to the graph.\n"
        "                        NOTE: benchmarked 2026-09-18 on two real targets -- correct\n"
        "                        both times (byte-for-byte verified) but SLOWER both times\n"
        "                        (~7-8%% overhead, 0 masks ever rejected). Not recommended by\n"
        "                        default; see GlueCtx's degree_b_side comment and JOURNAL.md\n"
        "                        for the full benchmark and why.\n",
        prog, prog);
    exit(1);
}

int main(int argc, char **argv) {
    if (argc < 5) usage(argv[0]);

    int k = atoi(argv[1]);
    int omega = -1, alpha = -1, max_k = TK_NO_MAX_K;
    bool stop_on_first_match = false;
    bool b_only_pruning = false;
    bool case2_pruning = false;
    bool case3_pruning = false;
    bool precompute_masks = false;
    bool depth0_masks = false;
    bool depth0_list = false;
    int degree_min = 0, degree_max = 0;
    bool degree_min_given = false, degree_max_given = false;
    bool degree_b_side = false;
    const char *fixed_a_path = NULL, *fixed_b_path = NULL;  /* --a-pool / --b-pool */
    const char *log_path = NULL;
    bool no_auto_mirror = false;
    bool pairs_mode = false;  /* --pairs: coord.py cross-join mode, see load_pairs() */

    /* Detect worker-compatible mode: --a-pool/--b-pool/--pairs present anywhere. */
    bool worker_mode = false;
    for (int i = 2; i < argc; i++)
        if (strcmp(argv[i], "--a-pool") == 0 || strcmp(argv[i], "--b-pool") == 0
            || strcmp(argv[i], "--pairs") == 0) worker_mode = true;

    GraphPool poolA, poolB;
    char out_path_buf[4096];
    out_path_buf[0] = '\0';
    const char *out_path;

    if (worker_mode) {
        if (argc < 4) usage(argv[0]);
        const char *input_path = argv[2];
        const char *out_base = argv[3];
        for (int i = 4; i < argc; i++) {
            if (strcmp(argv[i], "--omega") == 0 && i + 1 < argc) omega = atoi(argv[++i]);
            else if (strcmp(argv[i], "--alpha") == 0 && i + 1 < argc) alpha = atoi(argv[++i]);
            else if (strcmp(argv[i], "--max-k") == 0 && i + 1 < argc) max_k = atoi(argv[++i]);
            else if (strcmp(argv[i], "--stop-on-first-match") == 0) stop_on_first_match = true;
            else if (strcmp(argv[i], "--b-only-pruning") == 0) b_only_pruning = true;
            else if (strcmp(argv[i], "--case2-pruning") == 0) case2_pruning = true;
            else if (strcmp(argv[i], "--case3-pruning") == 0) case3_pruning = true;
            else if (strcmp(argv[i], "--precompute-masks") == 0) precompute_masks = true;
            else if (strcmp(argv[i], "--depth0-masks") == 0) depth0_masks = true;
            else if (strcmp(argv[i], "--depth0-list") == 0) depth0_list = true;
            else if (strcmp(argv[i], "--degree-min") == 0 && i + 1 < argc) { degree_min = atoi(argv[++i]); degree_min_given = true; }
            else if (strcmp(argv[i], "--degree-max") == 0 && i + 1 < argc) { degree_max = atoi(argv[++i]); degree_max_given = true; }
            else if (strcmp(argv[i], "--degree-b-side") == 0) degree_b_side = true;
            else if (strcmp(argv[i], "--a-pool") == 0 && i + 1 < argc) fixed_a_path = argv[++i];
            else if (strcmp(argv[i], "--b-pool") == 0 && i + 1 < argc) fixed_b_path = argv[++i];
            else if (strcmp(argv[i], "--pairs") == 0) pairs_mode = true;
            else if (strcmp(argv[i], "--log") == 0 && i + 1 < argc) log_path = argv[++i];
            else if (strcmp(argv[i], "--no-auto-mirror") == 0) no_auto_mirror = true;
            else { fprintf(stderr, "Unknown/extra argument: %s\n", argv[i]); usage(argv[0]); }
        }
        if (pairs_mode && (fixed_a_path || fixed_b_path)) {
            fprintf(stderr, "--pairs is mutually exclusive with --a-pool/--b-pool\n");
            usage(argv[0]);
        }
        if (!pairs_mode && (fixed_a_path == NULL) == (fixed_b_path == NULL)) {
            fprintf(stderr, "Exactly one of --a-pool / --b-pool is required in worker mode "
                    "(unless --pairs is given)\n");
            usage(argv[0]);
        }
        if (pairs_mode) {
            /* input_path's lines are already explicit "left_g6 right_g6"
             * pairs (coord.py's cross-join mode) -- no separate fixed
             * pool to deploy or load. */
            load_pairs(input_path, &poolA, &poolB);
        } else if (fixed_a_path) {
            poolA = load_pool(fixed_a_path, false);
            poolB = load_pool(input_path, false);
        } else {
            poolA = load_pool(input_path, false);
            poolB = load_pool(fixed_b_path, false);
        }
        snprintf(out_path_buf, sizeof(out_path_buf), "%s.g6", out_base);
        out_path = out_path_buf;
    } else {
        /* --complement-a/--complement-b (omega==alpha targets only, see
         * complement_graph()): both positional pool files are still
         * required (A and B generally differ in size, e.g. a=15,b=3 --
         * there's no single file that could serve as both), but one of
         * them is complemented after loading instead of needing a
         * separately-generated pool on disk. E.g. --complement-b lets
         * the second positional be a T_k(omega-1,alpha) file (the SAME
         * kind of pool as A, just a different size) rather than a
         * T_k(omega,alpha-1) file -- so a whole second ge6_<a>_<a-1>/
         * directory never needs to exist. */
        bool complement_a = false, complement_b = false;
        const char *a_pool_path = NULL, *b_pool_path = NULL;
        for (int i = 2; i < argc; i++) {
            if (strcmp(argv[i], "--omega") == 0 && i + 1 < argc) omega = atoi(argv[++i]);
            else if (strcmp(argv[i], "--alpha") == 0 && i + 1 < argc) alpha = atoi(argv[++i]);
            else if (strcmp(argv[i], "--max-k") == 0 && i + 1 < argc) max_k = atoi(argv[++i]);
            else if (strcmp(argv[i], "--stop-on-first-match") == 0) stop_on_first_match = true;
            else if (strcmp(argv[i], "--b-only-pruning") == 0) b_only_pruning = true;
            else if (strcmp(argv[i], "--case2-pruning") == 0) case2_pruning = true;
            else if (strcmp(argv[i], "--case3-pruning") == 0) case3_pruning = true;
            else if (strcmp(argv[i], "--precompute-masks") == 0) precompute_masks = true;
            else if (strcmp(argv[i], "--depth0-masks") == 0) depth0_masks = true;
            else if (strcmp(argv[i], "--depth0-list") == 0) depth0_list = true;
            else if (strcmp(argv[i], "--degree-min") == 0 && i + 1 < argc) { degree_min = atoi(argv[++i]); degree_min_given = true; }
            else if (strcmp(argv[i], "--degree-max") == 0 && i + 1 < argc) { degree_max = atoi(argv[++i]); degree_max_given = true; }
            else if (strcmp(argv[i], "--degree-b-side") == 0) degree_b_side = true;
            else if (strcmp(argv[i], "--log") == 0 && i + 1 < argc) log_path = argv[++i];
            else if (strcmp(argv[i], "--no-auto-mirror") == 0) no_auto_mirror = true;
            else if (strcmp(argv[i], "--complement-a") == 0) complement_a = true;
            else if (strcmp(argv[i], "--complement-b") == 0) complement_b = true;
            else if (!a_pool_path) a_pool_path = argv[i];
            else if (!b_pool_path) b_pool_path = argv[i];
            else if (!out_path_buf[0]) { strncpy(out_path_buf, argv[i], sizeof(out_path_buf) - 1); }
            else { fprintf(stderr, "Unknown/extra argument: %s\n", argv[i]); usage(argv[0]); }
        }
        if (complement_a && complement_b) {
            fprintf(stderr, "--complement-a and --complement-b are mutually exclusive\n");
            usage(argv[0]);
        }
        if (!a_pool_path || !b_pool_path || !out_path_buf[0]) usage(argv[0]);
        poolA = load_pool(a_pool_path, complement_a);
        poolB = load_pool(b_pool_path, complement_b);
        out_path = out_path_buf;
    }

    if (omega < 0) { fprintf(stderr, "--omega N is required\n"); usage(argv[0]); }
    if (alpha < 0) { fprintf(stderr, "--alpha M is required\n"); usage(argv[0]); }
    if (poolA.count == 0) { fprintf(stderr, "Empty A pool\n"); exit(1); }
    if (poolB.count == 0) { fprintf(stderr, "Empty B pool\n"); exit(1); }
    int a = poolA.size, b = poolB.size;

    /* Auto-mirror (default on, --no-auto-mirror to disable): DFS depth is
     * ctx->a (see dfs()), not pool counts, so whichever assignment gives
     * the smaller side the A role is strictly faster -- and checking the
     * mirrored target T_k(alpha,omega) via complemented pools instead of
     * T_k(omega,alpha) directly is an unconditional bijection (complement
     * swaps K_omega/I_alpha-freeness with I_omega/K_alpha-freeness; this
     * holds for every omega/alpha, not just the omega==alpha case
     * complement_graph()'s doc comment discusses), giving the same
     * threshold answer via the proven Tk(m,n)=Tk(n,m) symmetry. Every
     * output graph is complemented back before writing (see dfs()) so the
     * output file is identical either way, just computed faster. See
     * gluing.md's `T6(5,6)` progress notes for the derivation. */
    if (depth0_list && a != 1 && b != 1) {
        fprintf(stderr, "glue: --depth0-list needs one pool of order 1 (data/K1/K1.g6); got a=%d b=%d\n", a, b);
        exit(1);
    }
    bool complement_output = false;
    if (!no_auto_mirror && a > b) {
        fprintf(stderr, "glue: auto-mirroring (a=%d > b=%d) -- checking "
                        "T_k(%d,%d) via complemented pools instead of "
                        "T_k(%d,%d) directly, output un-mirrored back "
                        "(--no-auto-mirror to disable)\n",
                a, b, alpha, omega, omega, alpha);
        for (int idx = 0; idx < poolA.count; idx++) complement_graph(poolA.items[idx], poolA.size);
        for (int idx = 0; idx < poolB.count; idx++) complement_graph(poolB.items[idx], poolB.size);
        GraphPool tmp_pool = poolA; poolA = poolB; poolB = tmp_pool;
        int tmp_int = omega; omega = alpha; alpha = tmp_int;
        a = poolA.size; b = poolB.size;
        complement_output = true;
    }

    int n = a + b + 1;
    if (n > MAX_VERTICES) { fprintf(stderr, "a+b+1=%d exceeds MAX_VERTICES=%d\n", n, MAX_VERTICES); exit(1); }
    /* --degree-min/--degree-max describe the REQUESTED target's degrees. A mirrored run works on the complement,
     * where a vertex of degree d has degree n-1-d, so the window becomes [n-1-max, n-1-min] (bug fixed 2026-10-06:
     * the window used to be applied unchanged to the complemented graph -- unsound; no earlier run combined the
     * window with mirroring). */
    if (complement_output && degree_min_given) {
        int lo = n - 1 - degree_max, hi = n - 1 - degree_min;
        fprintf(stderr, "glue: degree window [%d,%d] mirrored to [%d,%d]\n", degree_min, degree_max, lo, hi);
        degree_min = lo; degree_max = hi;
    }

    char max_k_buf[16];
    if (max_k > 0) snprintf(max_k_buf, sizeof(max_k_buf), "%d", max_k);
    else snprintf(max_k_buf, sizeof(max_k_buf), "(none)");
    if (pairs_mode)
        fprintf(stderr, "glue: k=%d omega=%d alpha=%d max-k=%s a=%d b=%d n=%d "
                        "pairs=%d%s\n",
                k, omega, alpha, max_k_buf, a, b, n,
                poolA.count, stop_on_first_match ? " stop-on-first-match" : " exhaustive");
    else
        fprintf(stderr, "glue: k=%d omega=%d alpha=%d max-k=%s a=%d b=%d n=%d "
                        "A-pool=%d B-pool=%d%s\n",
                k, omega, alpha, max_k_buf, a, b, n,
                poolA.count, poolB.count, stop_on_first_match ? " stop-on-first-match" : " exhaustive");

    FILE *out = fopen(out_path, "w");
    if (!out) { perror(out_path); exit(1); }

    if (log_path) {
        /* Insert a timestamp before the extension (or at the end, if none)
         * so re-running with the same --log PATH never clobbers a
         * previous run's log. */
        char stamped_path[4096];
        time_t now0 = time(NULL);
        struct tm *tm0 = localtime(&now0);
        char tsbuf[32];
        strftime(tsbuf, sizeof(tsbuf), "%Y%m%d_%H%M%S", tm0);
        const char *dot = strrchr(log_path, '.');
        const char *slash = strrchr(log_path, '/');
        if (dot && (!slash || dot > slash))
            snprintf(stamped_path, sizeof(stamped_path), "%.*s_%s%s",
                     (int)(dot - log_path), log_path, tsbuf, dot);
        else
            snprintf(stamped_path, sizeof(stamped_path), "%s_%s", log_path, tsbuf);

        g_log_file = fopen(stamped_path, "a");
        if (!g_log_file) { perror(stamped_path); exit(1); }
        g_last_log_time = time(NULL);
        fprintf(stderr, "glue: logging to %s\n", stamped_path);
        if (pairs_mode)
            log_line("glue starting: k=%d omega=%d alpha=%d max-k=%s a=%d b=%d n=%d "
                      "pairs=%d%s -> %s",
                      k, omega, alpha, max_k_buf, a, b, n, poolA.count,
                      stop_on_first_match ? " stop-on-first-match" : " exhaustive", out_path);
        else
            log_line("glue starting: k=%d omega=%d alpha=%d max-k=%s a=%d b=%d n=%d "
                      "A-pool=%d B-pool=%d%s -> %s",
                      k, omega, alpha, max_k_buf, a, b, n, poolA.count, poolB.count,
                      stop_on_first_match ? " stop-on-first-match" : " exhaustive", out_path);
    }

    if (case2_pruning && !b_only_pruning) {
        fprintf(stderr, "--case2-pruning requires --b-only-pruning\n");
        usage(argv[0]);
    }
    /* --case3-pruning does NOT require --b-only-pruning -- its derivation
     * is fully self-contained (reads adj directly, no dependency on Case
     * 1-2's patterns), so it can be benchmarked standalone against raw
     * baseline. It reuses the same buffer/check machinery purely for
     * convenience. */
    if (precompute_masks && !b_only_pruning) {
        fprintf(stderr, "--precompute-masks requires --b-only-pruning\n");
        usage(argv[0]);
    }
    if (depth0_masks && !precompute_masks) {
        fprintf(stderr, "--depth0-masks requires --precompute-masks\n");
        usage(argv[0]);
    }
    if (precompute_masks && case3_pruning) {
        fprintf(stderr, "--precompute-masks and --case3-pruning are mutually exclusive "
                        "(Case 3's patterns are branch-dependent, not fixed per pair -- "
                        "see GlueCtx's precompute_masks comment in glue.c)\n");
        usage(argv[0]);
    }
    if (degree_min_given != degree_max_given) {
        fprintf(stderr, "--degree-min and --degree-max must be given together\n");
        usage(argv[0]);
    }
    if (degree_min_given && degree_min > degree_max) {
        fprintf(stderr, "--degree-min (%d) must be <= --degree-max (%d)\n", degree_min, degree_max);
        usage(argv[0]);
    }
    if (degree_b_side && !degree_min_given) {
        fprintf(stderr, "--degree-b-side requires --degree-min/--degree-max\n");
        usage(argv[0]);
    }

    GlueCtx ctx = { k, max_k, omega, alpha, a, b, stop_on_first_match, out, 0, false, 0, 0, 0,
                    b_only_pruning, case2_pruning, case3_pruning, NULL, NULL, 0 };
    ctx.complement_output = complement_output;
    ctx.precompute_masks = precompute_masks;
    ctx.depth0_masks = depth0_masks;
    ctx.depth0_list = depth0_list;
    ctx.d0_masks = NULL; ctx.d0_count = ctx.d0_cap = ctx.d0_lines = 0;
    ctx.degree_range_pruning = degree_min_given;
    ctx.degree_min = degree_min;
    ctx.degree_max = degree_max;
    if (ctx.degree_range_pruning) ctx.a_deg = malloc((size_t)a * sizeof(int));
    ctx.degree_b_side = degree_b_side;
    if (ctx.degree_b_side) ctx.b_deg_running = malloc((size_t)b * sizeof(int));
    /* --pairs mode: poolA/poolB are parallel arrays (one explicit pair per
     * input line), so total_pairs is just the count, not a product, and
     * the loop below iterates them with a single index instead of the
     * usual nested ia/ib cross product. */
    ctx.total_pairs = pairs_mode ? (long)poolA.count
                                  : (long)poolA.count * (long)poolB.count;
    if (ctx.b_only_pruning || ctx.case3_pruning) {
        ctx.b_mc  = malloc(MAX_B_PATTERNS * sizeof(uint64_t));
        ctx.b_mnc = malloc(MAX_B_PATTERNS * sizeof(uint64_t));
    }
    if (ctx.precompute_masks) {
        /* b is fixed for the whole run (every B-pool graph is the same
         * size -- enforced by load_pool()/load_pairs()), so this is sized
         * once here rather than per pair; process_one_pair() only ever
         * rebuilds its *contents* (allowed_mask_count worth), never
         * reallocates. */
        ctx.allowed_masks = malloc((1ULL << b) * sizeof(uint64_t));
    }

    ctx.ua_passed = calloc((size_t)poolA.count + 1, 1);

    long pairs_dead_upfront = 0;
    if (pairs_mode) {
        for (int i = 0; i < poolA.count && !ctx.stop_now; i++)
            process_one_pair(poolA.items[i], i, a, poolB.items[i], b, &ctx, &pairs_dead_upfront);
    } else {
        /* B-outer so each B's pattern/mask setup is built once and reused
         * for every A (see b_cache_key). Roles are unchanged: ga is always
         * from poolA, gb from poolB -- only the visiting order differs. */
        for (int ib = 0; ib < poolB.count && !ctx.stop_now; ib++)
            for (int ia = 0; ia < poolA.count && !ctx.stop_now; ia++)
                process_one_pair(poolA.items[ia], ia, a, poolB.items[ib], b, &ctx, &pairs_dead_upfront);
    }
    free(ctx.b_mc);
    free(ctx.b_mnc);
    free(ctx.allowed_masks);
    free(ctx.a_deg);
    free(ctx.b_deg_running);
    free(ctx.ua_passed);

    depth0_list_flush(&ctx);         /* last pool graph's mask line */
    free(ctx.d0_masks);
    fprintf(out, "COUNT %d %ld\n", n, ctx.found_count);
    /* Unconditional completion marker -- see src/extend_bipartite_fixed.c for
     * why (a COUNT line alone already distinguishes "found nothing" from "no
     * output file at all", but not from a process that died after opening
     * the file and before reaching this point; see also the OOM-truncated
     * batches incident, gluing/JOURNAL.md 2026-08-29). */
    fprintf(out, "DONE %ld\n", ctx.pairs_tried);
    fclose(out);
    fprintf(stderr, "glue: pairs tried=%ld (dead up-front=%ld), completions found=%ld\n",
            ctx.pairs_tried, pairs_dead_upfront, ctx.found_count);
    if (ctx.degree_range_pruning)
        fprintf(stderr, "glue: degree-range pruning [%d,%d]: masks rejected=%ld\n",
                ctx.degree_min, ctx.degree_max, ctx.masks_degree_rejected);
    if (ctx.degree_b_side)
        fprintf(stderr, "glue: degree-range B-side pruning: masks rejected=%ld\n",
                ctx.masks_b_side_rejected);
    if (ctx.depth0_list)
        fprintf(stderr, "glue: depth-0 list: %ld pool graphs with >= 1 mask, %ld masks\n", ctx.d0_lines, ctx.found_count);
    if (ctx.depth0_masks)
        fprintf(stderr, "glue: depth-0 mask filter: kept %ld of %ld precomputed masks (summed over B setups)\n",
                ctx.depth0_masks_kept, ctx.depth0_masks_in);
    if (g_log_file) {
        log_line("glue finished: pairs tried=%ld (dead up-front=%ld), completions found=%ld",
                  ctx.pairs_tried, pairs_dead_upfront, ctx.found_count);
        fclose(g_log_file);
    }
#ifdef GLUE_PROFILE
    fprintf(stderr, "glue profile: nodes=%ld  masks_b_only_skipped=%ld  clique/IS: calls=%ld time=%.3fs (%.1fns/call)  "
                    "regularity: calls=%ld time=%.3fs (%.1fns/call)\n",
            g_nodes_visited, g_masks_b_only_skipped,
            g_calls_clique_is, g_time_clique_is,
            g_calls_clique_is ? g_time_clique_is / g_calls_clique_is * 1e9 : 0.0,
            g_calls_regularity, g_time_regularity,
            g_calls_regularity ? g_time_regularity / g_calls_regularity * 1e9 : 0.0);
#endif
    return 0;
}
