/* edge_glue.c -- the edge-glue closure for eq6_5_6 order 27 (2026-11-15; Fable T1, runs/fable_eq27_close_20261115_113935/:
 * proofs.tex Lemmas g10 / g15 / mixed, Theorem closure; closure_spec.txt). G frame throughout: the witness W has no K5, no I6
 * and no induced regular subgraph on exactly 6 vertices ("clean").
 *
 * Glue G10(A, a; K, w; sigma): u + A (u = vertex 0 joined to all of A) and a + K glued along the edge u-a: sigma an isomorphism
 *   A[N_A(a)] -> K[N_K(w)]; new vertices Q = K - N_K[w], each adjacent to a, not to u, to the link as K says through sigma, to
 *   earlier Q as K says; its adjacency to P = A - N_A[a] FREE. YES = some clean completion with every degree <= DEG.
 * Glue G15(A, a; B', S; sigma): sigma an induced embedding of A[P] into B' (S = its image); new vertices R = B' - S, not adjacent
 *   to u or a, to P as B' says through sigma, to earlier R as B' says; adjacency to the link N_A(a) FREE.
 * Both are general in the orders (the control uses witnesses of order 25 / 26 with any degrees).
 * Clean test for a new vertex z with neighbour mask m: no K4 inside m (K5), and for every 5-set f and r = 0..5 not the one mask
 *   on f that makes f + z r-regular (extend_graphs' forbidden patterns, --max-k 6 semantics). Degrees: an edge to an existing
 *   vertex of degree >= DEG is refused; with --strict-degree (default) the new vertex's own degree must also be <= DEG (sound:
 *   degrees in an induced subgraph are at most those in W; --py-degree turns it off to match the Python prototype exactly).
 * UNK = node limit reached (counted as "satisfied" by the closure, which only keeps more).
 *
 * Modes:
 *   --mode control --w FILE        every edge u-a (both orientations) of every graph in FILE (known witnesses): G10 with K = N(a),
 *                                  w = u, sigma = identity on the common neighbours, and G15 with B' = non-N(a), S = P, must be
 *                                  YES (DEG off); then the T10-only closure on the list {N(v)} (DEG off) must keep everything.
 *   --mode regular --a FILE        T10-only closure (DEG 10 by default) on the A of FILE (G frame, order 10 each); fixed point.
 *   --mode mixed --a FILE --b FILE T15(A, a) for every A of FILE and vertex a, partners B' of the second file (G frame, order 11)
 *                                  (DEG 15 by default): per (A, a) YES / UNK / NO; "MIXED empty" iff every pair is NO.
 * Options: --deg-cap D (0 = off), --node-limit N (per glue, default 1e6), --glues FILE (every glue decided, with sigma),
 *   --brute-max B (re-derive every NO with <= B free bits by exhaustive enumeration and an independent whole-graph clean check;
 *   default 0 = off), --py-degree, --verbose.
 * Mutants (tests only): -DMUT_LINKFREE (G10: Q's adjacency to the link free), -DMUT_NOREG (patterns: K4 and I6 only),
 *   -DMUT_NOSTATIC is not a mutant (the G15 static pre-check is only a speed-up).
 * Output lines on stdout, each starting with a timestamp. Exit 0 on success; control: exit 1 if any glue is not YES or any
 * neighbourhood dies. Build: gcc -O3 -march=x86-64-v2 -o bin/edge_glue src/edge_glue.c
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <time.h>

typedef uint32_t m32;
#define MAXN 32
#define MAXG 4096
#define MAXPAT 200000

static int g_deg = -1, g_strict = 1, g_verbose = 0, g_brute_max = 0;
static const char *g_t15_from = NULL;
static long g_node_limit = 1000000;
static FILE *g_glues = NULL;

static void ts(FILE *f) { time_t t = time(NULL); struct tm tm; localtime_r(&t, &tm); char b[32];
    strftime(b, sizeof b, "[%Y-%m-%d %H:%M:%S] ", &tm); fputs(b, f); }
#define SAY(...) do { ts(stdout); printf(__VA_ARGS__); printf("\n"); fflush(stdout); } while (0)
static int pc(m32 x) { return __builtin_popcount(x); }

/* ---------- g6 ---------- */
typedef struct { int n; m32 adj[MAXN]; char g6[64]; } Graph;
static int g6_decode(const char *s, Graph *g) {
    int n = s[0] - 63; if (n < 1 || n > 31) return -1;
    memset(g, 0, sizeof *g); g->n = n; int p = 0; const char *q = s + 1; int k = 6, v = 0;
    for (int j = 1; j < n; j++) for (int i = 0; i < j; i++) {
        if (k == 6) { if (!*q || *q < 63 || *q > 126) return -1; v = *q++ - 63; k = 0; }
        if (v >> (5 - k) & 1) { g->adj[i] |= 1u << j; g->adj[j] |= 1u << i; } k++; p++; }
    snprintf(g->g6, sizeof g->g6, "%s", s); return 0;
}
static void g6_encode(int n, const m32 *adj, char *out) {
    int p = 0; out[p++] = 63 + n; int v = 0, k = 0;
    for (int j = 1; j < n; j++) for (int i = 0; i < j; i++) { v = v << 1 | (adj[i] >> j & 1); if (++k == 6) { out[p++] = 63 + v; v = 0; k = 0; } }
    if (k) out[p++] = 63 + (v << (6 - k)); out[p] = 0;
}
static int read_graphs(const char *path, Graph *gs, int max) {
    FILE *f = fopen(path, "r"); if (!f) { fprintf(stderr, "edge_glue: cannot open %s\n", path); exit(2); }
    char line[4096]; int c = 0;
    while (fgets(line, sizeof line, f)) {
        char *t = strtok(line, " \t\r\n"); if (!t) continue;
        if (c >= max) { fprintf(stderr, "edge_glue: more than %d graphs in %s\n", max, path); exit(2); }
        if (g6_decode(t, &gs[c]) != 0) { fprintf(stderr, "edge_glue: bad g6 line %d in %s\n", c + 1, path); exit(2); }
        c++;
    }
    fclose(f); return c;
}

