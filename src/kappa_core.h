/* kappa_core.h -- the compatible-rows computation shared by pool_filter and extend_range_k_i.
 *
 * For a graph B (nb vertices, adjacency Bg[], bit v = vertex v) and its admissible ("depth-0") masks
 * mk[0..nm-1] for a target (OMEGA, ALPHA, forbidden regular sizes MINREG..KMAXREG): compat(i,j) decides
 * whether masks i and j can be the rows of two vertices adjacent to u (for some edge/non-edge between
 * them), mu_of() how many twins of one row can coexist, and kappa() the maximum-weight clique of the
 * compatibility graph (Lemma "compatible rows": deg(u) <= kappa(non-N(u))). All state is thread-local
 * (KC_TLS), so threads can run independent computations; a caller sets nb, Bg, mk, nm and allocates pl (nm*nm
 * bytes, 0xFF) and sets built = 0 for each new B. Moved out of pool_filter.c unchanged (2026-10-04). */
#ifndef KAPPA_CORE_H
#define KAPPA_CORE_H
/* KC_TLS: __thread for multi-threaded users (extend_range_k_i); single-threaded pool_filter defines it
 * empty before including, which keeps its hot loops on plain globals (measurably faster). */
#ifndef KC_TLS
#define KC_TLS __thread
#endif
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* g6_check (2026-10-29; here so every copy of the sources has it) -- validate one g6 token before it is decoded.
 *
 * A g6 string of order n (0 <= n <= 62) is one order character (63 + n) and ceil(n(n-1)/12) data characters, all in
 * 63..126, with the unused low bits of the last data character zero. The decoders in pool_filter / glue_mac read
 * whatever they are given, so a damaged string (2026-10-28: xargs stripped a '\', a g6 character, leaving a
 * 10-character "order-11" string) was tested as some other graph. g6_check returns the order, or -1 with *why set.
 * Orders >= 63 ('~' prefix) are not supported by these programs and are rejected; so is any order above maxn. */
static inline int g6_check(const char *s, int maxn, const char **why) {
    int c0 = (unsigned char)s[0];
    if (c0 < 63 || c0 > 126) { *why = "order character outside 63-126"; return -1; }
    if (c0 == 126) { *why = "order >= 63 is not supported"; return -1; }
    int n = c0 - 63;
    if (n > maxn) { *why = "order above this program's limit"; return -1; }
    size_t bits = (size_t)n * (n - 1) / 2, want = 1 + (bits + 5) / 6, len = strlen(s);
    if (len != want) { *why = "length does not match the order"; return -1; }
    for (size_t i = 1; i < len; i++)
        if ((unsigned char)s[i] < 63 || (unsigned char)s[i] > 126) { *why = "character outside 63-126"; return -1; }
    if (bits % 6 && ((s[len - 1] - 63) & ((1 << (6 - bits % 6)) - 1))) { *why = "nonzero padding bits"; return -1; }
    return n;
}

/* KC_MAXN: the largest B order (the first pilot's choice, 2026-10-02; no other reason recorded). Overridable (2026-11-13):
 * bin/pool_filter_n26 is built with -DKC_MAXN=26 (B = co-W2 at 26 picks); every other build keeps 24. The real bound is the
 * 32-bit adjacency words: B + v + up to 4 A vertices (quad test) <= 31 (pool_filter refuses nb + 3 > 31; mu_of clamps MUCAP to
 * 31 - nb - 1); pool_filter's 64-byte g6 key buffer holds orders <= 27. compat_slow's g[] overflowed for nb >= 22 until
 * 2026-11-13 (fixed; tests/test_compat_slow_asan.sh). */
#ifndef KC_MAXN
#define KC_MAXN 24
#endif
static KC_TLS int KMAXREG = 1 << 20;   /* --maxreg M: forbid regular subsets only of size MINREG..M (eq: M = MINREG) */
static KC_TLS int OMEGA, ALPHA, MINREG = 6;
static KC_TLS long NODE_LIMIT = 50000000;
static KC_TLS int MUCAP = 18;

static int bad_containing(const uint32_t *adj, int n, uint32_t fixed) {
    uint32_t all = (1u << n) - 1, rest = all & ~fixed, t = 0;
    do {
        uint32_t S = t | fixed; int sz = __builtin_popcount(S);
        int regsz = (sz >= MINREG && sz <= KMAXREG);
        if (sz == OMEGA || sz == ALPHA || regsz) {
            uint32_t u = S; int v0 = __builtin_ctz(u); int d0 = __builtin_popcount(adj[v0] & S), reg = 1;
            u &= u - 1;
            while (u) { int v = __builtin_ctz(u); u &= u - 1; if (__builtin_popcount(adj[v] & S) != d0) { reg = 0; break; } }
            if (reg) {
                if (regsz) return 1;
                if (sz == OMEGA && d0 == sz - 1) return 1;
                if (sz == ALPHA && d0 == 0) return 1;
            }
        }
        t = (t - rest) & rest;
    } while (t);
    return 0;
}

static KC_TLS int nb;                     /* order of B */
static KC_TLS uint32_t Bg[KC_MAXN];
static KC_TLS uint32_t *mk; static KC_TLS int nm;
static KC_TLS uint8_t *pl;                /* pair labels nm*nm, 0xFF unknown, else 1 if compatible */
static KC_TLS long nodes;

/* Fast pair test (default; --slow-compat restores the direct one). B + u + a1 + a2 with a1's row
 * m1' = m1 + u, a2's m2' = m2 + u: a forbidden set through both a1 and a2 is T = S + a1 + a2 with
 * S a subset of B + u, regular of some degree d (sizes MINREG..KMAXREG; d = |T| - 1 for an
 * OMEGA-clique, d = 0 for an ALPHA-independent set). Then every v in S needs
 * deg_S(v) + [v in m1'] + [v in m2'] = d, i.e. deg_S(v) in {d-2, d-1, d}: with D2/D1 the vertices
 * of degree d-2/d-1, m1' & m2' & S = D2 and (m1' ^ m2') & S = D1; and a1, a2 need
 * |m1' & S| + e = |m2' & S| + e = d (e = the a1-a2 edge). The (S, D2, D1, d) satisfying the
 * degree condition are listed once per B, so each pair costs a scan of that list instead of an
 * enumeration of all subsets. The list is bucketed by its pattern on the first KB vertices (per
 * vertex: not in S / in D0 / D1 / D2); a pair fixes that pattern for each S-trace T on those
 * vertices, so it scans only the 2^KB matching buckets. --check-compat compares the two tests on
 * every pair. */
