// Compile variants (see Makefile targets):
//   extend_graphs            — scalar, n ≤ 63
//   extend_graphs_avx2       — AVX2,   n ≤ 63
//   extend_graphs_large      — scalar, n ≤ 127  (-DLARGE_GRAPH)
//   extend_graphs_large_omp  — as above + OpenMP (-DLARGE_GRAPH -DUSE_OPENMP -fopenmp)
//
// LARGE_GRAPH: uses __uint128_t edge masks, handles M=2 nauty rows, no AVX2.
// USE_OPENMP:  reads all input graphs first, then processes them in parallel.
//              Output order is non-deterministic (use shortg to canonicalise).
//
// Usage: ./extend_graphs <k> <input.g6> <output.g6> [options]
//   --max-k N             only avoid subgraphs of size k..N (default: all sizes >= k)
//   --max-pattern-size N  subset sizes to check (default k-1 with --max-k k, else n)
//   --skip-base-check     skip initial regularity check on each input graph
//   --no-shuffle          (no-op; output is always deterministic)
//   --threads N           number of OpenMP threads (default: all cores)

#if defined(USE_AVX2) || defined(USE_AVX512)
#include <immintrin.h>
#elif defined(USE_SSE42)
#include <nmmintrin.h>   // SSE4.2 (also covers SSE4.1: _mm_cmpeq_epi64, _mm_testz_si128)
#endif

#ifdef USE_OPENMP
#include <omp.h>
#endif

#include <time.h>
#include <signal.h>
#include <unistd.h>
#include <limits.h>
#include "common_regular.h"

// ---- mask_t: 64-bit normally, 128-bit for LARGE_GRAPH -----------------------

#ifdef LARGE_GRAPH
#undef  MAXN
#define MAXN 128

typedef __uint128_t mask_t;

static inline int mask_ctz(mask_t m) {
    uint64_t lo = (uint64_t)m;
    return lo ? __builtin_ctzll(lo) : 64 + __builtin_ctzll((uint64_t)(m >> 64));
}
static inline int mask_popcount(mask_t m) {
    return __builtin_popcountll((uint64_t)m) + __builtin_popcountll((uint64_t)(m >> 64));
}
#define MASK_BIT(v)      ((mask_t)1 << (v))
#define MASK_CTZ(m)      mask_ctz(m)
#define MASK_POPCOUNT(m) mask_popcount(m)

#undef  USE_AVX2      // no SIMD in LARGE_GRAPH mode
#define SIMD_W 1
#define SIMD_A 16

#else   // normal (n ≤ 63)

typedef uint64_t mask_t;
#define MASK_BIT(v)      (1ULL << (v))
#define MASK_CTZ(m)      ((int)__builtin_ctzll(m))
#define MASK_POPCOUNT(m) __builtin_popcountll(m)

#ifdef USE_AVX512
#define SIMD_W 8
#define SIMD_A 64
#elif defined(USE_AVX2)
#define SIMD_W 4
#define SIMD_A 32
#elif defined(USE_SSE42)
#define SIMD_W 2
#define SIMD_A 16
#else
#define SIMD_W 1
#define SIMD_A 8
#endif

#endif  // LARGE_GRAPH

static int g_max_k;                  // set by --max-k N: block sizes k..N (0 = no limit)
static int g_no_complement_pruning;  // set by --no-complement-pruning

// ---- thread-safe g6 encoder -------------------------------------------------
//
// nauty's ntog6() (called by g6_of) returns a pointer to a static buffer —
// not safe to call from multiple threads simultaneously.  This version writes
// directly into the caller-supplied buf.
//
// g6 format: n header (1 or 3 bytes) followed by ceil(n*(n-1)/2 / 6) bytes,
// each byte = (6 adjacency bits packed MSB-first) + 63.
// Pairs are enumerated (j<i): (1,0),(2,0),(2,1),(3,0),(3,1),(3,2),...