/* ---------- independent whole-graph clean check (for brute force and the certificate) ---------- */
/* every 5-set: not K5; every 6-set: not regular (covers I6 and K6). Only sets meeting `must` (0 = all). */
static int clean_whole(int n, const m32 *adj, m32 must, int deg) {
    if (deg > 0) for (int v = 0; v < n; v++) if (pc(adj[v]) > deg) return 0;
    int s[6];
    for (s[0] = 0; s[0] < n; s[0]++) for (s[1] = s[0] + 1; s[1] < n; s[1]++) for (s[2] = s[1] + 1; s[2] < n; s[2]++)
    for (s[3] = s[2] + 1; s[3] < n; s[3]++) for (s[4] = s[3] + 1; s[4] < n; s[4]++) {
        m32 f = 0; for (int i = 0; i < 5; i++) f |= 1u << s[i];
        int e = 0; for (int i = 0; i < 5; i++) e += pc(adj[s[i]] & f);
        if (e == 20 && (!must || (f & must))) return 0;     /* K5 */
        for (s[5] = s[4] + 1; s[5] < n; s[5]++) {
            m32 h = f | 1u << s[5]; if (must && !(h & must)) continue;
            int d0 = pc(adj[s[0]] & h), ok = 1;
            for (int i = 1; i < 6; i++) if (pc(adj[s[i]] & h) != d0) { ok = 0; break; }
            if (ok) return 0;
        }
    }
    return 1;
}

/* ---------- the glue search ---------- */
typedef struct { m32 must; m32 free; } NewV;
typedef struct { m32 mc, mnc; } Pat;
static long g_nodes; static int g_unk;
static m32 g_done_adj[MAXN]; static int g_done_n;

static int build_patterns(int z, const m32 *adj, m32 allowed, m32 must, Pat *pat) {
    int np = 0;
    /* K4 inside the neighbourhood -> K5 */
    for (int i = 0; i < z; i++) { if (!(allowed >> i & 1)) continue;
        m32 ni = adj[i] & allowed & ~((2u << i) - 1);
        for (m32 x = ni; x; x &= x - 1) { int j = __builtin_ctz(x); m32 nij = ni & adj[j] & ~((2u << j) - 1);
            for (m32 y = nij; y; y &= y - 1) { int k = __builtin_ctz(y); m32 nijk = nij & adj[k] & ~((2u << k) - 1);
                for (m32 w = nijk; w; w &= w - 1) { int l = __builtin_ctz(w);
                    if (np >= MAXPAT) { fprintf(stderr, "edge_glue: pattern overflow\n"); exit(3); }
                    pat[np].mc = 1u << i | 1u << j | 1u << k | 1u << l; pat[np].mnc = 0; np++; } } } }
    /* 5-sets f: f + z r-regular */
    int s[5];
    for (s[0] = 0; s[0] < z; s[0]++) for (s[1] = s[0] + 1; s[1] < z; s[1]++) for (s[2] = s[1] + 1; s[2] < z; s[2]++)
    for (s[3] = s[2] + 1; s[3] < z; s[3]++) for (s[4] = s[3] + 1; s[4] < z; s[4]++) {
        m32 f = 0; for (int i = 0; i < 5; i++) f |= 1u << s[i];
        int d[5]; for (int i = 0; i < 5; i++) d[i] = pc(adj[s[i]] & f);
        for (int r = 0; r <= 5; r++) {
#ifdef MUT_NOREG
            if (r != 0) continue;                 /* mutant: I6 only (K5 via the K4 patterns) */
#endif
            m32 lo = 0, hi = 0; int ok = 1, nlo = 0;
            for (int i = 0; i < 5; i++) { if (d[i] == r - 1) { lo |= 1u << s[i]; nlo++; } else if (d[i] == r) hi |= 1u << s[i]; else { ok = 0; break; } }
            if (!ok || nlo != r) continue;
            if ((lo & ~allowed) || (hi & must)) continue;   /* cannot match any candidate mask */
            if (np >= MAXPAT) { fprintf(stderr, "edge_glue: pattern overflow\n"); exit(3); }
            pat[np].mc = lo; pat[np].mnc = hi; np++;
        }
    }
    return np;
}