static KC_TLS int FASTCOMPAT = 1, CHECKCOMPAT = 0;
static KC_TLS uint32_t *eS, *eD2, *eD1; static KC_TLS int8_t *eDeg; static KC_TLS long ne, necap; static KC_TLS int built;
static KC_TLS int KB; static KC_TLS long *boff, nscap; static KC_TLS uint32_t *sS, *sD2, *sD1, *ekey; static KC_TLS int8_t *sDeg;
static void push_entry(uint32_t S, uint32_t D2, uint32_t D1, int d) {
    if (ne == necap) {
        necap = necap ? 2 * necap : 4096;
        eS = realloc(eS, necap * sizeof *eS); eD2 = realloc(eD2, necap * sizeof *eD2);
        eD1 = realloc(eD1, necap * sizeof *eD1); eDeg = realloc(eDeg, necap * sizeof *eDeg);
    }
    eS[ne] = S; eD2[ne] = D2; eD1[ne] = D1; eDeg[ne] = (int8_t)d; ne++;
}
/* KC_ENTRY_MUST (2026-10-15, incremental tables): keep only entries whose S contains every vertex of this mask (0 = all).
 * KC_INIT_BAD / KC_PIDX / KC_PN: fill_pairs_bulk starts row pair (i, j) from the parent's caught-bits
 * KC_INIT_BAD[KC_PIDX[i] * KC_PN + KC_PIDX[j]] (bit e: caught with edge choice e) instead of 0 -- with KC_ENTRY_MUST =
 * the new vertex, the child's table is the parent's plus the entries through the new vertex (a pair caught in the parent
 * stays caught; one the parent allowed can only be caught through the new vertex). KC_KEEP_BAD: if set, receives the
 * nm x nm caught-bits array (the caller frees it) for this graph's own children. */
static KC_TLS uint32_t KC_ENTRY_MUST = 0;
static KC_TLS const uint8_t *KC_INIT_BAD = 0; static KC_TLS const int *KC_PIDX = 0; static KC_TLS int KC_PN = 0;
static KC_TLS uint8_t **KC_KEEP_BAD = 0;
static KC_TLS uint64_t **KC_KEEP_PLANES = 0;   /* 2026-11-06 prototype: if set, receives the two caught-pair bit planes (2 x nm x ((nm+63)/64) words) */
static void build_entries(void) {
    int n0 = nb + 1; int deg[KC_MAXN + 1];       /* base graph B + u, u = vertex nb, isolated in the base */
    ne = 0;
    for (uint32_t S = 0; S < (1u << n0); S++) {
        if ((S & KC_ENTRY_MUST) != KC_ENTRY_MUST) continue;
        int s = __builtin_popcount(S) + 2;
        int regsz = (s >= MINREG && s <= KMAXREG);
        if (!regsz && s != OMEGA && s != ALPHA) continue;
        int dmin = 1 << 20, dmax = 0;
        for (uint32_t w = S; w; w &= w - 1) {
            int v = __builtin_ctz(w), dv = v < nb ? __builtin_popcount(Bg[v] & S) : 0;
            deg[v] = dv; if (dv < dmin) dmin = dv; if (dv > dmax) dmax = dv;
        }
        int dlo = dmax, dhi = dmin + 2 < s - 1 ? dmin + 2 : s - 1;
        for (int d = dlo; d <= dhi; d++) {
            if (!regsz && !(s == OMEGA && d == s - 1) && !(s == ALPHA && d == 0)) continue;
            uint32_t D2 = 0, D1 = 0;
            for (uint32_t w = S; w; w &= w - 1) {
                int v = __builtin_ctz(w);
                if (deg[v] == d - 2) D2 |= 1u << v; else if (deg[v] == d - 1) D1 |= 1u << v;
            }
            /* a caught pair has |m1' & S| = |m2' & S| = |D2| + |D1| / 2 and e = d - that: an entry with odd |D1| or
             * e outside {0, 1} catches no pair in either pair test, so it is not stored (2026-10-11) */
            int h = __builtin_popcount(D1), e = d - __builtin_popcount(D2) - h / 2;
            if ((h & 1) || e < 0 || e > 1) continue;
            push_entry(S, D2, D1, d);
        }
    }
    built = 1;
}
/* The bucket index used only by compat_fast (2026-10-11: built separately, so the bulk table skips it -- sorting the
 * entries into 4^KB buckets was a large share of a bulk-table B). built: 0 nothing, 1 entries, 2 entries + buckets. */
static void build_buckets(void) {
    int n0 = nb + 1;
    /* bucket by key = 2 bits per vertex v < KB: 0 if v not in S, else 1 + (number of rows v must be in) */
    KB = n0 < 8 ? n0 : 8; long nkeys = 1L << (2 * KB);
    boff = realloc(boff, (nkeys + 1) * sizeof *boff); memset(boff, 0, (nkeys + 1) * sizeof *boff);
    if (ne > nscap) {
        nscap = ne; sS = realloc(sS, ne * sizeof *sS); sD2 = realloc(sD2, ne * sizeof *sD2);
        sD1 = realloc(sD1, ne * sizeof *sD1); sDeg = realloc(sDeg, ne * sizeof *sDeg); ekey = realloc(ekey, ne * sizeof *ekey);
    }
    for (long q = 0; q < ne; q++) {
        uint32_t key = 0;
        for (int v = 0; v < KB; v++) if (eS[q] >> v & 1)
            key |= (uint32_t)(1 + (eD2[q] >> v & 1) * 2 + (eD1[q] >> v & 1)) << (2 * v);
        ekey[q] = key; boff[key + 1]++;
    }
    for (long k = 0; k < nkeys; k++) boff[k + 1] += boff[k];
    for (long q = 0; q < ne; q++) {
        long at = boff[ekey[q]]++;
        sS[at] = eS[q]; sD2[at] = eD2[q]; sD1[at] = eD1[q]; sDeg[at] = eDeg[q];
    }
    for (long k = nkeys; k > 0; k--) boff[k] = boff[k - 1];    /* restore bucket starts */
    boff[0] = 0;
    built = 2;
}
static int compat_fast(int i, int j) {
    if (built < 2) { if (!built) build_entries(); build_buckets(); }
    uint32_t m1 = mk[i] | (1u << nb), m2 = mk[j] | (1u << nb), both = m1 & m2, one = m1 ^ m2;
    uint32_t keys[256]; keys[0] = 0;
    for (uint32_t T = 1; T < (1u << KB); T++) {
        int v = __builtin_ctz(T);
        keys[T] = keys[T & (T - 1)] | (uint32_t)(1 + (m1 >> v & 1) + (m2 >> v & 1)) << (2 * v);
    }
    int bad0 = 0, bad1 = 0;
    for (uint32_t T = 0; T < (1u << KB); T++) {
        long lo = boff[keys[T]], hi = boff[keys[T] + 1];
        for (long q = lo; q < hi; q++) {
            uint32_t S = sS[q];
            if ((both & S) != sD2[q] || (one & S) != sD1[q]) continue;
            int c = __builtin_popcount(m1 & S);
            if (c != __builtin_popcount(m2 & S)) continue;           /* a1 and a2 need the same degree */
            int e = sDeg[q] - c;
            if (e == 0) bad0 = 1; else if (e == 1) bad1 = 1;
            if (bad0 && bad1) return 0;
        }
    }
    return 1;
}

