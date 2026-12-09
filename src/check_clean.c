/*
 * check_clean -- fast combined check for K_omega, I_alpha, and regular
 * induced subgraphs, batched and OpenMP-parallel across input graphs.
 *
 * Built from comparing two existing tools in ~/Documents/erdos_82/src/:
 * check_regular.c (slow: single-threaded, printf()s inside the innermost
 * per-subset check, rebuilds the subset bitmask from scratch every subset,
 * uses nauty's generic multi-word ADDELEMENT/ISELEMENT) vs.
 * check_regular_fast_output.c (fast: OpenMP over batches of graphs, no I/O
 * in the hot path, incremental bitmask maintenance across combinations,
 * direct uint64_t ops with __builtin_clzll). This file uses the same
 * "batch + OpenMP + no I/O in the hot path" recipe for all three checks.
 *
 * The K_omega/I_alpha checks deliberately do NOT reuse the fast_output
 * regularity method's brute-force "enumerate every size-m subset" approach.
 * Clique/independent-set have a natural recursive structure regularity
 * doesn't: pick a vertex, recurse into its neighbourhood (clique) or
 * non-neighbourhood (independent set) intersected with remaining
 * candidates, pruning the instant too few candidates remain. This is the
 * has_K_rec/has_I_rec pattern already used in gluing/src/glue.c,
 * extend_range_k_i.c, and check_universal_extension.c -- ported here
 * unchanged rather than reinvented.
 *
 * TWO BIT CONVENTIONS ARE USED IN THIS FILE, NEVER MIXED (same discipline
 * as the rest of gluing/src/):
 *   - Regularity check: subset masks are built directly in nauty's own
 *     MSB-first per-row bit layout (bit i = 0x8000000000000000ULL >> i),
 *     so a subset's mask can be POPCOUNT-ed directly against a raw
 *     GRAPHROW without any translation.
 *   - Clique/independent-set check: candidate masks are plain LSB-first
 *     (bit v = 1ULL << v) and are NEVER ANDed directly against a raw
 *     GRAPHROW -- every edge test goes through ISELEMENT(GRAPHROW(...), w).
 *
 * Usage: check_clean <input.g6> --k K [--max-k MAXK] [--omega N] [--alpha M]
 *            [--threads T] [--verbose]
 *
 * Output: clean graphs (pass every requested check) to stdout in g6 format,
 * one per input line, input order preserved. Stats to stderr.
 *
 * Compile (scalar, no OpenMP):
 *   gcc -O3 -mpopcnt -o bin/check_clean src/check_clean.c \
 *       -I../../erdos_82/nauty2_9_1 ../../erdos_82/nauty2_9_1/nauty.a -lm
 * Compile (OpenMP, recommended -- this is most of the speedup):
 *   gcc -O3 -fopenmp -mpopcnt -o bin/check_clean src/check_clean.c \
 *       -I../../erdos_82/nauty2_9_1 ../../erdos_82/nauty2_9_1/nauty.a -lm
 */
#ifdef _OPENMP
#include <omp.h>
#endif
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "gtools.h"

#define CUSTOM_MAXN 64
#define M 1  /* WORDSIZE >= 64 assumed throughout */
#define BATCH_SIZE 10000

/* ------------------------------------------------------------------ *
 * Clique / independent-set check (LSB masks, ISELEMENT only)          *
 * ------------------------------------------------------------------ */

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
            if (ISELEMENT(adj + (size_t)v * M, w)) next |= (1ULL << w);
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
            if (!ISELEMENT(adj + (size_t)v * M, w)) next |= (1ULL << w);
        }
        if (has_I_rec(next, adj, remaining - 1)) return true;
    }
    return false;
}

/* ------------------------------------------------------------------ *
 * Regular-induced-subgraph check (MSB masks, direct POPCOUNT)         *
 * ------------------------------------------------------------------ */