static Pat g_pat_stack[24][MAXPAT / 8];
static int dfs(int z, m32 *adj, const NewV *nv, int nnew, int i) {
    if (i == nnew) { g_done_n = z; memcpy(g_done_adj, adj, sizeof(m32) * z); return 1; }
    if (++g_nodes > g_node_limit) { g_unk = 1; return 0; }
    m32 must = nv[i].must, fr = nv[i].free;
    int nf = pc(fr), fb[32], k = 0; for (m32 x = fr; x; x &= x - 1) fb[k++] = __builtin_ctz(x);
    static Pat big[MAXPAT]; Pat *pat = (i < 24) ? g_pat_stack[i] : NULL;
    int np = build_patterns(z, adj, must | fr, must, big);
    if (np > MAXPAT / 8 || !pat) { fprintf(stderr, "edge_glue: %d patterns at depth %d exceed the stack buffer\n", np, i); exit(3); }
    memcpy(pat, big, sizeof(Pat) * np);
    for (long sm = 0; sm < (1L << nf); sm++) {
        m32 m = must; for (int j = 0; j < nf; j++) if (sm >> j & 1) m |= 1u << fb[j];
        int bad = 0;
        for (int p = 0; p < np; p++) if ((m & pat[p].mc) == pat[p].mc && !(m & pat[p].mnc)) { bad = 1; break; }
        if (bad) continue;
        if (g_deg > 0) {
            if (g_strict && pc(m) > g_deg) continue;
            for (m32 x = m; x; x &= x - 1) if (pc(adj[__builtin_ctz(x)]) >= g_deg) { bad = 1; break; }
            if (bad) continue;
        }
        for (m32 x = m; x; x &= x - 1) adj[__builtin_ctz(x)] |= 1u << z;
        adj[z] = m;
        int r = dfs(z + 1, adj, nv, nnew, i + 1);
        for (m32 x = m; x; x &= x - 1) adj[__builtin_ctz(x)] &= ~(1u << z);
        adj[z] = 0;
        if (r) return 1;
        if (g_unk) return 0;
    }
    return 0;
}

/* brute force: every assignment of the free bits, independent whole-graph check; only for <= g_brute_max free bits */
static int brute_rec(int z, m32 *adj, const NewV *nv, int nnew, int i, m32 newmask) {
    if (i == nnew) return clean_whole(z, adj, newmask, g_deg);
    m32 fr = nv[i].free; int nf = pc(fr), fb[32], k = 0; for (m32 x = fr; x; x &= x - 1) fb[k++] = __builtin_ctz(x);
    for (long sm = 0; sm < (1L << nf); sm++) {
        m32 m = nv[i].must; for (int j = 0; j < nf; j++) if (sm >> j & 1) m |= 1u << fb[j];
        for (m32 x = m; x; x &= x - 1) adj[__builtin_ctz(x)] |= 1u << z;
        adj[z] = m;
        int r = brute_rec(z + 1, adj, nv, nnew, i + 1, newmask | 1u << z);
        for (m32 x = m; x; x &= x - 1) adj[__builtin_ctz(x)] &= ~(1u << z);
        adj[z] = 0;
        if (r) return 1;
    }
    return 0;
}

static long g_cnt[3]; static long g_brute_checked, g_brute_disagree;
/* verdict: 2 YES, 1 UNK, 0 NO */
static int run_glue(int n0, const m32 *base, const NewV *nv, int nnew, const char *desc) {
    m32 adj[MAXN]; memset(adj, 0, sizeof adj); memcpy(adj, base, sizeof(m32) * n0);
    g_nodes = 0; g_unk = 0;
    int r = dfs(n0, adj, nv, nnew, 0), v = r ? 2 : g_unk ? 1 : 0;
    g_cnt[v]++;
    char comp[64] = "-";
    if (v == 2) { g6_encode(g_done_n, g_done_adj, comp);
        if (!clean_whole(g_done_n, g_done_adj, 0, g_deg)) { fprintf(stderr, "edge_glue: INTERNAL: YES completion not clean (%s)\n", desc); exit(4); } }
    if (v == 0 && g_brute_max > 0) { int fb = 0; for (int i = 0; i < nnew; i++) fb += pc(nv[i].free);
        if (fb <= g_brute_max) { m32 a2[MAXN]; memset(a2, 0, sizeof a2); memcpy(a2, base, sizeof(m32) * n0);
            g_brute_checked++; if (brute_rec(n0, a2, nv, nnew, 0, 0)) { g_brute_disagree++; SAY("BRUTE DISAGREES: %s is NO by search, YES by brute force", desc); } } }
    if (g_glues) { ts(g_glues); fprintf(g_glues, "%s %s nodes=%ld %s\n", desc, v == 2 ? "YES" : v == 1 ? "UNK" : "NO", g_nodes, comp); }
    return v;
}

/* u + A: vertex 0 = u, A vertex x -> x + 1 */
static int make_base(const Graph *A, m32 *base) {
    int dA = A->n; m32 all = 0; for (int x = 0; x < dA; x++) all |= 1u << (x + 1);
    base[0] = all; for (int x = 0; x < dA; x++) base[x + 1] = 1u | (A->adj[x] << 1);
    return dA + 1;
}