/* 2026-11-06 prototype: compat_fast's two answers separately -- bit e set iff the pair is clean with a1-a2 edge e */
static int compat_bits_fast(int i, int j) {
    if (built < 2) { if (!built) build_entries(); build_buckets(); }
    uint32_t m1 = mk[i] | (1u << nb), m2 = mk[j] | (1u << nb), both = m1 & m2, one = m1 ^ m2;
    uint32_t keys[256]; keys[0] = 0;
    for (uint32_t T = 1; T < (1u << KB); T++) {
        int v = __builtin_ctz(T);
        keys[T] = keys[T & (T - 1)] | (uint32_t)(1 + (m1 >> v & 1) + (m2 >> v & 1)) << (2 * v);
    }
    int bad0 = 0, bad1 = 0;
    for (uint32_t T = 0; T < (1u << KB) && !(bad0 && bad1); T++) {
        long lo = boff[keys[T]], hi = boff[keys[T] + 1];
        for (long q = lo; q < hi; q++) {
            uint32_t S = sS[q];
            if ((both & S) != sD2[q] || (one & S) != sD1[q]) continue;
            int c = __builtin_popcount(m1 & S);
            if (c != __builtin_popcount(m2 & S)) continue;
            int e = sDeg[q] - c;
            if (e == 0) bad0 = 1; else if (e == 1) bad1 = 1;
        }
    }
    return (!bad0) | ((!bad1) << 1);
}

static int compat_slow(int i, int j) {
    int u = nb, a1 = nb + 1, a2 = nb + 2, ok = 0;
    for (int e = 0; e < 2 && !ok; e++) {
        uint32_t g[KC_MAXN + 8]; memcpy(g, Bg, sizeof(uint32_t) * nb);   /* + 8: vertices u, a1, a2 at nb..nb+2 (was g[KC_MAXN] until 2026-11-13: overflow for nb >= 22) */
        g[u] = (1u << a1) | (1u << a2);
        g[a1] = mk[i] | (1u << u); g[a2] = mk[j] | (1u << u);
        for (int v = 0; v < nb; v++) {
            if (mk[i] >> v & 1) g[v] |= 1u << a1;
            if (mk[j] >> v & 1) g[v] |= 1u << a2;
        }
        if (e) { g[a1] |= 1u << a2; g[a2] |= 1u << a1; }
        if (!bad_containing(g, nb + 3, (1u << a1) | (1u << a2))) ok = 1;
    }
    return ok;
}

static int compat(int i, int j) {
    if (i > j) { int x = i; i = j; j = x; }
    long id = (long)i * nm + j;
    if (pl[id] != 0xFF) return pl[id];
    int ok = FASTCOMPAT ? compat_fast(i, j) : compat_slow(i, j);
    if (CHECKCOMPAT && ok != compat_slow(i, j)) {
        fprintf(stderr, "pool_filter: compat mismatch (fast %d) on rows %u %u\n", ok, mk[i], mk[j]); exit(3);
    }
    return pl[id] = ok;
}

/* Bulk pair table (2026-10-11): the same test as compat_fast for every pair at once, entry by entry instead of pair
 * by pair. For an entry (S, D2, D1, d) a pair (m1, m2) is caught iff, with traces t = m & S (u included), t1 & t2 = D2,
 * t1 ^ t2 = D1 and |t1| = |t2|: so t1 = D2 + X, t2 = D2 + (D1 - X) with |X| = |D1| / 2, and e = d - |t1| =
 * d - |D2| - |D1| / 2 is fixed by the entry (an entry with odd |D1| or e outside {0, 1} catches nothing). Each entry
 * scans the rows once for traces of that shape and pairs each with the complementary trace. A pair is incompatible
 * iff it is caught with e = 0 and with e = 1 (as in compat_fast). Fills pl for every pair; --check-compat compares
 * each pair with compat_slow. The matching rows of an entry are grouped by trace in a small hash table (2026-10-14;
 * before, every row was compared with every other, k^2 per entry): a group of trace t pairs with the group of trace
 * D2 + (D1 - t), each unordered pair of groups once -- the same pairs as before. */
static KC_TLS int BULKCOMPAT = 1;
/* KC_GPU builds (-DKC_GPU, linked with kappa_gpu.cu): GPUCOMPAT = 1 makes fill_pairs_bulk build the entries and the
 * incompatible-pair bitset on a CUDA device (kgpu_incompat, the same test); more rows than its shared memory takes
 * fall back to the CPU loop below (counted in gpu_fallbacks); a CUDA error exits with code 4. */
static KC_TLS int GPUCOMPAT = 0; static KC_TLS long gpu_fallbacks;
#ifdef KC_GPU
int kgpu_incompat(int nb, const uint32_t *Bg, int minreg, int kmaxreg, int omega, int alpha, int n, const uint32_t *m,
                  uint32_t *inc);
int kgpu_caught(int nb, const uint32_t *Bg, int minreg, int kmaxreg, int omega, int alpha, uint32_t must, int n,
                const uint32_t *m, uint32_t *out0, uint32_t *out1);