static void encode_g6(graph *g, int n, int M_g, char *buf, int bufsz) {
    char *p = buf, *end = buf + bufsz - 1;
    if (n <= 62) {
        *p++ = (char)(n + 63);
    } else {                         // 63 ≤ n ≤ 258047: three bytes
        *p++ = 126;
        *p++ = (char)((n >> 12) + 63);
        *p++ = (char)(((n >> 6) & 63) + 63);
        *p++ = (char)((n & 63) + 63);
    }
    int acc = 0, bits = 0;
    for (int i = 1; i < n; i++) {
        setword *row_i = GRAPHROW(g, i, M_g);
        for (int j = 0; j < i; j++) {
            int edge = (int)((row_i[j >> 6] >> (63 - (j & 63))) & 1);
            acc = (acc << 1) | edge;
            if (++bits == 6) {
                if (p < end) *p++ = (char)(acc + 63);
                acc = 0; bits = 0;
            }
        }
    }
    if (bits > 0) {
        acc <<= (6 - bits);
        if (p < end) *p++ = (char)(acc + 63);
    }
    *p = '\0';
}

// ---- output helpers ---------------------------------------------------------
//
// Builds a fresh M_out-layout graph in tmp and reports n_out, M_out.
// Avoids calling NAUTY_BIT(n) for n ≥ 64 (which is UB for the macro).

static void build_extension(graph *g_base, int n, int M_g, mask_t partial,
                             graph *tmp, int *n_out_p, int *M_out_p) {
    int n_out = n + 1;
    int M_out = (n_out + 63) / 64;
    memset(tmp, 0, (size_t)(n_out * M_out) * sizeof(graph));

    for (int v = 0; v < n; v++) {
        setword *src = GRAPHROW(g_base, v, M_g);
        setword *dst = GRAPHROW(tmp,    v, M_out);
        for (int w = 0; w < M_g; w++) dst[w] = src[w];
    }

    setword *new_row = GRAPHROW(tmp, n, M_out);
    for (mask_t t = partial; t; t &= t - 1) {
        int i = MASK_CTZ(t);
        GRAPHROW(tmp, i, M_out)[n >> 6] |= NAUTY_BIT(n & 63);
        new_row[i >> 6] |= NAUTY_BIT(i & 63);
    }
    *n_out_p = n_out;
    *M_out_p = M_out;
}

static int graph_edge_count(graph *g, int n, int M_g) {
    long total = 0;
    for (int v = 0; v < n; v++) {
        setword *row = GRAPHROW(g, v, M_g);
        for (int w = 0; w < M_g; w++)
            total += __builtin_popcountll(row[w]);
    }
    return (int)(total / 2);
}

// In-place complement of an n-vertex graph stored with M_g setwords per row.
// Flips all off-diagonal bits within columns [0, n).  Uses nauty's MSB-first
// bit ordering: nauty index k in word w is at integer position 63-(k%64),
// so the high (n - w*64) bits of the last partial word are valid.
static void graph_complement_inplace(graph *g, int n, int M_g) {
    int last_word = (n - 1) / 64;
    int valid_bits_last = n - last_word * 64;   // 1..64
    setword last_mask = (valid_bits_last == 64)
        ? ~(setword)0
        : ~(((setword)1 << (64 - valid_bits_last)) - (setword)1);
    for (int v = 0; v < n; v++) {
        setword *row = GRAPHROW(g, v, M_g);
        for (int w = 0; w < M_g; w++) row[w] = ~row[w];
        for (int w = last_word + 1; w < M_g; w++) row[w] = 0;
        row[last_word] &= last_mask;
        row[v / 64] &= ~NAUTY_BIT(v % 64);
    }
}

// ---- forbidden pattern ------------------------------------------------------

typedef struct { mask_t mc; mask_t mnc; } FP;

// ---- bucket -----------------------------------------------------------------

