// Compile: gcc -O3 -mpopcnt -o reduce_regular reduce_regular.c \
//              -I../erdos_82/nauty2_9_1/ ../erdos_82/nauty2_9_1/nauty.a -lm
//          gcc -O3 -mpopcnt -o reduce_regular_edges reduce_regular_edges.c \
//              -I../erdos_82/nauty2_9_1/ ../erdos_82/nauty2_9_1/nauty.a -lm
//
// Shared primitives for reduce_regular.c and reduce_regular_edges.c.
// All functions are static so this header can be included once per .c file.

#pragma once

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include "gtools.h"

#undef  MAXN
#define MAXN 64
#define M    1
#define NAUTY_BIT(v) (0x8000000000000000ULL >> (v))

// ---- regularity checking ----------------------------------------------------

static int is_regular_subset(graph *g, uint64_t subset, int size) {
    if (size < 2) return 0;
    int first_v   = __builtin_clzll(subset);
    int first_deg = __builtin_popcountll(*GRAPHROW(g, first_v, M) & subset);
    if ((size & 1) && (first_deg & 1)) return 0;
    uint64_t rem = subset ^ NAUTY_BIT(first_v);
    while (rem) {
        int v = __builtin_clzll(rem);
        if (__builtin_popcountll(*GRAPHROW(g, v, M) & subset) != first_deg)
            return 0;
        rem ^= NAUTY_BIT(v);
    }
    return 1;
}

// Count all regular induced subgraphs of size >= k (and <= max_k when max_k > 0).
// max_k=0 means no upper limit (check all sizes >= k).
// Optionally fills size_count[k..n], vertex_membership[0..n-1],
// edge_membership[0..n-1] (bitmask of neighbours co-appearing in any subgraph),
// non_edge_membership[0..n-1] (bitmask of non-neighbours in any subgraph).
// skip_v: if >= 0, skip all subsets containing that vertex (must equal n-1).
static int count_all_regular(graph *g, int n, int k, int max_k,
                              int *size_count, int *vertex_membership,
                              uint64_t *edge_membership,
                              uint64_t *non_edge_membership,
                              int skip_v) {
    int n_eff = (skip_v >= 0) ? n - 1 : n;
    int s_max = (max_k > 0 && max_k < n_eff) ? max_k : n_eff;
    int total = 0;
    for (int s = k; s <= s_max; s++) {
        int idx[MAXN];
        uint64_t bits[MAXN];
        for (int i = 0; i < s; i++) { idx[i] = i; bits[i] = NAUTY_BIT(i); }
        uint64_t mask = 0;
        for (int i = 0; i < s; i++) mask |= bits[i];
        while (1) {
            int first_deg = __builtin_popcountll(*GRAPHROW(g, idx[0], M) & mask);
            if (!((s & 1) && (first_deg & 1))) {
                int regular = 1;
                for (int i = 1; i < s; i++) {
                    if (__builtin_popcountll(*GRAPHROW(g, idx[i], M) & mask) != first_deg) {
                        regular = 0; break;
                    }
                }
                if (regular) {
                    total++;
                    if (size_count) size_count[s]++;
                    if (vertex_membership || edge_membership || non_edge_membership) {
                        for (int i = 0; i < s; i++) {
                            int v = idx[i];
                            if (vertex_membership) vertex_membership[v]++;
                            if (edge_membership)
                                edge_membership[v] |= (*GRAPHROW(g, v, M) & mask);
                            if (non_edge_membership)
                                non_edge_membership[v] |= (mask & ~(*GRAPHROW(g, v, M)) & ~NAUTY_BIT(v));
                        }
                    }
                }
            }
            int pos = s - 1;
            while (pos >= 0 && idx[pos] == n_eff - s + pos) pos--;
            if (pos < 0) break;
            if (__builtin_expect(pos == s - 1, 1)) {
                mask ^= bits[pos];
                idx[pos]++;  bits[pos] >>= 1;
                mask |= bits[pos];
            } else {
                for (int j = pos; j < s; j++) mask ^= bits[j];
                idx[pos]++;  bits[pos] >>= 1;
                for (int i = pos+1; i < s; i++) { idx[i] = idx[i-1]+1; bits[i] = bits[i-1] >> 1; }
                for (int j = pos; j < s; j++) mask |= bits[j];
            }
        }
    }
    return total;
}