int kgpu_devices(void);
#endif
__attribute__((unused)) static void fill_pairs_bulk(void) {
    int n = nm;
    if (n == 0) return;
#ifdef KC_GPU
    if (GPUCOMPAT && !KC_INIT_BAD && !KC_KEEP_BAD) {     /* the incremental table runs on the CPU */
        int W = (n + 31) / 32; uint32_t *m = malloc(sizeof(uint32_t) * n), *inc = malloc(sizeof(uint32_t) * (size_t)n * W);
        for (int r = 0; r < n; r++) m[r] = mk[r] | (1u << nb);
        int rc = kgpu_incompat(nb, Bg, MINREG, KMAXREG, OMEGA, ALPHA, n, m, inc);
        if (rc == 1) { fprintf(stderr, "kappa_core: CUDA error in the pair table\n"); exit(4); }
        if (rc == 0) {
            for (int i = 0; i < n; i++) for (int j = i; j < n; j++) {
                int ok = !(inc[(size_t)i * W + (j >> 5)] >> (j & 31) & 1);
                if (CHECKCOMPAT && ok != compat_slow(i, j)) {
                    fprintf(stderr, "pool_filter: gpu compat mismatch (gpu %d) on rows %u %u\n", ok, mk[i], mk[j]); exit(3);
                }
                pl[(long)i * n + j] = (uint8_t)ok;
            }
            free(m); free(inc); return;
        }
        gpu_fallbacks++; free(m); free(inc);                  /* rc == 2: too many rows for the GPU kernel */
    }
    if (GPUCOMPAT && (KC_INIT_BAD || KC_KEEP_BAD)) {        /* incremental / kept tables: both caught bitsets back */
        int W = (n + 31) / 32; uint32_t *m = malloc(sizeof(uint32_t) * n);
        uint32_t *o0 = malloc(sizeof(uint32_t) * (size_t)n * W), *o1 = malloc(sizeof(uint32_t) * (size_t)n * W);
        for (int r = 0; r < n; r++) m[r] = mk[r] | (1u << nb);
        int rc = kgpu_caught(nb, Bg, MINREG, KMAXREG, OMEGA, ALPHA, KC_ENTRY_MUST, n, m, o0, o1);
        if (rc == 1) { fprintf(stderr, "kappa_core: CUDA error in the pair table\n"); exit(4); }
        if (rc == 0) {
            uint8_t *bad = calloc((size_t)n * n, 1);
            for (int i = 0; i < n; i++) {
                const uint8_t *pr = KC_INIT_BAD ? KC_INIT_BAD + (long)KC_PIDX[i] * KC_PN : NULL; uint8_t *br = bad + (long)i * n;
                for (int j = 0; j < n; j++) {
                    uint8_t v = (uint8_t)((o0[(size_t)i * W + (j >> 5)] >> (j & 31) & 1) | ((o1[(size_t)i * W + (j >> 5)] >> (j & 31) & 1) << 1));
                    br[j] = pr ? (uint8_t)(v | pr[KC_PIDX[j]]) : v;
                }
            }
            for (int i = 0; i < n; i++) for (int j = i; j < n; j++) {
                int ok = bad[(long)i * n + j] != 3;
                if (CHECKCOMPAT && ok != compat_slow(i, j)) {
                    fprintf(stderr, "pool_filter: gpu compat mismatch (gpu %d) on rows %u %u\n", ok, mk[i], mk[j]); exit(3);
                }
                pl[(long)i * n + j] = (uint8_t)ok;
            }
            if (KC_KEEP_BAD) *KC_KEEP_BAD = bad; else free(bad);
            free(m); free(o0); free(o1); return;
        }
        gpu_fallbacks++; free(m); free(o0); free(o1);         /* rc == 2: the CPU loop below */
    }
#endif
    if (!built) build_entries();
    uint32_t *m = malloc(sizeof(uint32_t) * n), *qt = malloc(sizeof(uint32_t) * n); int *ql = malloc(sizeof(int) * n);
    int hcap = 16; while (hcap < 2 * n) hcap *= 2;          /* trace hash: slots hold the trace and its group's first row */
    uint32_t *hkey = malloc(sizeof(uint32_t) * hcap); int *hhead = malloc(sizeof(int) * hcap), *nxt = malloc(sizeof(int) * n);
    int *used = malloc(sizeof(int) * n);
    for (int r = 0; r < n; r++) m[r] = mk[r] | (1u << nb);
    /* column bitsets over the rows (2026-10-27): an entry's matching rows -- trace t = m & S with D2 inside t and nothing
     * of S outside D2 | D1 -- are the AND of the columns of D2 and the complements of the columns of S - (D2 | D1),
     * a few word operations instead of a test of every row; then |t & D1| = h on those (the same rows, in the same
     * order). Column nb (u) holds every row. */
    int WB = (n + 63) / 64; uint64_t *colb = calloc((size_t)(nb + 1) * WB, 8), *cand = malloc(8 * (size_t)WB);
    for (int r = 0; r < n; r++) for (uint32_t q = m[r]; q; q &= q - 1) colb[(long)__builtin_ctz(q) * WB + r / 64] |= 1ULL << (r % 64);
    uint64_t lastw = (n % 64) ? (1ULL << (n % 64)) - 1 : ~0ULL;
    /* 2026-11-06 prototype: the caught pairs live in two bit planes (plane e, row i, bit j: pair (i, j) caught with edge
     * choice e), symmetric, diagonal included; the byte table of before is only produced at the end if asked for */
    uint64_t *plane = calloc((size_t)2 * n * WB, 8), *g1b = malloc(8 * (size_t)WB), *g2b = malloc(8 * (size_t)WB);
    if (KC_INIT_BAD)
        for (int i = 0; i < n; i++) { const uint8_t *pr = KC_INIT_BAD + (long)KC_PIDX[i] * KC_PN;
            for (int j = 0; j < n; j++) { uint8_t v = pr[KC_PIDX[j]];
                if (v & 1) plane[(size_t)i * WB + j / 64] |= 1ULL << (j % 64);
                if (v & 2) plane[(size_t)n * WB + (size_t)i * WB + j / 64] |= 1ULL << (j % 64); } }
    for (long q = 0; q < ne; q++) {
        uint32_t S = eS[q], D2 = eD2[q], D1 = eD1[q], U = D2 | D1;
        int h = __builtin_popcount(D1);
        if (h & 1) continue;
        h /= 2;
        int e = eDeg[q] - __builtin_popcount(D2) - h;
        if (e != 0 && e != 1) continue;
        int k = 0;
#ifdef KC_ROWSCAN
        for (int r = 0; r < n; r++) {
            uint32_t t = m[r] & S;
            if ((t & D2) == D2 && !(t & ~U) && __builtin_popcount(t & D1) == h) { ql[k] = r; qt[k] = t; k++; }
        }
#else
        { uint64_t any = 0;
          for (int w = 0; w < WB; w++) cand[w] = ~0ULL; cand[WB - 1] &= lastw;
          for (uint32_t q = D2; q; q &= q - 1) { const uint64_t *c = colb + (long)__builtin_ctz(q) * WB; any = 0; for (int w = 0; w < WB; w++) any |= (cand[w] &= c[w]); if (!any) break; }
          if (D2 && !any) continue;
          for (uint32_t q = S & ~U; q; q &= q - 1) { const uint64_t *c = colb + (long)__builtin_ctz(q) * WB; any = 0; for (int w = 0; w < WB; w++) any |= (cand[w] &= ~c[w]); if (!any) break; }
          if ((S & ~U) && !any) continue;
          for (int w = 0; w < WB; w++) for (uint64_t c = cand[w]; c; c &= c - 1) { int r = w * 64 + __builtin_ctzll(c);
              uint32_t t = m[r] & S; if (__builtin_popcount(t & D1) == h) { ql[k] = r; qt[k] = t; k++; } } }
#endif
        if (!k) continue;
        int c = 16; while (c < 2 * k) c *= 2;                 /* table size for this entry (<= hcap) */
        int sh = 32 - __builtin_ctz((unsigned)c), nu = 0;
        for (int x = 0; x < c; x++) hhead[x] = -1;
        for (int a = 0; a < k; a++) {                         /* group the rows by trace (chains through nxt) */
            uint32_t x = (qt[a] * 0x9E3779B1u) >> sh;
            while (hhead[x] >= 0 && hkey[x] != qt[a]) x = (x + 1) & (c - 1);
            if (hhead[x] < 0) { hkey[x] = qt[a]; used[nu++] = (int)x; }
            nxt[a] = hhead[x]; hhead[x] = a;
        }
        for (int g = 0; g < nu; g++) {
            uint32_t t = hkey[used[g]], want = D2 | (D1 & ~t);
            if (t > want) continue;                           /* each unordered pair of groups once */
            uint32_t x = (want * 0x9E3779B1u) >> sh;
            while (hhead[x] >= 0 && hkey[x] != want) x = (x + 1) & (c - 1);
            if (hhead[x] < 0) continue;
            int k1 = 0, k2 = 0;
            for (int a = hhead[used[g]]; a >= 0; a = nxt[a]) k1++;
            for (int b = hhead[x]; b >= 0; b = nxt[b]) k2++;
#ifndef PLANE_NUM
#define PLANE_NUM 1   /* bitset path when k1 k2 > PLANE_NUM (k1 + k2) WB / PLANE_DEN (1: best of 0, 1, 1/4, 1/16, 4 on 2,000 order-12 A) */
#endif
#ifndef PLANE_DEN
#define PLANE_DEN 1
#endif
            uint64_t *P = plane + (size_t)e * n * WB;
            if ((long)k1 * k2 * PLANE_DEN <= (long)PLANE_NUM * (k1 + k2) * WB) {   /* small group pair: pair by pair */
                for (int a = hhead[used[g]]; a >= 0; a = nxt[a])
                    for (int b = hhead[x]; b >= 0; b = nxt[b]) { int ra = ql[a], rb = ql[b];
                        P[(size_t)ra * WB + rb / 64] |= 1ULL << (rb % 64); P[(size_t)rb * WB + ra / 64] |= 1ULL << (ra % 64); }
            } else {                                          /* large: whole group bitsets OR-ed into the rows */
                memset(g1b, 0, 8 * (size_t)WB); memset(g2b, 0, 8 * (size_t)WB);
                for (int a = hhead[used[g]]; a >= 0; a = nxt[a]) g1b[ql[a] / 64] |= 1ULL << (ql[a] % 64);
                for (int b = hhead[x]; b >= 0; b = nxt[b]) g2b[ql[b] / 64] |= 1ULL << (ql[b] % 64);
                for (int a = hhead[used[g]]; a >= 0; a = nxt[a]) { uint64_t *row = P + (size_t)ql[a] * WB; for (int w = 0; w < WB; w++) row[w] |= g2b[w]; }
                for (int b = hhead[x]; b >= 0; b = nxt[b]) { uint64_t *row = P + (size_t)ql[b] * WB; for (int w = 0; w < WB; w++) row[w] |= g1b[w]; }
            }
        }
    }
    {   /* compatibility: a pair is incompatible iff caught with e = 0 and with e = 1 (as in compat_fast) */
        const uint64_t *P0 = plane, *P1 = plane + (size_t)n * WB;
        for (int i = 0; i < n; i++) { const uint64_t *r0 = P0 + (size_t)i * WB, *r1 = P1 + (size_t)i * WB; uint8_t *pr = pl + (long)i * n;
            for (int j = i; j < n; j++) {
                int ok = !((r0[j / 64] & r1[j / 64]) >> (j % 64) & 1);
                if (CHECKCOMPAT && ok != compat_slow(i, j)) {
                    fprintf(stderr, "pool_filter: bulk compat mismatch (bulk %d) on rows %u %u\n", ok, mk[i], mk[j]); exit(3);
                }
                pr[j] = (uint8_t)ok;
            } }
        if (KC_KEEP_BAD) {   /* the byte table (bit e = caught with e), for callers that still read it */
            uint8_t *bad = malloc((size_t)n * n ? (size_t)n * n : 1);
            for (int i = 0; i < n; i++) { const uint64_t *r0 = P0 + (size_t)i * WB, *r1 = P1 + (size_t)i * WB; uint8_t *br = bad + (long)i * n;
                for (int j = 0; j < n; j++) br[j] = (uint8_t)(((r0[j / 64] >> (j % 64)) & 1) | (((r1[j / 64] >> (j % 64)) & 1) << 1)); }
            *KC_KEEP_BAD = bad;
        }
        if (KC_KEEP_PLANES) *KC_KEEP_PLANES = plane; else free(plane);
        free(g1b); free(g2b);
    }
    free(m); free(qt); free(ql); free(hkey); free(hhead); free(nxt); free(used); free(colb); free(cand);
}