typedef struct {
    mask_t *mc_arr;
    mask_t *mnc_arr;
    int count;
    int padded;
} Bucket;

static Bucket *bucket_build(FP *fp, int count) {
    Bucket *b = malloc(sizeof(Bucket));
    if (!b) return NULL;
    b->count  = count;
    b->padded = ((count + SIMD_W - 1) / SIMD_W) * SIMD_W;
    if (posix_memalign((void**)&b->mc_arr,  SIMD_A, (size_t)b->padded * sizeof(mask_t)) ||
        posix_memalign((void**)&b->mnc_arr, SIMD_A, (size_t)b->padded * sizeof(mask_t))) {
        free(b); return NULL;
    }
    for (int i = 0; i < count; i++) { b->mc_arr[i] = fp[i].mc; b->mnc_arr[i] = fp[i].mnc; }
    for (int i = count; i < b->padded; i++) { b->mc_arr[i] = ~(mask_t)0; b->mnc_arr[i] = 0; }
    return b;
}

static void bucket_free(Bucket *b) {
    if (b) { free(b->mc_arr); free(b->mnc_arr); free(b); }
}

// ---- pattern check ----------------------------------------------------------

static inline int bucket_triggers(mask_t partial, const Bucket *b) {
#ifdef USE_AVX512
    __m512i pv = _mm512_set1_epi64((long long)(uint64_t)partial);
    __m512i z  = _mm512_setzero_si512();
    for (int i = 0; i < b->padded; i += 8) {
        __m512i mc  = _mm512_load_si512((void*)((uint64_t*)b->mc_arr  + i));
        __m512i mnc = _mm512_load_si512((void*)((uint64_t*)b->mnc_arr + i));
        __mmask8 c1 = _mm512_cmpeq_epi64_mask(_mm512_and_si512(pv, mc),  mc);
        __mmask8 c2 = _mm512_cmpeq_epi64_mask(_mm512_and_si512(pv, mnc), z);
        if (c1 & c2) return 1;
    }
    return 0;
#elif defined(USE_AVX2)
    __m256i pv = _mm256_set1_epi64x((long long)(uint64_t)partial);
    __m256i z  = _mm256_setzero_si256();
    for (int i = 0; i < b->padded; i += 4) {
        __m256i mc  = _mm256_load_si256((__m256i*)((uint64_t*)b->mc_arr  + i));
        __m256i mnc = _mm256_load_si256((__m256i*)((uint64_t*)b->mnc_arr + i));
        __m256i c1  = _mm256_cmpeq_epi64(_mm256_and_si256(pv, mc),  mc);
        __m256i c2  = _mm256_cmpeq_epi64(_mm256_and_si256(pv, mnc), z);
        __m256i hit = _mm256_and_si256(c1, c2);
        if (!_mm256_testz_si256(hit, hit)) return 1;
    }
    return 0;
#elif defined(USE_SSE42)
    __m128i pv = _mm_set1_epi64x((long long)(uint64_t)partial);
    __m128i z  = _mm_setzero_si128();
    for (int i = 0; i < b->padded; i += 2) {
        __m128i mc  = _mm_load_si128((__m128i*)((uint64_t*)b->mc_arr  + i));
        __m128i mnc = _mm_load_si128((__m128i*)((uint64_t*)b->mnc_arr + i));
        __m128i c1  = _mm_cmpeq_epi64(_mm_and_si128(pv, mc),  mc);
        __m128i c2  = _mm_cmpeq_epi64(_mm_and_si128(pv, mnc), z);
        __m128i hit = _mm_and_si128(c1, c2);
        if (!_mm_testz_si128(hit, hit)) return 1;
    }
    return 0;
#else
    for (int i = 0; i < b->count; i++)
        if ((partial & b->mc_arr[i]) == b->mc_arr[i] &&
            (partial & b->mnc_arr[i]) == 0) return 1;
    return 0;
#endif
}