/* G10 with sigma: sig[A-vertex in link] = K-vertex */
static int glue10(const Graph *A, int a, const Graph *K, int w, const int *sig, const char *tag) {
    m32 base[MAXN]; int n0 = make_base(A, base), dA = A->n;
    int inv[MAXN]; for (int i = 0; i < MAXN; i++) inv[i] = -1;
    for (int x = 0; x < dA; x++) if (A->adj[a] >> x & 1) inv[sig[x]] = x;
    m32 P = 0; for (int x = 0; x < dA; x++) if (x != a && !(A->adj[a] >> x & 1)) P |= 1u << (x + 1);
    int Q[MAXN], nq = 0; for (int y = 0; y < K->n; y++) if (y != w && !(K->adj[w] >> y & 1)) Q[nq++] = y;
    NewV nv[MAXN];
    for (int qi = 0; qi < nq; qi++) { int q = Q[qi]; m32 must = 1u << (a + 1), fr = P;
        for (int y = 0; y < K->n; y++) if (inv[y] >= 0 && (K->adj[q] >> y & 1)) {
#ifdef MUT_LINKFREE
            fr |= 1u << (inv[y] + 1);
#else
            must |= 1u << (inv[y] + 1);
#endif
        }
#ifdef MUT_LINKFREE
        for (int y = 0; y < K->n; y++) if (inv[y] >= 0) fr |= 1u << (inv[y] + 1);
#endif
        for (int qj = 0; qj < qi; qj++) if (K->adj[q] >> Q[qj] & 1) must |= 1u << (n0 + qj);
        nv[qi].must = must; nv[qi].free = fr & ~must; }
    if (n0 + nq > MAXN) { fprintf(stderr, "edge_glue: glue too large\n"); exit(3); }
    char desc[512]; int p = snprintf(desc, sizeof desc, "G10 %s A=%s a=%d K=%s w=%d sigma=", tag, A->g6, a, K->g6, w);
    for (int x = 0; x < dA; x++) if (A->adj[a] >> x & 1) p += snprintf(desc + p, sizeof desc - p, "%d>%d,", x, sig[x]);
    return run_glue(n0, base, nv, nq, desc);
}

/* G15 with emb[P-vertex of A] = B-vertex (an induced embedding of A[P] into B) */
static int glue15(const Graph *A, int a, const Graph *B, const int *emb, const char *tag) {
    m32 base[MAXN]; int n0 = make_base(A, base), dA = A->n;
    m32 link = A->adj[a] << 1, img = 0; int pofb[MAXN]; for (int i = 0; i < MAXN; i++) pofb[i] = -1;
    for (int x = 0; x < dA; x++) if (x != a && !(A->adj[a] >> x & 1)) { img |= 1u << emb[x]; pofb[emb[x]] = x; }
    int R[MAXN], nr = 0; for (int y = 0; y < B->n; y++) if (!(img >> y & 1)) R[nr++] = y;
    NewV nv[MAXN];
    for (int ri = 0; ri < nr; ri++) { int r = R[ri]; m32 must = 0;
        for (int y = 0; y < B->n; y++) if (pofb[y] >= 0 && (B->adj[r] >> y & 1)) must |= 1u << (pofb[y] + 1);
        for (int rj = 0; rj < ri; rj++) if (B->adj[r] >> R[rj] & 1) must |= 1u << (n0 + rj);
        nv[ri].must = must; nv[ri].free = link & ~must; }
    if (n0 + nr > MAXN) { fprintf(stderr, "edge_glue: glue too large\n"); exit(3); }
    char desc[512]; int p = snprintf(desc, sizeof desc, "G15 %s A=%s a=%d B=%s emb=", tag, A->g6, a, B->g6);
    for (int x = 0; x < dA; x++) if (x != a && !(A->adj[a] >> x & 1)) p += snprintf(desc + p, sizeof desc - p, "%d>%d,", x, emb[x]);
    return run_glue(n0, base, nv, nr, desc);
}

/* static pre-check for G15: B + a + u (a ~ u only; u ~ a and the image S) clean -- an induced subgraph of every completion */
static int g15_static_ok(const Graph *B, m32 S) {
    int n = B->n + 2; m32 adj[MAXN]; memset(adj, 0, sizeof adj);
    for (int y = 0; y < B->n; y++) adj[y] = B->adj[y];
    int a = B->n, u = B->n + 1; adj[a] = 1u << u; adj[u] = 1u << a | S;
    for (int y = 0; y < B->n; y++) if (S >> y & 1) adj[y] |= 1u << u;
    return clean_whole(n, adj, 1u << a | 1u << u, 0);
}