/* Targeted forbidden-set test (2026-10-15; glue_mac's reg_dfs/bad_with_set without the Q condition, kc_ names so that
 * glue_mac.c can include this header): is there a forbidden set -- regular of size MINREG..KMAXREG, an OMEGA-clique or
 * an ALPHA-independent set -- containing every vertex of F? Same answer as bad_containing(adj, n, F), by an
 * include/exclude search with degree propagation instead of enumerating every subset. */
static int kc_reg_dfs(const uint32_t *adj, uint32_t S, uint32_t rem, int r) {
    for (;;) {
        int nS = __builtin_popcount(S);
        if (nS > KMAXREG || nS + __builtin_popcount(rem) < MINREG) return 0;
        uint32_t rem0 = rem;
        for (uint32_t q = S; q; q &= q - 1) {
            int x = __builtin_ctz(q), d = __builtin_popcount(adj[x] & S), c = __builtin_popcount(adj[x] & rem);
            if (d > r || d + c < r) return 0;
            if (c == 0) continue;
            if (d == r) rem &= ~adj[x];
            else if (d + c == r) { S |= adj[x] & rem; rem &= ~adj[x]; }
        }
        for (uint32_t q = rem; q; q &= q - 1) {
            int c = __builtin_ctz(q), d = __builtin_popcount(adj[c] & S);
            if (d > r || d + __builtin_popcount(adj[c] & rem) < r) rem &= ~(1u << c);
        }
        if (rem == rem0) break;
    }
    int nS = __builtin_popcount(S), all_eq = 1, best_x = -1, best_c = 99;
    for (uint32_t q = S; q; q &= q - 1) {
        int x = __builtin_ctz(q), d = __builtin_popcount(adj[x] & S);
        if (d != r) { all_eq = 0; int c = __builtin_popcount(adj[x] & rem); if (c && c < best_c) { best_c = c; best_x = x; } }
    }
    if (all_eq && nS >= MINREG && nS <= KMAXREG) return 1;
    if (!rem) return 0;
    uint32_t pick = best_x >= 0 ? (adj[best_x] & rem) : rem, b = pick & -pick;
    if (kc_reg_dfs(adj, S | b, rem & ~b, r)) return 1;
    return kc_reg_dfs(adj, S, rem & ~b, r);
}
static int kc_clique_dfs(const uint32_t *adj, uint32_t cand, int need) {
    if (need == 0) return 1;
    if (__builtin_popcount(cand) < need) return 0;
    for (uint32_t q = cand; q; q &= q - 1) {
        int x = __builtin_ctz(q); cand &= ~(1u << x);
        if (kc_clique_dfs(adj, cand & adj[x], need - 1)) return 1;
        if (__builtin_popcount(cand) < need) return 0;
    }
    return 0;
}
static int kc_bad_with(const uint32_t *adj, int n, uint32_t F) {
    uint32_t all = (n >= 32) ? 0xffffffffu : ((1u << n) - 1), others = all & ~F; int f = __builtin_popcount(F);
    uint32_t cn = others, ci = others, cadj[32]; int isK = 1, isI = 1;
    for (int x = 0; x < n; x++) cadj[x] = ~adj[x] & all & ~(1u << x);
    for (uint32_t q = F; q; q &= q - 1) { int x = __builtin_ctz(q); cn &= adj[x]; ci &= cadj[x];
        if ((adj[x] & F) != (F & ~(1u << x))) isK = 0;
        if (adj[x] & F) isI = 0; }
    if (OMEGA >= f && isK && kc_clique_dfs(adj, cn, OMEGA - f)) return 1;
    if (ALPHA >= f && isI && kc_clique_dfs(cadj, ci, ALPHA - f)) return 1;
    int dmin = 99; for (uint32_t q = F; q; q &= q - 1) { int d = __builtin_popcount(adj[__builtin_ctz(q)] & all); if (d < dmin) dmin = d; }
    /* r = 0 (independent sets of >= MINREG vertices through F) holds an I_ALPHA through F when ALPHA <= MINREG, which
     * the unconditional check above already looked for */
    int r0 = (ALPHA <= MINREG && ALPHA >= f) ? 1 : 0;
    for (int r = r0; r < n && r <= dmin; r++) {
        uint32_t rem = 0;
        for (uint32_t q = others; q; q &= q - 1) { int x = __builtin_ctz(q); if (__builtin_popcount(adj[x] & all) >= r) rem |= 1u << x; }
        if (kc_reg_dfs(adj, F, rem, r)) return 1;
    }
    return 0;
}