// ---- Gosper's hack ----------------------------------------------------------

#ifdef LARGE_GRAPH
#define GOSPER(s) do { \
    mask_t _c = (s) & -(__int128)(s); \
    mask_t _r = (s) + _c; \
    (s) = ((((_r) ^ (s)) >> 2) >> MASK_CTZ(_c)) | _r; \
} while(0)
#else
#define GOSPER(s) do { \
    mask_t _c = (s) & -(int64_t)(s); \
    mask_t _r = (s) + _c; \
    (s) = ((((_r) ^ (s)) >> 2) >> __builtin_ctzll(_c)) | _r; \
} while(0)
#endif

// ---- forbidden pattern generation -------------------------------------------

static int find_new_fp(graph *g, int n, int M_g, int s, FP *pats, int cap) {
    if (s < 2 || s > n) return 0;

    mask_t fixed_lsb = MASK_BIT(n - 1);
    mask_t sub       = MASK_BIT(s - 1) - (mask_t)1;
    mask_t limit     = fixed_lsb;

    int np = 0;
    while (sub < limit) {
        mask_t full_lsb = sub | fixed_lsb;

        setword full_msb[2] = {0, 0};
        for (mask_t t = full_lsb; t; t &= t - 1) {
            int v = MASK_CTZ(t);
            full_msb[v >> 6] |= NAUTY_BIT(v & 63);
        }

        int verts[MAXN];
        { int si = 0; for (mask_t t = full_lsb; t; t &= t - 1) verts[si++] = MASK_CTZ(t); }

        int degs[MAXN], mn = s, mx = 0, skip = 0;
        for (int i = 0; i < s; i++) {
            int v = verts[i];
            setword *row = GRAPHROW(g, v, M_g);
            int deg = __builtin_popcountll(row[0] & full_msb[0]);
            if (M_g > 1) deg += __builtin_popcountll(row[1] & full_msb[1]);
            degs[i] = deg;
            if (deg < mn) mn = deg;
            if (deg > mx) mx = deg;
            if (mx - mn > 1) { skip = 1; break; }
        }

        if (!skip) {
            mask_t mc = 0, mnc = 0;
            int valid = 0;
            if (mx == mn) {
                if (mn == 0)        { mnc = full_lsb; valid = 1; }
                else if (s == mn+1) { mc  = full_lsb; valid = 1; }
            } else {
                int cnt_min = 0;
                for (int i = 0; i < s; i++) cnt_min += (degs[i] == mn);
                if (cnt_min == mx) {
                    for (int i = 0; i < s; i++) {
                        mask_t bit = MASK_BIT(verts[i]);
                        if (degs[i] == mn) mc |= bit; else mnc |= bit;
                    }
                    valid = 1;
                }
            }
            if (valid && np < cap) { pats[np].mc = mc; pats[np].mnc = mnc; np++; }
        }

        GOSPER(sub);
    }
    return np;
}

// ---- DPLL -------------------------------------------------------------------
//
// State is kept in a DPLLCtx so multiple threads can run independent instances.

typedef struct {
    graph   *g;
    int      n;
    int      M_g;
    Bucket **buckets;
    FILE    *out_fp;
    long     found;
} DPLLCtx;