static inline bool is_subset_regular(const graph *g, uint64_t subset_msb, int subset_size) {
    int first_v = __builtin_clzll(subset_msb);
    set row = *GRAPHROW(g, first_v, M);
    int first_degree = POPCOUNT(row & subset_msb);

    /* Handshake lemma: an odd-sized regular subgraph needs even degree. */
    if ((subset_size & 1) && (first_degree & 1)) return false;

    uint64_t remaining = subset_msb ^ (0x8000000000000000ULL >> first_v);
    while (remaining) {
        int v = __builtin_clzll(remaining);
        set row2 = *GRAPHROW(g, v, M);
        if (POPCOUNT(row2 & subset_msb) != first_degree) return false;
        remaining ^= (0x8000000000000000ULL >> v);
    }
    return true;
}

/* True if any subset of size in [k_min, k_max] is regular. Combination
 * generation maintains subset_msb incrementally (only the bits that
 * actually changed between consecutive combinations), rather than
 * rebuilding it from scratch per subset. */
static bool has_regular_induced_subgraph(const graph *g, int n, int k_min, int k_max) {
    if (k_max > n) k_max = n;
    for (int subset_size = k_min; subset_size <= k_max; subset_size++) {
        int indices[CUSTOM_MAXN];
        uint64_t subset_msb = 0;
        for (int i = 0; i < subset_size; i++) {
            indices[i] = i;
            subset_msb |= (0x8000000000000000ULL >> i);
        }
        while (1) {
            if (is_subset_regular(g, subset_msb, subset_size)) return true;

            int pos = subset_size - 1;
            while (pos >= 0 && indices[pos] == n - subset_size + pos) pos--;
            if (pos < 0) break;

            for (int i = pos; i < subset_size; i++)
                subset_msb ^= (0x8000000000000000ULL >> indices[i]);
            indices[pos]++;
            for (int i = pos + 1; i < subset_size; i++)
                indices[i] = indices[i - 1] + 1;
            for (int i = pos; i < subset_size; i++)
                subset_msb |= (0x8000000000000000ULL >> indices[i]);
        }
    }
    return false;
}

/* ------------------------------------------------------------------ */

static void usage(const char *prog) {
    fprintf(stderr,
        "Usage: %s <input.g6> --k K [--max-k MAXK] [--omega N] [--alpha M]\n"
        "           [--threads T] [--verbose]\n"
        "\n"
        "  input.g6     : g6-format input graphs\n"
        "  --k K        : (mandatory) minimum regular-induced-subgraph size to check\n"
        "  --max-k MAXK : maximum regular-induced-subgraph size to check\n"
        "                 (default: no cap, i.e. up to the graph's own n)\n"
        "  --omega N    : if given, also reject graphs containing K_N\n"
        "  --alpha M    : if given, also reject graphs containing I_M\n"
        "  --threads T  : OMP thread count (default: OMP_NUM_THREADS, or 1 if unset\n"
        "                 and the binary wasn't built with -fopenmp)\n"
        "  --verbose    : print per-graph classification to stderr\n"
        "\n"
        "Output: clean graphs (pass every requested check) to stdout in g6\n"
        "format, one per input line, input order preserved. Stats to stderr.\n",
        prog);
    exit(1);
}