/* mu(m): largest r such that r twins with row m (each adjacent to u and to m) can coexist with B + u for some graph among
 * the twins; capped at MUCAP.
 * Old version (KC_OLD_MU, kept for comparison): DFS adding one twin at a time, trying every adjacency to the earlier
 * twins, each tested with the exhaustive bad_containing.
 * New version (2026-10-15): twins have the same neighbours in B + u, so in any regular induced subgraph the twins in it
 * induce a regular graph themselves; and if two twins cannot be adjacent (resp. non-adjacent) with B + u, no two twins
 * can be, so every twin set is independent (resp. a clique) -- one graph per size, tested in turn (a forbidden set in
 * the t-twin graph stays in every larger one, so the first failure ends it). Only when both pair choices are allowed is
 * the DFS over adjacencies needed. Every test is the targeted kc_bad_with (sets through the newest twin). */
static int twins_dfs(uint32_t *g, int n, int r, uint32_t m) {
    if (r >= MUCAP) return r;
    int w = n, prev = n - (nb + 1), best_r = r;
    for (uint32_t p = 0; p < (1u << prev); p++) {
        uint32_t g2[KC_MAXN + 8]; memcpy(g2, g, sizeof(uint32_t) * n);
        g2[w] = m | (1u << nb) | (p << (nb + 1));
        g2[nb] |= 1u << w;
        for (int v = 0; v < nb; v++) if (m >> v & 1) g2[v] |= 1u << w;
        for (int q = 0; q < prev; q++) if (p >> q & 1) g2[nb + 1 + q] |= 1u << w;
#ifdef KC_OLD_MU
        int bad = bad_containing(g2, n + 1, 1u << w);
#else
        int bad = kc_bad_with(g2, n + 1, 1u << w);
#endif
        if (!bad) {
            int rr = twins_dfs(g2, n + 1, r + 1, m);
            if (rr > best_r) best_r = rr;
            if (best_r >= MUCAP) return best_r;
        }
    }
    return best_r;
}
/* add one twin with row m to g (order n), joined to the earlier twins by mask p; returns the new order */
static int kc_add_twin(uint32_t *g, int n, uint32_t m, uint32_t p) {
    int w = n, prev = n - (nb + 1);
    g[w] = m | (1u << nb) | (p << (nb + 1));
    g[nb] |= 1u << w;
    for (int v = 0; v < nb; v++) if (m >> v & 1) g[v] |= 1u << w;
    for (int q = 0; q < prev; q++) if (p >> q & 1) g[nb + 1 + q] |= 1u << w;
    return n + 1;
}
static int mu_of(uint32_t m) {
    if (nb + 1 + MUCAP > 31) MUCAP = 31 - nb - 1;
    uint32_t g[KC_MAXN + 8]; memcpy(g, Bg, sizeof(uint32_t) * nb);
    g[nb] = 0;
#ifdef KC_OLD_MU
    return twins_dfs(g, nb + 1, 0, m);
#else
    if (MUCAP <= 1) return twins_dfs(g, nb + 1, 0, m);
    uint32_t g1[KC_MAXN + 8]; memcpy(g1, g, sizeof(uint32_t) * (nb + 1));
    int n1 = kc_add_twin(g1, nb + 1, m, 0);
    if (kc_bad_with(g1, n1, 1u << (n1 - 1))) return 0;        /* no twin at all: m is not a row */
    int ok[2];                                                 /* can two twins be non-adjacent / adjacent? */
    for (int e = 0; e < 2; e++) { uint32_t g2[KC_MAXN + 8]; memcpy(g2, g1, sizeof(uint32_t) * n1);
        int n2 = kc_add_twin(g2, n1, m, (uint32_t)e); ok[e] = !kc_bad_with(g2, n2, 1u << (n2 - 1)); }
    if (!ok[0] && !ok[1]) return 1;
    if (ok[0] && ok[1]) return twins_dfs(g, nb + 1, 0, m);
    int e = ok[1];                                             /* every twin set is a clique (e = 1) or independent (0) */
#ifdef KC_LINEAR_MU
    uint32_t h[KC_MAXN + 8]; memcpy(h, g, sizeof(uint32_t) * (nb + 1)); int nh = nb + 1, t = 0;
    while (t < MUCAP) {
        nh = kc_add_twin(h, nh, m, e ? ((1u << t) - 1) : 0);
        if (kc_bad_with(h, nh, 1u << (nh - 1))) break;
        t++;
    }
    return t;
#else
    /* binary search (2026-10-27; KC_LINEAR_MU = the old linear scan): "t twins are clean" is monotone (a forbidden set
     * among t twins stays in every larger set), and with all twins alike a forbidden set through any twin is one through
     * the newest, so one targeted test decides each t. Two twins are clean here (ok[e]); find the largest clean t <= MUCAP.
     * t = 3 is tried first: most rows have mu = 1 or 2 (2,000 degree-11 A: 352,710 rows mu 1, 503,257 mu 2, 162 mu 5), so
     * one test usually ends it; above 3, bisection. */
    int lo = 2, hi = MUCAP, first = 1;
    while (lo < hi) {
        int mid = first ? 3 : (lo + hi + 1) / 2; first = 0;
        uint32_t h[KC_MAXN + 8]; memcpy(h, g, sizeof(uint32_t) * (nb + 1)); int nh = nb + 1;
        for (int t = 0; t < mid; t++) nh = kc_add_twin(h, nh, m, e ? ((1u << t) - 1) : 0);
        if (kc_bad_with(h, nh, 1u << (nh - 1))) hi = mid - 1; else lo = mid;
    }
    return lo;
#endif
#endif
}