static void dpll(DPLLCtx *ctx, mask_t partial, int bit) {
    if (bit == ctx->n) {
        char buf[2048];
        graph tmp[MAXN * 2];
        int n_out, M_out;
        build_extension(ctx->g, ctx->n, ctx->M_g, partial, tmp, &n_out, &M_out);

        if (g_no_complement_pruning) {
            encode_g6(tmp, n_out, M_out, buf, sizeof(buf));
            fprintf(ctx->out_fp, "%s\n", buf);
            ctx->found++;
        } else {
            // Compare 4*F to (n+1)*n = 4*M_out (avoids float rounding).
            int F = graph_edge_count(tmp, n_out, M_out);
            int four_F   = 4 * F;
            int M_out_x4 = n_out * (n_out - 1);
            if (four_F < M_out_x4) {
                encode_g6(tmp, n_out, M_out, buf, sizeof(buf));
                fprintf(ctx->out_fp, "%s\n", buf);
                ctx->found++;
            } else if (four_F > M_out_x4) {
                graph_complement_inplace(tmp, n_out, M_out);
                encode_g6(tmp, n_out, M_out, buf, sizeof(buf));
                fprintf(ctx->out_fp, "%s\n", buf);
                ctx->found++;
            } else {
                // F == M_out: write self and complement (no self-comp check).
                encode_g6(tmp, n_out, M_out, buf, sizeof(buf));
                fprintf(ctx->out_fp, "%s\n", buf);
                graph_complement_inplace(tmp, n_out, M_out);
                encode_g6(tmp, n_out, M_out, buf, sizeof(buf));
                fprintf(ctx->out_fp, "%s\n", buf);
                ctx->found += 2;
            }
        }
        return;
    }
    mask_t new_bit = MASK_BIT(bit);
    for (int b = 0; b <= 1; b++) {
        mask_t np = partial | ((mask_t)b * new_bit);
        if (ctx->buckets[bit] && bucket_triggers(np, ctx->buckets[bit])) continue;
        dpll(ctx, np, bit + 1);
    }
}

// ---- per-graph work ---------------------------------------------------------

#define MAX_FP_PER_BIT 2000000

static long extend_one_graph(graph *g, int n, int k, int max_pat_size,
                              int graph_idx, FILE *out_fp) {
    int M_g = (n + 63) / 64;

    // Reuse the 32 MB FP scratch buffer across graphs on the same thread.
    // Allocated once per thread, freed at thread exit.
    static __thread FP *tmp = NULL;
    if (!tmp) {
        tmp = malloc((size_t)MAX_FP_PER_BIT * sizeof(FP));
        if (!tmp) return -1;
    }
    Bucket **bkts = calloc((size_t)n, sizeof(Bucket*));
    if (!bkts) return -1;

    for (int bit = 0; bit < n; bit++) {
        int np = 0;
        int s_max = (bit + 1 < max_pat_size) ? bit + 1 : max_pat_size;
        int truncated = 0;
        for (int s = k - 1; s <= s_max; s++) {
            int added = find_new_fp(g, bit + 1, M_g, s, tmp + np, MAX_FP_PER_BIT - np);
            np += added;
            if (np >= MAX_FP_PER_BIT) { truncated = 1; break; }
        }
        if (truncated) {
#ifdef USE_OPENMP
            #pragma omp critical
#endif
            fprintf(stderr,
                "WARNING: graph %d (%dv) bit %d: forbidden-pattern buffer "
                "full at %d — DPLL pruning incomplete, output may include "
                "graphs that contain a regular subgraph\n",
                graph_idx, n, bit, MAX_FP_PER_BIT);
        }
        if (np > 0) {
            bkts[bit] = bucket_build(tmp, np);
            if (!bkts[bit]) {
                for (int i = 0; i < n; i++) bucket_free(bkts[i]);
                free(bkts);
                return -1;
            }
        }
    }

    DPLLCtx ctx = { .g = g, .n = n, .M_g = M_g, .buckets = bkts,
                    .out_fp = out_fp, .found = 0 };
    dpll(&ctx, (mask_t)0, 0);

    for (int i = 0; i < n; i++) bucket_free(bkts[i]);
    free(bkts);
    return ctx.found;
}

// ---- signal handling --------------------------------------------------------
//
// On SIGINT/SIGTERM, flush and fsync the output file before exiting so a
// Ctrl-C on a standalone run does not lose recently-written extensions.

static FILE * volatile g_out_fp_for_signal = NULL;