int main(int argc, char **argv) {
    if (argc < 2) usage(argv[0]);
    const char *input_file = argv[1];
    int k_min = -1, k_max = CUSTOM_MAXN;
    int omega = -1, alpha = -1;
    int threads = 0;
    bool verbose = false;

    for (int i = 2; i < argc; i++) {
        if (strcmp(argv[i], "--k") == 0 && i + 1 < argc) k_min = atoi(argv[++i]);
        else if (strcmp(argv[i], "--max-k") == 0 && i + 1 < argc) k_max = atoi(argv[++i]);
        else if (strcmp(argv[i], "--omega") == 0 && i + 1 < argc) omega = atoi(argv[++i]);
        else if (strcmp(argv[i], "--alpha") == 0 && i + 1 < argc) alpha = atoi(argv[++i]);
        else if (strcmp(argv[i], "--threads") == 0 && i + 1 < argc) threads = atoi(argv[++i]);
        else if (strcmp(argv[i], "--verbose") == 0) verbose = true;
        else { fprintf(stderr, "Unknown/extra argument: %s\n", argv[i]); usage(argv[0]); }
    }
    if (k_min <= 0) usage(argv[0]);

#ifdef _OPENMP
    if (threads > 0) omp_set_num_threads(threads);
    fprintf(stderr, "OMP threads: %d\n", omp_get_max_threads());
#else
    fprintf(stderr, "Built without OpenMP -- single-threaded "
                     "(recompile with -fopenmp for the real speedup).\n");
#endif

    FILE *input_fp = fopen(input_file, "r");
    if (!input_fp) { perror(input_file); return 1; }

    fprintf(stderr, "check_clean: k=%d max-k=%d\n", k_min, k_max);
    if (omega > 0) fprintf(stderr, "  omega=%d (reject K_%d)\n", omega, omega);
    if (alpha > 0) fprintf(stderr, "  alpha=%d (reject I_%d)\n", alpha, alpha);

    int max_m = SETWORDSNEEDED(CUSTOM_MAXN);
    graph *g = malloc((size_t)CUSTOM_MAXN * max_m * sizeof(graph));

    graph **batch_graphs = malloc(BATCH_SIZE * sizeof(graph *));
    int *batch_n = malloc(BATCH_SIZE * sizeof(int));
    int *batch_m = malloc(BATCH_SIZE * sizeof(int));
    bool *batch_clean = malloc(BATCH_SIZE * sizeof(bool));

    long total = 0, total_clean = 0, total_dirty = 0;
    int batch_num = 0;

    while (1) {
        int batch_count = 0;
        int n, m;
        while (batch_count < BATCH_SIZE && readg(input_fp, g, 0, &m, &n) != NULL) {
            if (n > CUSTOM_MAXN) {
                fprintf(stderr, "Warning: graph has %d vertices, exceeds %d (skipping)\n",
                        n, CUSTOM_MAXN);
                continue;
            }
            batch_graphs[batch_count] = malloc((size_t)n * m * sizeof(graph));
            memcpy(batch_graphs[batch_count], g, (size_t)n * m * sizeof(graph));
            batch_n[batch_count] = n;
            batch_m[batch_count] = m;
            batch_count++;
        }
        if (batch_count == 0) break;
        batch_num++;

        #pragma omp parallel for schedule(dynamic, 10)
        for (int i = 0; i < batch_count; i++) {
            const graph *bg = batch_graphs[i];
            int bn = batch_n[i];
            uint64_t full = (bn >= 64) ? ~0ULL : ((1ULL << bn) - 1);
            bool clean = true;

            if (omega > 0 && has_K_rec(full, bg, omega)) clean = false;
            if (clean && alpha > 0 && has_I_rec(full, bg, alpha)) clean = false;
            if (clean && has_regular_induced_subgraph(bg, bn, k_min, k_max)) clean = false;

            batch_clean[i] = clean;
        }

        for (int i = 0; i < batch_count; i++) {
            total++;
            if (batch_clean[i]) {
                total_clean++;
                writeg6(stdout, batch_graphs[i], batch_m[i], batch_n[i]);
            } else {
                total_dirty++;
            }
            if (verbose) {
                fprintf(stderr, "graph %ld (n=%d): %s\n", total, batch_n[i],
                        batch_clean[i] ? "CLEAN" : "dirty");
            }
            free(batch_graphs[i]);
        }
        fprintf(stderr, "  batch %d: %d graphs, %ld clean so far / %ld total\n",
                batch_num, batch_count, total_clean, total);
    }

    free(g);
    free(batch_graphs);
    free(batch_n);
    free(batch_m);
    free(batch_clean);
    fclose(input_fp);

    fprintf(stderr, "\ncheck_clean: total=%ld clean=%ld (%.1f%%) dirty=%ld (%.1f%%)\n",
            total, total_clean, total ? 100.0 * total_clean / total : 0.0,
            total_dirty, total ? 100.0 * total_dirty / total : 0.0);
    return 0;
}