/* 2026-11-06 prototype: mu_of for a row whose two-twin answers are already known (okbits bit e = two twins clean with
 * edge e, from the pair table: the same condition as mu_of's ok[e], since sets through the newest twin alone are the
 * row's own depth-0 test). The input rows are depth-0 rows, so mu_of's first test (m a row at all) is skipped. */
static int mu_of_known(uint32_t m, int okbits) {
    if (nb + 1 + MUCAP > 31) MUCAP = 31 - nb - 1;
    if (MUCAP <= 1) return mu_of(m);
    uint32_t g[KC_MAXN + 8]; memcpy(g, Bg, sizeof(uint32_t) * nb); g[nb] = 0;
    int ok0 = okbits & 1, ok1 = (okbits >> 1) & 1;
    if (!ok0 && !ok1) return 1;
    if (ok0 && ok1) return twins_dfs(g, nb + 1, 0, m);
    int e = ok1;
    int lo = 2, hi = MUCAP, first = 1;
    while (lo < hi) {
        int mid = first ? 3 : (lo + hi + 1) / 2; first = 0;
        uint32_t h[KC_MAXN + 8]; memcpy(h, g, sizeof(uint32_t) * (nb + 1)); int nh = nb + 1;
        for (int t = 0; t < mid; t++) nh = kc_add_twin(h, nh, m, e ? ((1u << t) - 1) : 0);
        if (kc_bad_with(h, nh, 1u << (nh - 1))) hi = mid - 1; else lo = mid;
    }
    return lo;
}

static KC_TLS int best; static KC_TLS uint64_t *adjc; static KC_TLS int W; static KC_TLS int *wt;
/* KC_TARGET > 0: decision mode "kappa >= KC_TARGET?" -- the search starts at best = KC_TARGET - 1 (so every branch
 * that cannot reach the target is cut) and stops at the first clique of weight >= KC_TARGET. kappa() then returns
 * >= KC_TARGET (found) or KC_TARGET - 1 (proved below the target, if nodes <= NODE_LIMIT). 0 = off (exact maximum). */
static KC_TLS int KC_TARGET = 0;
/* KC_CAP > 0 (exact mode only): stop as soon as a clique of weight >= KC_CAP is found. kappa() then returns the exact
 * maximum if it is < KC_CAP (the search never reaches the cap, so it is unchanged), else a value >= KC_CAP that is only
 * a lower bound (returned value >= KC_CAP). 0 = off. Thresholds <= KC_CAP are decided exactly either way. */
static KC_TLS int KC_CAP = 0;
static void clique(int *cand, int nc, int size) {
    if (size > best) best = size;
    if (KC_TARGET && best >= KC_TARGET) return;
    if (KC_CAP && best >= KC_CAP) return;
    if (++nodes > NODE_LIMIT) return;
    int rem = 0; for (int i = 0; i < nc; i++) rem += wt[cand[i]];
    for (int i = 0; i < nc; i++) {
        if (size + rem <= best) return;
        int c = cand[i], *nx = malloc(sizeof(int) * (nc ? nc : 1)), nn = 0;
        for (int j = i + 1; j < nc; j++) if (adjc[(long)c * W + (cand[j] >> 6)] >> (cand[j] & 63) & 1) nx[nn++] = cand[j];
        clique(nx, nn, size + wt[c]); free(nx);
        if (KC_TARGET && best >= KC_TARGET) return;
        if (KC_CAP && best >= KC_CAP) return;
        rem -= wt[c];
    }
}
/* KC_COLCLIQUE (2026-10-15): kappa's maximum-weight clique by a colouring branch and bound (bitset candidates; at each
 * node the candidates are coloured greedily into classes of pairwise incompatible rows, and a compatible set uses at
 * most one row per class, so the first k rows in colour order weigh at most the sum of their classes' largest weights;
 * branch on the last row, drop it, repeat) instead of the index-order search bounded by the remaining total weight.
 * Same maximum; KC_CAP, KC_TARGET and NODE_LIMIT keep their meaning (nodes counts the calls, so node counts and which
 * graphs hit the limit differ). Per-depth buffers, no allocation per node. 0 = the old search. */