static void on_signal(int sig) {
    FILE *fp = g_out_fp_for_signal;
    if (fp) {
        g_out_fp_for_signal = NULL;
        fflush(fp);
        fsync(fileno(fp));
        fclose(fp);
    }
    const char msg[] = "\nextend_graphs: caught signal, output flushed\n";
    (void)!write(2, msg, sizeof(msg) - 1);
    _exit(128 + sig);
}

// ---- main -------------------------------------------------------------------

// Input graph storage for parallel processing
typedef struct { graph *g; int n; } GEntry;

static GEntry *read_all_graphs(FILE *in_fp, int *count_out) {
    int cap = 256, count = 0;
    GEntry *entries = malloc((size_t)cap * sizeof(GEntry));
    if (!entries) return NULL;

    char line[4096];
    while (fgets(line, sizeof(line), in_fp)) {
        char *sp = strchr(line, ' ');
        if (sp) *sp = '\0';
        size_t len = strlen(line);
        while (len > 0 && (line[len-1] == '\n' || line[len-1] == '\r')) line[--len] = '\0';
        if (len == 0) continue;

        line[len] = '\n'; line[len+1] = '\0';
        FILE *tmpf = fmemopen(line, len + 1, "r");
        graph *g = calloc(MAXN * 2, sizeof(graph));
        if (!g) { fclose(tmpf); continue; }
        int m_in, n;
        graph *ret = readg(tmpf, g, 0, &m_in, &n);
        fclose(tmpf);
        if (!ret) { free(g); continue; }
        if (n >= MAXN) {
            fprintf(stderr, "Warning: %d vertices exceeds MAXN=%d — skipping\n", n, MAXN);
            free(g); continue;
        }

        if (count == cap) {
            cap *= 2;
            GEntry *tmp = realloc(entries, (size_t)cap * sizeof(GEntry));
            if (!tmp) { free(g); break; }
            entries = tmp;
        }
        entries[count].g = g;
        entries[count].n = n;
        count++;
    }
    *count_out = count;
    return entries;
}