/* ---------- isomorphisms / embeddings by backtracking ---------- */
/* map vertices of X (list xs) into Y (allowed ys), adjacency preserved both ways; iso: |xs| == |ys|; callback per complete map */
typedef int (*MapCb)(const int *map, void *ctx);
static int map_rec(const m32 *X, const int *xs, int nx, const m32 *Y, m32 ys, int i, int *map, m32 used, MapCb cb, void *ctx) {
    if (i == nx) return cb(map, ctx);
    int x = xs[i];
    for (m32 c = ys & ~used; c; c &= c - 1) { int y = __builtin_ctz(c), ok = 1;
        for (int j = 0; j < i; j++) { int xa = (X[x] >> xs[j]) & 1, ya = (Y[y] >> map[xs[j]]) & 1; if (xa != ya) { ok = 0; break; } }
        if (!ok) continue;
        map[x] = y; int r = map_rec(X, xs, nx, Y, ys, i + 1, map, used | 1u << y, cb, ctx); if (r) return r; }
    return 0;
}

/* ---------- T10 / T15 ---------- */
static Graph gA[MAXG], gB[MAXG]; static int nA, nB;
static int alive[MAXG];
typedef struct { const Graph *A; int a; const Graph *K; int w; int best; char tag[16]; } C10;
static int cb10(const int *map, void *ctx) { C10 *c = ctx; int v = glue10(c->A, c->a, c->K, c->w, map, c->tag); if (v > c->best) c->best = v; return v == 2; }
/* best verdict over all sigma for (A, a; K, w): 2 YES, 1 UNK, 0 NO; -1 if the links are not isomorphic */
static int t10_pair(const Graph *A, int a, const Graph *K, int w, const char *tag) {
    m32 la = A->adj[a], lk = K->adj[w]; if (pc(la) != pc(lk)) return -1;
    int xs[MAXN], nx = 0; for (m32 x = la; x; x &= x - 1) xs[nx++] = __builtin_ctz(x);
    /* quick invariant: sorted link degree sequences */
    int da[MAXN], dk[MAXN], k = 0; for (m32 x = la; x; x &= x - 1) da[k++] = pc(A->adj[__builtin_ctz(x)] & la);
    k = 0; for (m32 x = lk; x; x &= x - 1) dk[k++] = pc(K->adj[__builtin_ctz(x)] & lk);
    int ca[MAXN] = {0}, ck[MAXN] = {0}; for (int i = 0; i < nx; i++) { ca[da[i]]++; ck[dk[i]]++; }
    if (memcmp(ca, ck, sizeof ca)) return -1;
    C10 c = { A, a, K, w, -1, "" }; snprintf(c.tag, sizeof c.tag, "%s", tag); int map[MAXN];
    map_rec(A->adj, xs, nx, K->adj, lk, 0, map, 0, cb10, &c);
    return c.best < 0 ? -1 : c.best;
}
typedef struct { const Graph *A; int a; const Graph *B; int best; long nemb, nstatic; } C15;
static int cb15(const int *map, void *ctx) { C15 *c = ctx; c->nemb++;
    m32 S = 0; for (int x = 0; x < c->A->n; x++) if (x != c->a && !(c->A->adj[c->a] >> x & 1)) S |= 1u << map[x];
    if (!g15_static_ok(c->B, S)) { c->nstatic++; if (c->best < 0) c->best = 0; return 0; }
    int v = glue15(c->A, c->a, c->B, map, "mixed"); if (v > c->best) c->best = v; return v == 2; }
static int t15_pair(const Graph *A, int a, const Graph *B, long *nemb, long *nstatic) {
    int xs[MAXN], nx = 0; for (int x = 0; x < A->n; x++) if (x != a && !(A->adj[a] >> x & 1)) xs[nx++] = x;
    C15 c = { A, a, B, -1, 0, 0 }; int map[MAXN]; m32 all = (B->n == 32) ? ~0u : (1u << B->n) - 1;
    map_rec(A->adj, xs, nx, B->adj, all, 0, map, 0, cb15, &c);
    *nemb += c.nemb; *nstatic += c.nstatic; return c.best < 0 ? 0 : c.best;   /* no embedding at all: NO */
}

/* T10-only closure over the list gA (alive[]): returns the number left */
static int t10_closure(const char *tag) {
    int left = 0; for (int i = 0; i < nA; i++) left += alive[i];
    for (int round = 1;; round++) {
        int died = 0; static int dead_now[MAXG]; memset(dead_now, 0, sizeof(int) * nA);
        for (int i = 0; i < nA; i++) { if (!alive[i]) continue;
            for (int a = 0; a < gA[i].n; a++) { int best = 0;
                for (int j = 0; j < nA && best < 2; j++) { if (!alive[j]) continue;
                    for (int w = 0; w < gA[j].n && best < 2; w++) { int v = t10_pair(&gA[i], a, &gA[j], w, tag); if (v > best) best = v; } }
                if (best == 0) { dead_now[i] = 1; died++; SAY("round %d: dead %s (vertex %d, t=%d): no partner", round, gA[i].g6, a, pc(gA[i].adj[a])); break; }
            } }
        for (int i = 0; i < nA; i++) if (dead_now[i]) alive[i] = 0;
        left -= died;
        SAY("round %d: %d died, %d left; glues so far YES %ld NO %ld UNK %ld", round, died, left, g_cnt[2], g_cnt[0], g_cnt[1]);
        if (!died || !left) break;
    }
    return left;
}

