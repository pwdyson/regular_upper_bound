/* window_ref.c (2026-11-30, T3-RF1; the user: "build the C reference for T3-RF1 now") -- an independent reference for
 * pool_filter's window test, written from tests/window_ref.py's definition only: no repo header (no window_core.h,
 * kappa_core.h, rows_core.h), no pair table, no capacity / demand / kappa bounds of the screens.
 *
 * usage: window_ref OMEGA ALPHA MINREG T LO HI [--maxreg M] [--mu CAP] [--triple] [--hash-memo] [--adeg] [--set D1/D2/..] [--node-limit N] < rows
 * Input: depth-0 list lines "<B g6> <mask> <mask> ..." (masks decimal, bit v = B vertex v). For each line prints
 *   "<g6> PASS|PRUNE|UNKNOWN nodes=<n>"  (UNKNOWN: the node limit was reached; default no limit).
 * PASS iff some multiset of T rows (as window_ref.py) has
 *   - every column b: deg_B(b) + c_b in the degree set (default [LO, HI]); sum of |row| <= T (HI - 1);
 *   - every pair of chosen rows (repeats included) compatible: an adjacency e with B + u + a1 + a2 clean;
 *   - --mu CAP: each row used at most mu(row) times, mu = the most twin copies of the row with some clean graph among
 *     them (every graph on the copies tried, copy by copy); a value >= CAP counts as unlimited;
 *   - --triple: every triple clean for some choice of its three adjacencies, each allowed for its pair;
 *   - --adeg: window_ref.py's A-degree test, verbatim.
 * "clean" = no regular induced subgraph on >= MINREG vertices, no OMEGA-clique, no ALPHA-independent set; u is adjacent
 * to the chosen row vertices only, row vertex a to its row's B vertices and u.
 *
 * Search: every non-decreasing sequence of row indices of length T (= every multiset), cut only by facts that hold for
 * every extension of a partial multiset: a column over max(set); a column short of min(set) with fewer picks left than
 * it needs, or with no remaining row containing it; the size total; a pair / triple / mu failure among the rows chosen.
 * Candidates for the next pick: rows >= the last index compatible with every row chosen so far.
 * Clean tests: B + u once, each row once (subsets containing a), each pair / triple only on the subsets containing all
 * of its row vertices (the smaller parts were tested before), every such subset enumerated.
 * build: gcc -O3 -march=x86-64-v2 -o bin/window_ref src/window_ref.c        test: tests/test_window_ref_c.sh */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

typedef uint64_t u64;
static int OM, AL, MR, MX = 1 << 30, T, LO, HI, MUCAP = 0, TRI = 0, ADEG = 0, SMIN, HASHMEMO = 0;   /* MX: --maxreg (eq: 6) */
static int inset[128];
static long long NLIM = -1, nodes;
static int n, R, N;                 /* B order, rows, vertices of the full graph (n + 1 + T) */
static u64 B[64], *rowm; static int *rsz, RCAP;   /* rows grow as read (2026-12-04: was a fixed 1024; T3-RF1 lines have up to 2,100) */
#define MAX_ROWS 32768              /* the pair table is R * R bytes: 1 GB here */
static int deg[64];
static signed char *pb;             /* pair bits per (i <= j): -1 unknown, else bit0 = e 0 ok, bit1 = e 1 ok */
static int *mu_;                    /* -1 unknown */
static unsigned char *trimemo;      /* triple memo: 0 unknown, 1 ok, 2 bad (R <= 160; else the hash below) */
static int base_ok, *row_ok;
static int pick[64], cnt[64];

static int popc(u64 x) { return __builtin_popcountll(x); }

