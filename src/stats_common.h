// Shared primitives for per-graph structural statistics, used by
// graph_stats.c (standalone, post-hoc analysis of a g6 pool) and
// extend_range_k_i.c's --track-stats mode (inline, during generation --
// see gluing.md's "Per-completion stats tracking" for the design).
//
// Deliberately does NOT include NautyBuffers/canonicalize_graph: both
// files already have their own (extend_range_k_i.c's nauty() worksize
// argument differs slightly from graph_stats.c's, a pre-existing,
// working difference not touched here) -- each file's own
// is_self_complementary() wrapper calls its own canonicalize_graph
// plus the complement_graph/cmp_int_asc below.
//
// All functions are static so this header can be included once per .c file.

#pragma once

#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// ---- Exact clique / independent-set number (64-bit masks) -----------------
//
// Whole-graph search, distinct from a binary's own internal has_K/has_I
// (e.g. extend_range_k_i.c's, which use 32-bit masks sized for its small,
// bounded-size internal pruning candidates, not safe for a full completion
// mask once n approaches/exceeds 32 -- this project's runs reach --to 30-32).
// uint64_t/ctzll here covers up to 64 vertices, matching MAX_VERTICES
// throughout this codebase.

static bool stats_has_K_rec(uint64_t cand, const graph *adj, int remaining) {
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
        if (stats_has_K_rec(next, adj, remaining - 1)) return true;
    }
    return false;
}

static bool stats_has_I_rec(uint64_t cand, const graph *adj, int remaining) {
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
        if (stats_has_I_rec(next, adj, remaining - 1)) return true;
    }
    return false;
}

/* Exact clique/independent-set number, capped at max_search (returns
 * max_search if it's reached without failing -- caller reports that as
 * ">=max_search" rather than assuming it's exact). */
static int stats_exact_clique_number(const graph *g, int n, int max_search) {
    uint64_t full = (n >= 64) ? ~0ULL : ((1ULL << n) - 1);
    int best = 0;
    for (int m = 1; m <= max_search; m++) {
        if (!stats_has_K_rec(full, g, m)) break;
        best = m;
    }
    return best;
}

static int stats_exact_indep_number(const graph *g, int n, int max_search) {
    uint64_t full = (n >= 64) ? ~0ULL : ((1ULL << n) - 1);
    int best = 0;
    for (int m = 1; m <= max_search; m++) {
        if (!stats_has_I_rec(full, g, m)) break;
        best = m;
    }
    return best;
}

// ---- 5-way joint (omega, alpha, mindeg, maxdeg, edges) histogram ----------
//
// Hash table, not a dense array: HIST_MAX^5 cells would be far too much
// memory, and a per-graph linear scan wouldn't stay fast at billions of
// graphs. One table per thread in graph_stats.c (no locking in the hot
// loop, merged at the end); extend_range_k_i.c's --track-stats mode keeps
// one table per (worker-process-local) size, no threading involved there.

#define STATS_HASH_BUCKETS 65536  /* power of 2 */

typedef struct QuintEntry {
    int omega, alpha, mindeg, maxdeg, edges;
    long count;
    struct QuintEntry *next;
} QuintEntry;

static unsigned quint_hash(int omega, int alpha, int mindeg, int maxdeg, int edges) {
    unsigned h = 2166136261u;
    h = (h ^ (unsigned)omega) * 16777619u;
    h = (h ^ (unsigned)alpha) * 16777619u;
    h = (h ^ (unsigned)mindeg) * 16777619u;
    h = (h ^ (unsigned)maxdeg) * 16777619u;
    h = (h ^ (unsigned)edges) * 16777619u;
    return h;
}

static void quint_hist_add(QuintEntry **buckets, int omega, int alpha,
                           int mindeg, int maxdeg, int edges, long n) {
    unsigned idx = quint_hash(omega, alpha, mindeg, maxdeg, edges) & (STATS_HASH_BUCKETS - 1);
    for (QuintEntry *e = buckets[idx]; e; e = e->next) {
        if (e->omega == omega && e->alpha == alpha && e->mindeg == mindeg &&
            e->maxdeg == maxdeg && e->edges == edges) {
            e->count += n;
            return;
        }
    }
    QuintEntry *e = malloc(sizeof(QuintEntry));
    e->omega = omega; e->alpha = alpha; e->mindeg = mindeg; e->maxdeg = maxdeg;
    e->edges = edges;
    e->count = n;
    e->next = buckets[idx];
    buckets[idx] = e;
}

// ---- 4-way joint (omega, alpha, mindeg, maxdeg) histogram -----------------
//
// Same hash-table approach, one fewer key field. Used both standalone
// (graph_stats.c's own 4-way table) and restricted to self-complementary
// graphs (both files' selfcomp_quad_hist -- omega==alpha always holds
// there, since complementation swaps omega/alpha and G=~G means they
// must be equal).

typedef struct QuadEntry {
    int omega, alpha, mindeg, maxdeg;
    long count;
    struct QuadEntry *next;
} QuadEntry;

static unsigned quad_hash(int omega, int alpha, int mindeg, int maxdeg) {
    unsigned h = 2166136261u;
    h = (h ^ (unsigned)omega) * 16777619u;
    h = (h ^ (unsigned)alpha) * 16777619u;
    h = (h ^ (unsigned)mindeg) * 16777619u;
    h = (h ^ (unsigned)maxdeg) * 16777619u;
    return h;
}

static void quad_hist_add(QuadEntry **buckets, int omega, int alpha,
                          int mindeg, int maxdeg, long n) {
    unsigned idx = quad_hash(omega, alpha, mindeg, maxdeg) & (STATS_HASH_BUCKETS - 1);
    for (QuadEntry *e = buckets[idx]; e; e = e->next) {
        if (e->omega == omega && e->alpha == alpha &&
            e->mindeg == mindeg && e->maxdeg == maxdeg) {
            e->count += n;
            return;
        }
    }
    QuadEntry *e = malloc(sizeof(QuadEntry));
    e->omega = omega; e->alpha = alpha; e->mindeg = mindeg; e->maxdeg = maxdeg;
    e->count = n;
    e->next = buckets[idx];
    buckets[idx] = e;
}

// ---- Self-complementary detection helpers ---------------------------------
//
// comp = complement of g (n vertices, no self-loops). Built edge-by-edge
// via nauty's own ISELEMENT/ADDONEEDGE macros rather than raw word tricks,
// to avoid any risk of mismatching nauty's internal bit-layout convention.
static void complement_graph(const graph *g, graph *comp, int n) {
    EMPTYGRAPH(comp, M, n);
    for (int v = 0; v < n; v++)
        for (int w = v + 1; w < n; w++)
            if (!ISELEMENT(GRAPHROW(g, v, M), w))
                ADDONEEDGE(comp, v, w, M);
}

static int cmp_int_asc(const void *a, const void *b) {
    return *(const int *)a - *(const int *)b;
}