static void usage(void) {
    fprintf(stderr, "usage: edge_glue --mode control --w FILE | --mode regular --a FILE | --mode mixed --a FILE --b FILE\n"
        "       [--deg-cap D] [--node-limit N] [--glues FILE] [--brute-max B] [--py-degree] [--verbose]\n"); exit(2);
}

int main(int argc, char **argv) {
    const char *mode = NULL, *fa = NULL, *fb = NULL, *fw = NULL, *fg = NULL;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--mode") && i + 1 < argc) mode = argv[++i];
        else if (!strcmp(argv[i], "--a") && i + 1 < argc) fa = argv[++i];
        else if (!strcmp(argv[i], "--b") && i + 1 < argc) fb = argv[++i];
        else if (!strcmp(argv[i], "--w") && i + 1 < argc) fw = argv[++i];
        else if (!strcmp(argv[i], "--glues") && i + 1 < argc) fg = argv[++i];
        else if (!strcmp(argv[i], "--deg-cap") && i + 1 < argc) g_deg = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--node-limit") && i + 1 < argc) g_node_limit = atol(argv[++i]);
        else if (!strcmp(argv[i], "--brute-max") && i + 1 < argc) g_brute_max = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--py-degree")) g_strict = 0;
        else if (!strcmp(argv[i], "--t15-from") && i + 1 < argc) g_t15_from = argv[++i];
        else if (!strcmp(argv[i], "--verbose")) g_verbose = 1;
        else usage();
    }
    if (!mode) usage();
    if (fg) { g_glues = fopen(fg, "w"); if (!g_glues) { fprintf(stderr, "edge_glue: cannot write %s\n", fg); return 2; } }
    if (g_brute_max > 24) { fprintf(stderr, "edge_glue: --brute-max at most 24\n"); return 2; }
#ifdef MUT_LINKFREE
    SAY("MUTANT build: MUT_LINKFREE");
#endif
#ifdef MUT_NOREG
    SAY("MUTANT build: MUT_NOREG");