/* every subset of `fr` together with `must` (the vertices in adj): regular-bad? */
static int bad_subset(const u64 *adj, u64 fr, u64 must) {
  int kmin = MR; if (OM < kmin) kmin = OM; if (AL < kmin) kmin = AL; if (kmin < 2) kmin = 2;
  u64 S = 0;
  for (;;) {
    u64 X = S | must; int k = popc(X);
    if (k >= kmin) {
      int v0 = __builtin_ctzll(X), d = popc(adj[v0] & X), reg = 1; u64 Y = X & (X - 1);
      while (Y) { int v = __builtin_ctzll(Y); Y &= Y - 1; if (popc(adj[v] & X) != d) { reg = 0; break; } }
      if (reg && ((k >= MR && k <= MX) || (d == k - 1 && k >= OM) || (d == 0 && k >= AL))) return 1;
    }
    if (S == fr) break;
    S = (S - fr) & fr;
  }
  return 0;
}
/* graph B + u + rows r[0..m-1] with the given row-row edges (edge bit for pair (x, y), x < y, at index x * m + y) */
static void build(u64 *adj, const int *r, int m, const int *e) {
  int u = n;
  for (int v = 0; v < n; v++) adj[v] = B[v];
  adj[u] = 0;
  for (int x = 0; x < m; x++) {
    int a = n + 1 + x; adj[a] = (1ULL << u) | rowm[r[x]]; adj[u] |= 1ULL << a;
    for (int v = 0; v < n; v++) if (rowm[r[x]] >> v & 1) adj[v] |= 1ULL << a;
  }
  for (int x = 0; x < m; x++) for (int y = x + 1; y < m; y++)
    if (e[x * m + y]) { adj[n + 1 + x] |= 1ULL << (n + 1 + y); adj[n + 1 + y] |= 1ULL << (n + 1 + x); }
}
static u64 bmask(void) { return n + 1 >= 64 ? ~0ULL : (1ULL << (n + 1)) - 1; }
static int rowclean(int i) {
  if (row_ok[i] < 0) { u64 adj[64]; int r[1] = {i}, e[1] = {0}; build(adj, r, 1, e);
    row_ok[i] = base_ok && !bad_subset(adj, bmask(), 1ULL << (n + 1)); }
  return row_ok[i];
}
static int pairbits(int i, int j) {          /* i <= j */
  long long k = (long long)i * R + j;
  if (pb[k] < 0) {
    int r[2] = {i, j}, v = 0;
    if (rowclean(i) && rowclean(j)) for (int e = 0; e < 2; e++) {
      int ed[4] = {0, e, 0, 0}; u64 adj[64]; build(adj, r, 2, ed);
      if (!bad_subset(adj, bmask(), (1ULL << (n + 1)) | (1ULL << (n + 2)))) v |= 1 << e;
    }
    pb[k] = (signed char)v;
  }
  return pb[k];
}
static int pb2(int i, int j) { return i <= j ? pairbits(i, j) : pairbits(j, i); }
/* hashed triple memo for any R (2026-11-30: 201-287 rows made every triple a recomputation, 53 s for 3 lines):
 * open addressing, 2^22 slots, key (i, j, k) + 1; a full table just stops memoising (time only) */
#define TH_BITS 22
static u64 *thk; static unsigned char *thv; static long th_used;
static int th_get(u64 key) {
  u64 h = (key * 0x9E3779B97F4A7C15ULL) >> (64 - TH_BITS);
  for (;;) { if (thk[h] == 0) return 0; if (thk[h] == key) return thv[h]; h = (h + 1) & ((1ULL << TH_BITS) - 1); }
}
static void th_put(u64 key, int v) {
  if (th_used >= (1L << TH_BITS) * 3 / 4) return;
  u64 h = (key * 0x9E3779B97F4A7C15ULL) >> (64 - TH_BITS);
  while (thk[h] != 0 && thk[h] != key) h = (h + 1) & ((1ULL << TH_BITS) - 1);
  if (thk[h] == 0) th_used++;
  thk[h] = key; thv[h] = (unsigned char)v;
}
static int triple_ok(int i, int j, int k) {  /* i <= j <= k */
  long long id = -1; u64 hk = (((u64)i * (u64)R + (u64)j) * (u64)R + (u64)k) + 1;
  if (trimemo) { id = ((long long)i * R + j) * R + k; if (trimemo[id]) return trimemo[id] == 1; }
  else if (thk) { int v = th_get(hk); if (v) return v == 1; }
  int r[3] = {i, j, k}, ok = 0, b01 = pairbits(i, j), b02 = pairbits(i, k), b12 = pairbits(j, k);
  for (int e01 = 0; e01 < 2 && !ok; e01++) if (b01 >> e01 & 1)
    for (int e02 = 0; e02 < 2 && !ok; e02++) if (b02 >> e02 & 1)
      for (int e12 = 0; e12 < 2 && !ok; e12++) if (b12 >> e12 & 1) {
        int ed[9] = {0}; ed[0 * 3 + 1] = e01; ed[0 * 3 + 2] = e02; ed[1 * 3 + 2] = e12; u64 adj[64]; build(adj, r, 3, ed);
        if (!bad_subset(adj, bmask(), 7ULL << (n + 1))) ok = 1;
      }
  if (trimemo) trimemo[id] = ok ? 1 : 2;
  else if (thk) th_put(hk, ok ? 1 : 2);
  return ok;
}
/* mu: the most copies t of row i with some clean graph on them; copy k gets every edge vector to copies 0..k-1 and is
 * tested on the subsets containing it (the graph without it was clean) */