static KC_TLS int KC_COLCLIQUE = 0;
#define KC_CC_DEPTH 128
static KC_TLS int *cc_ord[KC_CC_DEPTH], *cc_bnd[KC_CC_DEPTH], cc_cap[KC_CC_DEPTH];
static KC_TLS uint64_t *cc_bits[KC_CC_DEPTH]; static KC_TLS int cc_wcap[KC_CC_DEPTH];
static void clique_col(uint64_t *P, int size, int depth) {
    if (size > best) best = size;
    if (KC_TARGET && best >= KC_TARGET) return;
    if (KC_CAP && best >= KC_CAP) return;
    if (++nodes > NODE_LIMIT) return;
    int m = 0; for (int x = 0; x < W; x++) m += __builtin_popcountll(P[x]);
    if (!m) return;
    int *ord, *bnd; uint64_t *U, *Q, *P2; int own = depth >= KC_CC_DEPTH;
    if (own) { ord = malloc(sizeof(int) * m); bnd = malloc(sizeof(int) * m); U = malloc(sizeof(uint64_t) * 3 * W); }
    else {
        if (cc_cap[depth] < m) { cc_cap[depth] = m + 64; cc_ord[depth] = realloc(cc_ord[depth], sizeof(int) * cc_cap[depth]);
                                  cc_bnd[depth] = realloc(cc_bnd[depth], sizeof(int) * cc_cap[depth]); }
        if (cc_wcap[depth] < W) { cc_wcap[depth] = W; cc_bits[depth] = realloc(cc_bits[depth], sizeof(uint64_t) * 3 * W); }
        ord = cc_ord[depth]; bnd = cc_bnd[depth]; U = cc_bits[depth];
    }
    Q = U + W; P2 = U + 2 * W;
    memcpy(U, P, sizeof(uint64_t) * W);
    int k = 0, cum = 0;
    for (;;) {                                         /* colour classes, each a set of pairwise incompatible rows */
        int any = 0; for (int x = 0; x < W; x++) if (U[x]) { any = 1; break; }
        if (!any) break;
        memcpy(Q, U, sizeof(uint64_t) * W); int mx = 0, start = k;
        for (int x = 0; x < W; x++) while (Q[x]) {
            int v = x * 64 + __builtin_ctzll(Q[x]);
            ord[k++] = v; U[x] &= ~(1ULL << (v & 63)); Q[x] &= ~(1ULL << (v & 63));
            const uint64_t *a = adjc + (long)v * W; for (int y = x; y < W; y++) Q[y] &= ~a[y];
            if (wt[v] > mx) mx = wt[v];
        }
        cum += mx; for (int t = start; t < k; t++) bnd[t] = cum;
    }
    for (int i = m - 1; i >= 0; i--) {
        if (size + bnd[i] <= best) break;
        int v = ord[i]; const uint64_t *a = adjc + (long)v * W;
        for (int x = 0; x < W; x++) P2[x] = P[x] & a[x];
        clique_col(P2, size + wt[v], depth + 1);
        if ((KC_TARGET && best >= KC_TARGET) || (KC_CAP && best >= KC_CAP) || nodes > NODE_LIMIT) break;
        P[v >> 6] &= ~(1ULL << (v & 63));
    }
    if (own) { free(ord); free(bnd); free(U); }
}
static KC_TLS int maxmu;
static KC_TLS int **KC_KEEP_WT = 0;   /* if set, kappa() hands over its row weights (1, or mu for self-compatible rows) */
static int kappa(int *selfok) {
    W = (nm + 63) / 64; adjc = calloc((long)nm * W, sizeof(uint64_t)); *selfok = 0;
    wt = malloc(sizeof(int) * (size_t)(nm > 0 ? nm : 1)); maxmu = 1;
    for (int i = 0; i < nm; i++) {
        wt[i] = 1;
        if (compat(i, i)) { *selfok = 1; wt[i] = mu_of(mk[i]); if (wt[i] < 2) wt[i] = 2; if (wt[i] > maxmu) maxmu = wt[i]; }
        for (int j = i + 1; j < nm; j++) if (compat(i, j)) {
            adjc[(long)i * W + (j >> 6)] |= 1ULL << (j & 63); adjc[(long)j * W + (i >> 6)] |= 1ULL << (i & 63);
        }
    }
    int *cand = malloc(sizeof(int) * (size_t)(nm > 0 ? nm : 1)); for (int i = 0; i < nm; i++) cand[i] = i;
    if (KC_TARGET) {   /* decision mode: try rows with the most compatible weight first, so a set of KC_TARGET rows
                        * is usually found within a few nodes (order only; the answer is unchanged). Exact mode keeps
                        * index order, so its output (including nodes=) is unchanged. */
        long *key = malloc(sizeof(long) * (size_t)(nm > 0 ? nm : 1));
        for (int i = 0; i < nm; i++) { long d = wt[i]; for (int j = 0; j < nm; j++) if (adjc[(long)i * W + (j >> 6)] >> (j & 63) & 1) d += wt[j]; key[i] = d; }
        for (int i = 1; i < nm; i++) { int c = cand[i], q = i; while (q > 0 && key[cand[q - 1]] < key[c]) { cand[q] = cand[q - 1]; q--; } cand[q] = c; }
        free(key);
    }
    best = KC_TARGET ? KC_TARGET - 1 : 0; nodes = 0;
    if (KC_COLCLIQUE) {
        uint64_t *P = calloc((size_t)(W ? W : 1), sizeof(uint64_t));
        for (int i = 0; i < nm; i++) P[i >> 6] |= 1ULL << (i & 63);
        clique_col(P, 0, 0); free(P);
    } else clique(cand, nm, 0);
    free(cand); free(adjc);
    if (KC_KEEP_WT) *KC_KEEP_WT = wt; else free(wt);
    return best;
}

#endif