// Count bipartite-regular induced subgraphs of size >= k (k must be even).
// Only balanced subsets (exactly s/2 vertices from A side 0..na-1 and s/2 from B side na..n-1).
// Same optional output args as count_all_regular. skip_v: skip subsets containing that vertex.
static int count_all_bipartite_regular(graph *g, int n, int na, int k, int max_k,
                                        int *size_count, int *vertex_membership,
                                        uint64_t *edge_membership,
                                        uint64_t *non_edge_membership,
                                        int skip_v) {
    int nb = n - na;
    int total = 0;
    int s_max = (max_k > 0 && max_k <= n) ? max_k : n;
    int m_min = k / 2;
    int m_max = s_max / 2;

    for (int m = m_min; m <= m_max; m++) {
        if (m > na || m > nb) break;

        int ia[MAXN];
        for (int i = 0; i < m; i++) ia[i] = i;

        int done_a = 0;
        while (!done_a) {
            int skip_a = 0;
            if (skip_v >= 0 && skip_v < na)
                for (int i = 0; i < m; i++) if (ia[i] == skip_v) { skip_a = 1; break; }

            if (!skip_a) {
                uint64_t ma = 0;
                for (int i = 0; i < m; i++) ma |= NAUTY_BIT(ia[i]);

                int ib[MAXN];
                for (int j = 0; j < m; j++) ib[j] = na + j;

                int done_b = 0;
                while (!done_b) {
                    int skip_b = 0;
                    if (skip_v >= na)
                        for (int j = 0; j < m; j++) if (ib[j] == skip_v) { skip_b = 1; break; }

                    if (!skip_b) {
                        uint64_t mb = 0;
                        for (int j = 0; j < m; j++) mb |= NAUTY_BIT(ib[j]);
                        uint64_t mask = ma | mb;

                        if (is_regular_subset(g, mask, 2 * m)) {
                            total++;
                            if (size_count) size_count[2 * m]++;
                            if (vertex_membership || edge_membership || non_edge_membership) {
                                for (int i = 0; i < m; i++) {
                                    int v = ia[i];
                                    if (vertex_membership) vertex_membership[v]++;
                                    if (edge_membership)
                                        edge_membership[v] |= (*GRAPHROW(g, v, M) & mask);
                                    if (non_edge_membership)
                                        non_edge_membership[v] |= (mask & ~(*GRAPHROW(g, v, M)) & ~NAUTY_BIT(v));
                                }
                                for (int j = 0; j < m; j++) {
                                    int v = ib[j];
                                    if (vertex_membership) vertex_membership[v]++;
                                    if (edge_membership)
                                        edge_membership[v] |= (*GRAPHROW(g, v, M) & mask);
                                    if (non_edge_membership)
                                        non_edge_membership[v] |= (mask & ~(*GRAPHROW(g, v, M)) & ~NAUTY_BIT(v));
                                }
                            }
                        }
                    }

                    int pos = m - 1;
                    while (pos >= 0 && ib[pos] == n - m + pos) pos--;
                    if (pos < 0) done_b = 1;
                    else { ib[pos]++; for (int j = pos+1; j < m; j++) ib[j] = ib[j-1]+1; }
                }
            }

            int pos = m - 1;
            while (pos >= 0 && ia[pos] == na - m + pos) pos--;
            if (pos < 0) done_a = 1;
            else { ia[pos]++; for (int i = pos+1; i < m; i++) ia[i] = ia[i-1]+1; }
        }
    }
    return total;
}

// ---- g6 helpers -------------------------------------------------------------

static int read_best_total_reg_from_file(const char *filename) {
    FILE *fp = fopen(filename, "r");
    if (!fp) return -1;
    int best = -1;
    char line[4096];
    while (fgets(line, sizeof(line), fp)) {
        int reg;
        if (sscanf(line, "  Best graph (depth %*d) - %d regular subgraph", &reg) == 1 ||
            sscanf(line, "  Best graph (step %*d) - %d regular subgraph", &reg) == 1) {
            if (best < 0 || reg < best) best = reg;
        }
    }
    fclose(fp);
    return best;
}

static void g6_of(graph *g, int n, char *buf, size_t bufsz) {
    char *s = ntog6(g, M, n);
    size_t len = strlen(s);
    if (len > 0 && s[len-1] == '\n') len--;
    if (len >= bufsz) len = bufsz - 1;
    memcpy(buf, s, len);
    buf[len] = '\0';
}