static int mu_best, mu_goal;
static void mu_dfs(int i, int k, u64 *adj) {
  if (k > mu_best) mu_best = k;
  if (mu_best >= mu_goal || n + 1 + k >= 64) return;
  int a = n + 1 + k;
  for (u64 ev = 0; ev < (1ULL << k) && mu_best < mu_goal; ev++) {
    u64 ad2[64]; memcpy(ad2, adj, sizeof(u64) * (size_t)a);
    ad2[a] = (1ULL << n) | rowm[i]; ad2[n] |= 1ULL << a;
    for (int v = 0; v < n; v++) if (rowm[i] >> v & 1) ad2[v] |= 1ULL << a;
    for (int y = 0; y < k; y++) if (ev >> y & 1) { ad2[a] |= 1ULL << (n + 1 + y); ad2[n + 1 + y] |= 1ULL << a; }
    u64 fr = (a >= 64 ? ~0ULL : (1ULL << a) - 1);
    if (!bad_subset(ad2, fr, 1ULL << a)) mu_dfs(i, k + 1, ad2);
  }
}
static int mu(int i) {
  if (mu_[i] < 0) {
    if (!rowclean(i)) mu_[i] = 0;
    else { u64 adj[64]; int r[1] = {i}, e[1] = {0}; build(adj, r, 1, e); adj[n] = 0;   /* B + u, no copy yet */
      for (int v = 0; v < n; v++) adj[v] = B[v];
      mu_best = 0; mu_goal = MUCAP; mu_dfs(i, 0, adj);
      mu_[i] = mu_best >= MUCAP ? (1 << 20) : mu_best; }
  }
  return mu_[i];
}
static int adeg_ok(void) {   /* window_ref.py's --adeg block, verbatim */
  int ef = 0, ep = 0, S = 0;
  for (int x = 0; x < T; x++) {
    int sz = rsz[pick[x]], l = LO - 1 - sz, u = HI - 1 - sz, fc = 0, pp = 0; if (l < 0) l = 0; if (u > T - 1) u = T - 1;
    for (int y = 0; y < T; y++) if (y != x) { int b = pb2(pick[x], pick[y]); if (b == 2) fc++; if (b & 2) pp++; }
    ef += fc; ep += pp;
    int any = 0; for (int d = (fc > l ? fc : l); d <= (pp < u ? pp : u); d++) { int t = 1 + sz + d; if (t >= 0 && t < 128 && inset[t]) { any = 1; break; } }
    if (!any) return 0;
  }
  for (int x = 0; x < T; x++) S += rsz[pick[x]];
  return !(T + S + ef > T * HI || T + S + ep < T * LO);
}
static int W;  /* words per candidate bitset */
static u64 *ncpool;  /* candidate bitsets, W words per depth (depth <= T) */
/* depth k picks made (pick[0..k-1]), size total S, cand = rows usable next (>= last, compatible with all chosen) */
static int dfs(int k, int S, const u64 *cand) {
  if (NLIM >= 0 && nodes >= NLIM) return -1;
  nodes++;
  int left = T - k;
  if (left == 0) {
    if (S > T * (HI - 1)) return 0;
    for (int v = 0; v < n; v++) { int t = deg[v] + cnt[v]; if (t < 0 || t >= 128 || !inset[t]) return 0; }
    return ADEG ? adeg_ok() : 1;
  }
  /* union and minimum size of the candidates (a candidate may be picked several times only if self-compatible; the
   * bounds below use every candidate, which only over-estimates what is reachable: sound) */
  u64 un = 0; int ms = 1 << 30, any = 0;
  for (int w = 0; w < W; w++) { u64 x = cand[w]; while (x) { int i = w * 64 + __builtin_ctzll(x); x &= x - 1;
    un |= rowm[i]; if (rsz[i] < ms) ms = rsz[i]; any = 1; } }
  if (!any) return 0;
  if (S + left * ms > T * (HI - 1)) return 0;
  for (int v = 0; v < n; v++) { int need = SMIN - deg[v] - cnt[v];
    if (need > 0 && (need > left || !(un >> v & 1))) return 0; }
  u64 *nc = ncpool + (size_t)(k + 1) * W; int res = 0;
  for (int w = 0; w < W && res == 0; w++) { u64 x = cand[w]; while (x && res == 0) { int j = w * 64 + __builtin_ctzll(x); x &= x - 1;
    /* add row j */
    int c = 0; for (int y = 0; y < k; y++) if (pick[y] == j) c++;
    if (c > 0 && !pairbits(j, j)) continue;
    if (MUCAP && c + 1 > mu(j)) continue;
    int over = 0; for (int v = 0; v < n; v++) if ((rowm[j] >> v & 1) && deg[v] + cnt[v] + 1 > HI) { over = 1; break; }
    if (over) continue;
    if (TRI) { int bad = 0;
      for (int a = 0; a < k && !bad; a++) for (int b = a + 1; b < k && !bad; b++) if (!triple_ok(pick[a], pick[b], j)) bad = 1;
      if (bad) continue; }
    pick[k] = j; for (int v = 0; v < n; v++) if (rowm[j] >> v & 1) cnt[v]++;
    /* next candidates: rows >= j compatible with j (j itself needs pairbits(j, j), already in the and) */
    memset(nc, 0, sizeof(u64) * (size_t)W);
    for (int ww = j / 64; ww < W; ww++) { u64 y = cand[ww]; if (ww == j / 64) y &= ~((1ULL << (j % 64)) - 1);
      while (y) { int i = ww * 64 + __builtin_ctzll(y); y &= y - 1; if (pairbits(j, i)) nc[ww] |= 1ULL << (i % 64); } }
    res = dfs(k + 1, S + rsz[j], nc);
    for (int v = 0; v < n; v++) if (rowm[j] >> v & 1) cnt[v]--;
  } }
  return res;
}
static int rd6(const char *s, u64 *adj) {
  int m = s[0] - 63, t = 0; if (m < 1 || m > 62) return -1;
  for (int v = 0; v < m; v++) adj[v] = 0;
  const char *p = s + 1; int bit = 6, val = 0;
  for (int j = 1; j < m; j++) for (int i = 0; i < j; i++) {
    if (bit == 6) { if (!*p) return -1; val = *p++ - 63; bit = 0; }
    if (val >> (5 - bit) & 1) { adj[i] |= 1ULL << j; adj[j] |= 1ULL << i; }
    bit++; t++;
  }
  return m;
}
int main(int argc, char **argv) {
  if (argc < 7) { fprintf(stderr, "usage: window_ref OMEGA ALPHA MINREG T LO HI [--maxreg M] [--mu CAP] [--triple] [--adeg] [--set D1/D2/..] [--node-limit N] < rows\n"); return 2; }
  OM = atoi(argv[1]); AL = atoi(argv[2]); MR = atoi(argv[3]); T = atoi(argv[4]); LO = atoi(argv[5]); HI = atoi(argv[6]);
  char *set = NULL;
  for (int a = 7; a < argc; a++) {
    if (!strcmp(argv[a], "--mu") && a + 1 < argc) MUCAP = atoi(argv[++a]);
    else if (!strcmp(argv[a], "--maxreg") && a + 1 < argc) MX = atoi(argv[++a]);
    else if (!strcmp(argv[a], "--triple")) TRI = 1;
    else if (!strcmp(argv[a], "--hash-memo")) HASHMEMO = 1;   /* the hashed triple memo at any R (tests) */
    else if (!strcmp(argv[a], "--adeg")) ADEG = 1;
    else if (!strcmp(argv[a], "--set") && a + 1 < argc) set = argv[++a];
    else if (!strcmp(argv[a], "--node-limit") && a + 1 < argc) NLIM = atoll(argv[++a]);
    else { fprintf(stderr, "window_ref: bad option %s\n", argv[a]); return 2; }
  }
  if (T < 1 || T > 60 || LO < 0 || HI < LO || HI > 127 || MUCAP < 0 || MUCAP > 60) { fprintf(stderr, "window_ref: bad T / LO / HI / mu cap\n"); return 2; }
  memset(inset, 0, sizeof inset);
  if (set) { char *s = strdup(set), *tok = strtok(s, "/"); while (tok) { int d = atoi(tok); if (d < 0 || d > 127) { fprintf(stderr, "window_ref: bad --set\n"); return 2; } inset[d] = 1; tok = strtok(NULL, "/"); } free(s);
    int mn = 999, mx = -1; for (int d = 0; d < 128; d++) if (inset[d]) { if (d < mn) mn = d; if (d > mx) mx = d; }
    if (mn != LO || mx != HI) { fprintf(stderr, "window_ref: --set needs LO = min and HI = max of the set\n"); return 2; } }
  else for (int d = LO; d <= HI; d++) inset[d] = 1;
  SMIN = LO;
  char *line = NULL; size_t lcap = 0;
  while (getline(&line, &lcap, stdin) > 0) {
    char *tok = strtok(line, " \t\n"); if (!tok) continue;
    char g6[128]; snprintf(g6, sizeof g6, "%s", tok);
    n = rd6(tok, B); if (n < 0) { fprintf(stderr, "window_ref: bad g6 %s\n", g6); return 1; }
    R = 0; while ((tok = strtok(NULL, " \t\n"))) {
      if (R >= MAX_ROWS) { fprintf(stderr, "window_ref: %s has > %d rows\n", g6, MAX_ROWS); return 1; }
      if (R >= RCAP) { RCAP = RCAP ? 2 * RCAP : 1024; rowm = realloc(rowm, sizeof(u64) * RCAP); rsz = realloc(rsz, sizeof(int) * RCAP);
        if (!rowm || !rsz) { fprintf(stderr, "window_ref: out of memory at %d rows\n", R); return 1; } }
      rowm[R] = strtoull(tok, NULL, 10); rsz[R] = popc(rowm[R]); R++; }
    N = n + 1 + (T > 3 ? T : 3);
    if (n + 1 + 3 > 64 || (MUCAP && n + 1 + MUCAP > 64)) { fprintf(stderr, "window_ref: graph too large for 64-bit masks\n"); return 1; }
    for (int v = 0; v < n; v++) deg[v] = popc(B[v]);
    pb = malloc((size_t)R * R + 1); if (!pb) { fprintf(stderr, "window_ref: out of memory (pair table, %d rows)\n", R); return 1; }
    memset(pb, -1, (size_t)R * R + 1);
    mu_ = malloc(sizeof(int) * (R + 1)); row_ok = malloc(sizeof(int) * (R + 1));
    for (int i = 0; i < R; i++) { mu_[i] = -1; row_ok[i] = -1; }
    trimemo = (TRI && R <= 160 && !HASHMEMO) ? calloc((size_t)R * R * R + 1, 1) : NULL;   /* dense to 160 rows; a dense table at 287 rows was slower than the hash */
    if (TRI && !trimemo) { if (!thk) { thk = malloc(sizeof(u64) << TH_BITS); thv = malloc((size_t)1 << TH_BITS); }
      memset(thk, 0, sizeof(u64) << TH_BITS); th_used = 0; }
    { u64 adj[64]; for (int v = 0; v < n; v++) adj[v] = B[v]; adj[n] = 0;   /* B + u clean (every subset) */
      u64 all = (n + 1 >= 64) ? ~0ULL : (1ULL << (n + 1)) - 1; base_ok = !bad_subset(adj, all, 0); }
    W = (R + 63) / 64; if (W < 1) W = 1;
    ncpool = calloc((size_t)(T + 2) * W, sizeof(u64)); if (!ncpool) { fprintf(stderr, "window_ref: out of memory\n"); return 1; }
    u64 *cand = ncpool;   /* depth 0's bitset; depth k + 1 writes ncpool + (k + 1) * W */
    for (int i = 0; i < R; i++) cand[i / 64] |= 1ULL << (i % 64);
    memset(cnt, 0, sizeof cnt); nodes = 0;
    int r = R ? dfs(0, 0, cand) : 0;
    /* rows_clean: rows with B + u + a clean -- 0 of R means the input does not fit OMEGA / ALPHA / MINREG (a wrong
     * frame refutes everything vacuously); bu_clean: B + u clean */
    int rc = 0; for (int i = 0; i < R; i++) rc += rowclean(i);
    printf("%s %s nodes=%lld rows=%d rows_clean=%d bu_clean=%d\n", g6, r < 0 ? "UNKNOWN" : r ? "PASS" : "PRUNE", nodes, R, rc, base_ok);
    fflush(stdout);
    free(pb); free(mu_); free(row_ok); free(trimemo); free(ncpool);
  }
  return 0;
}