int main(int argc, char *argv[]) {
    if (argc < 4) {
        fprintf(stderr,
            "Usage: %s <k> <input.g6> <output.g6> [options]\n"
            "  k                     regular induced subgraph size to avoid\n"
            "  --max-k N             only avoid subgraphs of size k..N (default: all sizes >= k)\n"
            "                        --max-k K is equivalent to the old --exact-k\n"
            "  --max-pattern-size N  low-level override: subset sizes to check\n"
            "                        (default: k-1 with --max-k K, else n)\n"
            "  --skip-base-check     skip initial regularity check on each input graph\n"
            "  --no-complement-pruning\n"
            "                        legacy mode: read input verbatim and write every extension\n"
            "                        as-is (default: process complements of inputs in the upper\n"
            "                        edge half and write only the lower edge half of outputs)\n"
            "  --no-shuffle          (no-op; output is always deterministic)\n"
#ifdef USE_OPENMP
            "  --threads N           number of OpenMP threads (default: all cores)\n"
#endif
            , argv[0]);
        return 1;
    }

    int k = atoi(argv[1]);
    if (k < 2) { fprintf(stderr, "k must be >= 2\n"); return 1; }

    const char *inputfile  = argv[2];
    const char *output_arg = argv[3];

    int max_pat_size    = -1;  // sentinel: pick default after flag parsing
    int skip_base_check = 0;
    int num_threads     = 0;  // 0 = use OMP default
    for (int i = 4; i < argc; i++) {
        if      (strcmp(argv[i], "--max-k")            == 0 && i + 1 < argc)
            g_max_k = atoi(argv[++i]);
        else if (strcmp(argv[i], "--no-shuffle")       == 0) { /* no-op */ }
        else if (strcmp(argv[i], "--skip-base-check")  == 0) skip_base_check = 1;
        else if (strcmp(argv[i], "--no-complement-pruning") == 0) g_no_complement_pruning = 1;
        else if (strcmp(argv[i], "--max-pattern-size") == 0 && i + 1 < argc)
            max_pat_size = atoi(argv[++i]);
        else if (strcmp(argv[i], "--threads")          == 0 && i + 1 < argc)
            num_threads = atoi(argv[++i]);
        else { fprintf(stderr, "Unknown option: %s\n", argv[i]); return 1; }
    }
    // --max-k N: check pattern sizes k-1 through N-1 (blocks size-k..N subgraphs).
    // Without --max-k, check all pattern sizes up to n (blocks all sizes >= k).
    // Per-bit clamp `s_max = min(bit+1, max_pat_size)` keeps INT_MAX safe.
    if (max_pat_size < 0) max_pat_size = g_max_k > 0 ? g_max_k - 1 : INT_MAX;

#ifdef USE_OPENMP
    if (num_threads > 0) omp_set_num_threads(num_threads);
#endif

    char outfile[600];
    {
        const char *a = output_arg;
        size_t len = strlen(a);
        char base[512];
        if (len > 3 && strcmp(a + len - 3, ".g6") == 0)
            snprintf(base, sizeof(base), "%.*s", (int)(len - 3), a);
        else
            snprintf(base, sizeof(base), "%s", a);
        snprintf(outfile, sizeof(outfile), "%s.g6", base);
    }

    FILE *in_fp = fopen(inputfile, "r");
    if (!in_fp) { perror(inputfile); return 1; }
    FILE *out_fp = fopen(outfile, "w");
    if (!out_fp) { perror(outfile); return 1; }

    g_out_fp_for_signal = out_fp;
    {
        struct sigaction sa;
        memset(&sa, 0, sizeof(sa));
        sa.sa_handler = on_signal;
        sigemptyset(&sa.sa_mask);
        sigaction(SIGINT,  &sa, NULL);
        sigaction(SIGTERM, &sa, NULL);
    }

    if (max_pat_size == INT_MAX)
        fprintf(stderr, "extend_graphs: k=%d, max-k=none (all sizes)", k);
    else
        fprintf(stderr, "extend_graphs: k=%d, max-k=%d", k, max_pat_size + 1);
    if (max_pat_size < k - 1)
        fprintf(stderr, " (WARNING: size %d+ subsets not checked)", max_pat_size + 1);
#ifdef USE_AVX512
    fprintf(stderr, ", AVX-512");
#elif defined(USE_AVX2)
    fprintf(stderr, ", AVX2");
#elif defined(USE_SSE42)
    fprintf(stderr, ", SSE4.2");
#endif
#ifdef LARGE_GRAPH
    fprintf(stderr, ", LARGE(n<=127)");
#endif
#ifdef USE_OPENMP
    fprintf(stderr, ", OpenMP");
#endif
    fprintf(stderr, "\n");

    // Read all input graphs
    int num_graphs = 0;
    GEntry *graphs = read_all_graphs(in_fp, &num_graphs);
    fclose(in_fp);
    if (!graphs) { fprintf(stderr, "out of memory reading graphs\n"); return 1; }
    fprintf(stderr, "Read %d graphs\n", num_graphs);

    // Default mode: process whichever of {g, complement(g)} sits in the lower
    // half (E <= n(n-1)/4); at the input midpoint we process both.  The other
    // half is reached "for free" via the output complement-pruning rule:
    // upper-half extensions of g are written as complement(extension), which
    // equals a lower-half extension of complement(g), so explicitly extending
    // complement(g) when g is already lower-half would just produce duplicates.
    // Comparisons use 4*E vs n(n-1) to avoid integer-division rounding.
    if (!g_no_complement_pruning) {
        int orig = num_graphs;
        GEntry *expanded = malloc((size_t)2 * orig * sizeof(GEntry));
        if (!expanded) { fprintf(stderr, "out of memory expanding inputs\n"); return 1; }
        int nc = 0, n_complements_added = 0, n_dropped_self = 0;
        for (int i = 0; i < orig; i++) {
            graph *g = graphs[i].g;
            int n = graphs[i].n;
            int M_g = (n + 63) / 64;
            int four_E  = 4 * graph_edge_count(g, n, M_g);
            int M_in_x4 = n * (n - 1);          // 4 * input midpoint

            int do_self, do_comp;
            if (four_E < M_in_x4) {           // g already in lower half
                do_self = 1; do_comp = 0;
            } else if (four_E == M_in_x4) {   // midpoint: process both
                do_self = 1; do_comp = 1;
            } else {                          // g upper half: process complement only
                do_self = 0; do_comp = 1;
            }

            if (do_self) {
                expanded[nc++] = graphs[i];
            } else {
                n_dropped_self++;
            }
            if (do_comp) {
                graph *c = calloc(MAXN * 2, sizeof(graph));
                if (!c) { fprintf(stderr, "out of memory\n"); return 1; }
                memcpy(c, g, (size_t)MAXN * 2 * sizeof(graph));
                graph_complement_inplace(c, n, M_g);
                expanded[nc++] = (GEntry){ c, n };
                n_complements_added++;
            }
            if (!do_self) free(g);  // we kept the complement, drop the original
        }
        free(graphs);
        graphs = expanded;
        num_graphs = nc;
        fprintf(stderr,
                "Complement pruning: %d originals + %d complements - %d dropped = %d to process\n",
                orig, n_complements_added, n_dropped_self, num_graphs);
    }

    int graphs_skipped = 0;
    if (!skip_base_check) {
#ifdef USE_OPENMP
        #pragma omp parallel for schedule(dynamic) reduction(+:graphs_skipped)
#endif
        for (int i = 0; i < num_graphs; i++) {
            if (!graphs[i].g) continue;
            int n = graphs[i].n;
#ifdef LARGE_GRAPH
            if (n > 64) continue;  // count_all_regular uses uint64_t masks; skip for n>64
#endif
            if (count_all_regular(graphs[i].g, n, k, g_max_k,
                                  NULL, NULL, NULL, NULL, -1) > 0) {
                free(graphs[i].g);
                graphs[i].g = NULL;
                graphs_skipped++;
            }
        }
    }

    long total_ext = 0;
    long graphs_processed = 0;

#ifdef USE_OPENMP
    #pragma omp parallel for schedule(dynamic) reduction(+:total_ext,graphs_processed)
#endif
    for (int i = 0; i < num_graphs; i++) {
        if (!graphs[i].g) continue;

        char *out_data = NULL;
        size_t out_size = 0;
        FILE *gout = open_memstream(&out_data, &out_size);
        long nm = extend_one_graph(graphs[i].g, graphs[i].n, k, max_pat_size, i, gout);
        fclose(gout);

        if (nm < 0) {
            free(out_data);
#ifdef USE_OPENMP
            #pragma omp critical
#endif
            { fprintf(stderr, "out of memory\n"); }
            continue;
        }

#ifdef USE_OPENMP
        #pragma omp critical
#endif
        {
            fwrite(out_data, 1, out_size, out_fp);
            fflush(out_fp);
            graphs_processed++;
            printf("Graph %d (%dv): %ld extension%s\n",
                   i + 1, graphs[i].n, nm, nm == 1 ? "" : "s");
            fflush(stdout);
        }
        total_ext += nm;
        free(out_data);
    }

    fflush(out_fp);
    fsync(fileno(out_fp));
    g_out_fp_for_signal = NULL;
    fclose(out_fp);

    for (int i = 0; i < num_graphs; i++) free(graphs[i].g);
    free(graphs);

    printf("\nTotal: %d graphs read", num_graphs);
    if (graphs_skipped > 0) printf(", %d skipped (dirty base)", graphs_skipped);
    printf(", %ld extensions written to %s\n", total_ext, outfile);
    return 0;
}