#endif
    if (!strcmp(mode, "control")) {
        if (!fw) usage(); if (g_deg < 0) g_deg = 0;
        static Graph W[64]; int nw = read_graphs(fw, W, 64), bad = 0; long tot = 0;
        SAY("control: %d witnesses from %s; deg cap %d; node limit %ld", nw, fw, g_deg, g_node_limit);
        for (int wi = 0; wi < nw; wi++) { const Graph *G = &W[wi]; int n = G->n;
            if (!clean_whole(n, G->adj, 0, 0)) { SAY("FAIL: control witness %d is not clean", wi + 1); return 1; }
            nA = 0;
            for (int v = 0; v < n; v++) { /* N(v) as a graph, vertex order = increasing index */
                Graph *H = &gA[nA++]; memset(H, 0, sizeof *H); int idx[MAXN], k = 0; for (int x = 0; x < n; x++) idx[x] = -1;
                for (int x = 0; x < n; x++) if (G->adj[v] >> x & 1) idx[x] = k++;
                H->n = k; for (int x = 0; x < n; x++) if (idx[x] >= 0) for (int y = 0; y < n; y++) if (idx[y] >= 0 && (G->adj[x] >> y & 1)) H->adj[idx[x]] |= 1u << idx[y];
                g6_encode(H->n, H->adj, H->g6); }
            for (int u = 0; u < n; u++) for (int a = 0; a < n; a++) { if (!(G->adj[u] >> a & 1)) continue;
                const Graph *A = &gA[u], *K = &gA[a]; int ia = -1, iw = -1, k = 0, map[MAXN];
                int ixA[MAXN], ixK[MAXN]; k = 0; for (int x = 0; x < n; x++) ixA[x] = (G->adj[u] >> x & 1) ? k++ : -1;
                k = 0; for (int x = 0; x < n; x++) ixK[x] = (G->adj[a] >> x & 1) ? k++ : -1;
                ia = ixA[a]; iw = ixK[u];
                for (int x = 0; x < n; x++) if (ixA[x] >= 0 && ixK[x] >= 0) map[ixA[x]] = ixK[x];
                int v10 = glue10(A, ia, K, iw, map, "control");
                /* B' = non-N(a) (order n - 1 - deg a), S = P = N(u) - N[a] */
                Graph B; memset(&B, 0, sizeof B); int ixB[MAXN]; k = 0; for (int x = 0; x < n; x++) ixB[x] = (x != a && !(G->adj[a] >> x & 1)) ? k++ : -1;
                B.n = k; for (int x = 0; x < n; x++) if (ixB[x] >= 0) for (int y = 0; y < n; y++) if (ixB[y] >= 0 && (G->adj[x] >> y & 1)) B.adj[ixB[x]] |= 1u << ixB[y];
                g6_encode(B.n, B.adj, B.g6);
                int emb[MAXN]; for (int x = 0; x < n; x++) if (ixA[x] >= 0 && ixB[x] >= 0) emb[ixA[x]] = ixB[x];
                int v15 = glue15(A, ia, &B, emb, "control");
                tot += 2; if (v10 != 2 || v15 != 2) { bad++; SAY("FAIL: witness %d edge %d-%d: G10 %d G15 %d (2 = YES)", wi + 1, u, a, v10, v15); } }
            for (int i = 0; i < nA; i++) alive[i] = 1;
            int left = t10_closure("ctlclosure");
            SAY("control witness %d (order %d): closure over its %d neighbourhoods keeps %d", wi + 1, n, nA, left);
            if (left != nA) bad++;
        }
        SAY("control: %ld glues, %d failures; glues YES %ld NO %ld UNK %ld; brute checked %ld, disagreements %ld", tot, bad, g_cnt[2], g_cnt[0], g_cnt[1], g_brute_checked, g_brute_disagree);
        SAY("control %s", bad || g_brute_disagree ? "FAIL" : "PASS");
        return bad || g_brute_disagree ? 1 : 0;
    }
    if (!strcmp(mode, "regular")) {
        if (!fa) usage(); if (g_deg < 0) g_deg = 10;
        nA = read_graphs(fa, gA, MAXG);
        for (int i = 0; i < nA; i++) { if (gA[i].n != 10) { SAY("FAIL: %s is not of order 10", gA[i].g6); return 1; }
            if (!clean_whole(gA[i].n, gA[i].adj, 0, 0)) { SAY("FAIL: %s is not clean", gA[i].g6); return 1; } alive[i] = 1; }
        SAY("regular: %d A from %s (G frame, order 10); deg cap %d; node limit %ld; strict degree %d", nA, fa, g_deg, g_node_limit, g_strict);
        int left = t10_closure("regular");
        SAY("regular: fixed point %d of %d; glues YES %ld NO %ld UNK %ld; brute checked %ld, disagreements %ld", left, nA, g_cnt[2], g_cnt[0], g_cnt[1], g_brute_checked, g_brute_disagree);
        for (int i = 0; i < nA; i++) if (alive[i]) SAY("alive %s", gA[i].g6);
        return g_brute_disagree ? 1 : 0;
    }
    if (!strcmp(mode, "mixed")) {
        if (!fa || !fb) usage(); if (g_deg < 0) g_deg = 15;
        nA = read_graphs(fa, gA, MAXG); nB = read_graphs(fb, gB, MAXG);
        for (int i = 0; i < nA; i++) if (gA[i].n != 10 || !clean_whole(10, gA[i].adj, 0, 0)) { SAY("FAIL: A %s not an order-10 clean graph", gA[i].g6); return 1; }
        for (int i = 0; i < nB; i++) if (gB[i].n != 11 || !clean_whole(11, gB[i].adj, 0, 0)) { SAY("FAIL: B %s not an order-11 clean graph", gB[i].g6); return 1; }
        SAY("mixed: %d A from %s, %d B' from %s (G frame); deg cap %d; node limit %ld; strict degree %d", nA, fa, nB, fb, g_deg, g_node_limit, g_strict);
        long npair[3] = {0, 0, 0}, nemb = 0, nstatic = 0;
        for (int i = 0; i < nA; i++) for (int a = 0; a < 10; a++) { int best = 0;
            for (int j = 0; j < nB && best < 2; j++) { int v = t15_pair(&gA[i], a, &gB[j], &nemb, &nstatic); if (v > best) best = v; }
            npair[best]++;
            SAY("T15 %s a=%d t=%d %s", gA[i].g6, a, pc(gA[i].adj[a]), best == 2 ? "YES" : best == 1 ? "UNK" : "NO"); }
        SAY("mixed: (A, a) pairs %ld: T15 YES %ld, UNK %ld, NO %ld; embeddings %ld (%ld refused by the static check); glues YES %ld NO %ld UNK %ld; brute checked %ld, disagreements %ld",
            npair[0] + npair[1] + npair[2], npair[2], npair[1], npair[0], nemb, nstatic, g_cnt[2], g_cnt[0], g_cnt[1], g_brute_checked, g_brute_disagree);
        SAY("mixed: %s", npair[1] + npair[2] == 0 ? "MIXED EMPTY (every T15 is NO)" : "MIXED NOT EMPTY");
        return g_brute_disagree ? 1 : 0;
    }
    if (!strcmp(mode, "closure")) {   /* Theorem closure: T10 (partners among the alive A, DEG 15) or T15; fixed point; MIXED */
        if (!fa || !fb) usage(); if (g_deg < 0) g_deg = 15;
        nA = read_graphs(fa, gA, MAXG); nB = read_graphs(fb, gB, MAXG);
        for (int i = 0; i < nA; i++) if (gA[i].n != 10 || !clean_whole(10, gA[i].adj, 0, 0)) { SAY("FAIL: A %s not an order-10 clean graph", gA[i].g6); return 1; }
        for (int i = 0; i < nB; i++) if (gB[i].n != 11 || !clean_whole(11, gB[i].adj, 0, 0)) { SAY("FAIL: B %s not an order-11 clean graph", gB[i].g6); return 1; }
        SAY("closure: %d A from %s, %d B' from %s (G frame); deg cap %d; node limit %ld; strict degree %d", nA, fa, nB, fb, g_deg, g_node_limit, g_strict);
        static signed char t15[MAXG][10]; long nemb = 0, nstatic = 0, n15[3] = {0, 0, 0};
        if (g_t15_from) {   /* T15 verdicts from earlier --mode mixed logs ("T15 <g6> a=<a> t=<t> YES|UNK|NO"); every pair must be present */
            for (int i = 0; i < nA; i++) for (int a = 0; a < 10; a++) t15[i][a] = -1;
            FILE *f = fopen(g_t15_from, "r"); if (!f) { SAY("FAIL: cannot open %s", g_t15_from); return 2; }
            char line[1024];
            while (fgets(line, sizeof line, f)) { char *p = strstr(line, " T15 "); if (!p) continue;
                char g6[64], vs[8]; int a, t; if (sscanf(p, " T15 %63s a=%d t=%d %7s", g6, &a, &t, vs) != 4 || a < 0 || a > 9) continue;
                int v = !strcmp(vs, "YES") ? 2 : !strcmp(vs, "UNK") ? 1 : !strcmp(vs, "NO") ? 0 : -1; if (v < 0) continue;
                for (int i = 0; i < nA; i++) if (!strcmp(gA[i].g6, g6)) { if (t15[i][a] >= 0 && t15[i][a] != v) { SAY("FAIL: conflicting T15 for %s a=%d", g6, a); return 1; } t15[i][a] = v; } }
            fclose(f);
            for (int i = 0; i < nA; i++) for (int a = 0; a < 10; a++) { if (t15[i][a] < 0) { SAY("FAIL: no T15 verdict for %s a=%d in %s", gA[i].g6, a, g_t15_from); return 1; } n15[(int)t15[i][a]]++; }
            SAY("closure: T15 verdicts read from %s", g_t15_from);
        } else
        for (int i = 0; i < nA; i++) for (int a = 0; a < 10; a++) { int best = 0;
            for (int j = 0; j < nB && best < 2; j++) { int v = t15_pair(&gA[i], a, &gB[j], &nemb, &nstatic); if (v > best) best = v; }
            t15[i][a] = best; n15[best]++; }
        SAY("closure: T15 over %d pairs: YES %ld UNK %ld NO %ld", nA * 10, n15[2], n15[1], n15[0]);
        size_t msz = (size_t)nA * 10 * nA * 10; signed char *memo = malloc(msz);
        if (!memo) { SAY("FAIL: memo allocation"); return 1; } memset(memo, -2, msz);
#define MEMO(i, a, j, w) memo[(((size_t)(i) * 10 + (a)) * nA + (j)) * 10 + (w)]
        for (int i = 0; i < nA; i++) alive[i] = 1;
        int left = nA;
        for (int round = 1;; round++) {
            int died = 0; static int dead_now[MAXG]; memset(dead_now, 0, sizeof(int) * nA);
            for (int i = 0; i < nA; i++) { if (!alive[i]) continue;
                for (int a = 0; a < 10; a++) { if (t15[i][a] > 0) continue;
                    int best = 0;
                    for (int j = 0; j < nA && best < 2; j++) { if (!alive[j]) continue;
                        for (int w = 0; w < 10 && best < 2; w++) {
                            if (MEMO(i, a, j, w) == -2) MEMO(i, a, j, w) = t10_pair(&gA[i], a, &gA[j], w, "closure");
                            if (MEMO(i, a, j, w) > best) best = MEMO(i, a, j, w); } }
                    if (best == 0) { dead_now[i] = 1; died++; SAY("round %d: dead %s (vertex %d, t=%d): no T10 partner, T15 NO", round, gA[i].g6, a, pc(gA[i].adj[a])); break; } } }
            for (int i = 0; i < nA; i++) if (dead_now[i]) alive[i] = 0;
            left -= died;
            SAY("closure round %d: %d died, %d left; glues so far YES %ld NO %ld UNK %ld", round, died, left, g_cnt[2], g_cnt[0], g_cnt[1]);
            if (!died || !left) break;
        }
        long nmixed = 0; for (int i = 0; i < nA; i++) if (alive[i]) for (int a = 0; a < 10; a++) if (t15[i][a] > 0) { nmixed++;
            SAY("MIXED %s a=%d t=%d T15=%s", gA[i].g6, a, pc(gA[i].adj[a]), t15[i][a] == 2 ? "YES" : "UNK"); }
        for (int i = 0; i < nA; i++) if (alive[i]) SAY("alive %s", gA[i].g6);
        SAY("closure: fixed point %d of %d A; MIXED pairs %ld; embeddings %ld (%ld static-refused); glues YES %ld NO %ld UNK %ld; brute checked %ld, disagreements %ld",
            left, nA, nmixed, nemb, nstatic, g_cnt[2], g_cnt[0], g_cnt[1], g_brute_checked, g_brute_disagree);
        SAY("closure: %s", nmixed == 0 ? "MIXED EMPTY at the fixed point => every order-27 witness is 10-regular" : "MIXED NOT EMPTY at the fixed point");
        free(memo);
        return g_brute_disagree ? 1 : 0;
    }
    usage(); return 2;
}
