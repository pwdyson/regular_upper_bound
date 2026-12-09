/* window_core.h -- the window test shared by pool_filter and extend_range_k_i (2026-10-17; moved out of pool_filter.c,
 * plus the triple-level check from src/prototypes/pool_filter_triple_prop_20261017.c).
 *
 * Question for a graph B (nb, Bg) with depth-0 rows mk[0..nm-1] and the pair table (kappa_core.h, pl): is there a
 * multiset of wc_T rows, pairwise compatible (a repeated row self-compatible), each B vertex b covered c_b times with
 * deg_B(b) + c_b in [wc_LO, wc_HI], size total within [SMIN, SMAX]? PASS (1) = found, PRUNE (0) = none exists,
 * UNKNOWN (-1) = node limit. Options (globals): MUWIN (twin limits as repeat caps), CLIQUEB (weighted colouring bounds),
 * DEMANDB (minimum-coverage and incidence-total bounds), TRIW / TRIPROP (every triple of chosen rows jointly clean for
 * some pair-allowed adjacency choice; TRIPROP also restricts the candidates after each pick), PREFILTER (capacity
 * pre-filter). Every option only removes multisets that no real graph can give. All state is thread-local (KC_TLS).
 * Per graph: wc_begin(tmax) after nb, Bg, mk, nm are set and pl allocated; for the triple check the pair table's caught
 * bits must be in wc_pairbad (set KC_KEEP_BAD = &wc_pairbad around fill_pairs_bulk); then wc_window(T, LO, HI) per
 * window; wc_end() frees. Tests: tests/test_pool_filter_mu_window.sh, tests/test_window_core_triple.sh,
 * tests/test_window_core_memo.sh. Every test described option by option: gluing.md, "The window test: what is checked
 * for one B". */
#ifndef WINDOW_CORE_H
#define WINDOW_CORE_H
static KC_TLS int wc_T, wc_LO, wc_HI, EAMIN = 0, EAMAX = 1 << 20;
/* Degree set (2026-11-12, pool_filter --windows T:D1/D2/...): wc_DSET bit d = degree d allowed (0 = the interval [LO, HI],
 * as before); the caller passes LO = min, HI = max of the set. Each degree of H is in the set, so a B vertex b of degree d
 * in B needs its count c_b in {s - d}: cmask[b] bit c = allowed (cmin / cmax = its lowest / highest bit, so every interval
 * test stays sound), and search2 takes each column's need / room from the counts still reachable; an A vertex needs
 * 1 + |M| + deg_A in the set (dg_ok). The totals SMIN / SMAX and the struct / triple / quad / mu tests use no degrees. */
static KC_TLS uint64_t wc_DSET = 0;
/* One column's own degree set (2026-11-16, pool_filter --windows T:D1/D2/...@c=E1/E2/..., Fable order26.txt M1): column (B vertex)
 * wc_CCOL may only reach degrees in wc_DSET & wc_CSET; every other column keeps wc_DSET. Only a restriction (a subset of the
 * window's own set), so a PRUNE of the unrestricted window implies a PRUNE here. -1 = none (the default; nothing changes). */
static KC_TLS int wc_CCOL = -1; static KC_TLS uint64_t wc_CSET = 0;
static KC_TLS uint32_t cmask[KC_MAXN];
static KC_TLS int cmin[KC_MAXN], cmax[KC_MAXN], col[KC_MAXN];
static KC_TLS int SMIN, SMAX;
/* Column-driven search (2026-10-06, default; --old-search uses search() above). Same question: a multiset of T
 * rows, pairwise compatible (a repeated row must be self-compatible), every column within [cmin, cmax], size total
 * within [SMIN, SMAX]. State: C = rows still allowed for the remaining picks (compatible with every row chosen so far,
 * not hitting a saturated column, not forbidden). Branch on the column that still needs the most help relative to
 * its fewest covering rows; trying its covering rows r1 < r2 < ... in turn, branch i uses r_i and FORBIDS r1..r_(i-1)
 * for the rest of that subtree: every solution falls in exactly one branch (classified by the lowest-index row it uses
 * that covers the column), so the search is complete. When no column needs more, the same scheme runs over all of C. */
static KC_TLS uint64_t *CB;      /* compatibility bitsets: row i's compatible rows (self included iff self-compatible) */
static KC_TLS int CW;
/* --mu-window (2026-10-16, mu cap in the window tests; gemini_ideas21/22, chatgpt_ideas25): rows with the same mask m are
 * twins over B + u, so a multiset may use row i at most mu(m_i) times (kappa_core.h mu_of; a value at the cap MUCAP is
 * only a lower bound and counts as no limit). MUW[i] = that limit (T when unlimited); USE[i] = uses on the current path. */
static KC_TLS int MUWIN = 0, *MUW = 0, *USE = 0, MUWCAP = 8;   /* --mu-window-cap C: twin limits computed up to C */
/* --clique-bound (2026-10-16): at each search2 node, colour the allowed rows greedily into classes of pairwise
 * incompatible rows; the remaining picks are pairwise compatible (a repeat only of a self-compatible row), so they use at
 * most one row of each class, that row at most cap(r) = min(left, remaining twin limit) times if self-compatible, else
 * once. Prune if the sum over classes of the largest cap is below `left` (kappa's colouring bound, weighted). */
static KC_TLS int CLIQUEB = 0, DEMANDB = 0; static KC_TLS uint64_t *RB = 0;   /* RB[b]: bitset of the rows containing column b */
static KC_TLS uint64_t *SZB = 0;   /* 2026-11-06 prototype: SZB[z]: bitset of the rows of size z (0..nb) *//* --triple-window (2026-10-17): every triple of chosen rows must be jointly clean for some choice of the three
 * adjacency bits between their A vertices: B + u + a1 + a2 + a3 with no forbidden set through any two of them (sets through
 * one are excluded by the depth-0 rows; a set through all three contains a pair). Checked when a row is picked, against
 * every pair already chosen; answers memoised per graph. */
static KC_TLS int TRIW = 0, TSTK[64], TDEP = 0, wc_tri_on; static KC_TLS uint8_t *wc_pairbad; static KC_TLS uint64_t *wc_planes;  /* planes: 2026-11-06 prototype */ static KC_TLS long tri_tests, tri_hits, tri_bad;
#ifndef TRI_HB
#define TRI_HB 18
#endif
/* TRI_BITS: log2 of the triple memo's slots (default TRI_HB; pool_filter --triple-memo-bits). Each slot holds a CW-word
 * bitset, so memory is about 8 * CW << TRI_BITS bytes (2^21 at 1,115 rows, CW = 18: ~300 MB). The memo is exact at any size
 * (an evicted key is recomputed): the size changes only the time -- 2026-10-27, on a 1,115-row case-18 end check at 2e6
 * nodes, 2^18 slots evicted 1.7M of 2.0M fills, 2^21 none (1.9x faster), same verdict and the same triple tests. */
static KC_TLS int TRI_BITS = TRI_HB, TRI_ALLOC_BITS = 0; static KC_TLS long tri_fills_n;
/* MAXW_TRI: the most 64-row words the triple tables, the structure test and the class bounds handle (64 = 4,096 rows).
 * 2026-12-01 (R(4,6) pilot, TODO): overridable at compile time for bin/pool_filter_bigrows (-DMAXW_TRI=2048: 131,072
 * rows; classical (3,6) sides have up to ~67k rows); every array sized by it follows. The default build is unchanged. */
#ifndef MAXW_TRI
#define MAXW_TRI 64
#endif
struct tri_slot { uint64_t key; unsigned gen; };   /* 2026-11-06 prototype: key and generation side by side (one cache line) */
static KC_TLS struct tri_slot *TRI_SL; static KC_TLS unsigned TRI_GEN = 1;
/* Bulk triples (port of glue_mac's, 2026-10-17): S list of B + u (|S| + 3 admissible, degree spread <= 3), per-row
 * sub-lists; a key (j, k, ejk, eaj, eak) gives the bitset of third rows r with a forbidden set through all three A
 * vertices. Pair bits PB[i*nm+j] = adjacency choices allowed by the pair table (from fill_pairs_bulk's caught bits). */
static KC_TLS uint32_t *TS_S; static KC_TLS uint32_t (*TS_M)[4]; static KC_TLS uint8_t *TS_mn; static KC_TLS long TS_N;
static KC_TLS int **TS_RL, *TS_RLn, TS_RLc; static KC_TLS uint8_t *PB;
/* Vectorised scan (2026-10-27): per row r, TS_DR[r][q] = |mk[r] & S_q (B part)| + [u in S_q] for every q, and TS_RLM[r] =
 * the row list as a bitmask over q. A fill of (j, k) then takes the q in both lists whose degrees differ by eak - eaj,
 * 16 at a time (SSE2), instead of testing each q of the shorter list -- the same q, in the same (increasing) order, so the
 * same bits. Used when the arrays fit (TS_VEC_MAX bytes per graph); otherwise the scalar loop. TRI_CHECK builds run both
 * and compare. */
#ifndef TS_VEC_MAX
#define TS_VEC_MAX (256L << 20)
#endif
static KC_TLS uint8_t **TS_DR; static KC_TLS uint64_t **TS_RLM; static KC_TLS int TS_VEC, TS_QW;
/* TS_DOK[q] (2026-10-27): the degrees d (bit d) a forbidden set through S_q and the three A vertices can have -- any d if
 * |S_q| + 3 is a forbidden regular size, d = k - 1 for an OMEGA-clique, d = 0 for an ALPHA-set; only d = 3 if u is in S_q
 * (u is adjacent to the three A vertices only). The fill tests it before tri_fill_q (the same test as tri_fill_q's first
 * lines, which most candidates failed: the call itself was the cost). */
static KC_TLS uint32_t *TS_DOK;
/* 2026-11-20 (q03 profile: the per-candidate test took most of tri_fill, with many branch misses): TS_X[q] = {class
 * bit-plane 0, class bit-plane 1, SB, mn | hu << 8} -- each B vertex's degree class x (0..3) in S_q as two planes, so
 * tri_fill tests a candidate branch-free on all its vertices at once (the same test as tri_fill_q); TS_DOKB[q] = TS_DOK
 * as one byte for the vector compare: 0xFF any d, 0xFE none, 0xFD other (checked per candidate), else the one allowed d */
static KC_TLS uint32_t (*TS_X)[4]; static KC_TLS uint8_t *TS_DOKB;
/* caught bits of pair (a, b) (bit e: caught with edge choice e) from the planes or the byte table; 0 when neither exists */
static inline int wc_cbits(int a, int b) {
    if (wc_planes) { const uint64_t *P0 = wc_planes, *P1 = wc_planes + (size_t)nm * CW;
        return (int)(((P0[(size_t)a * CW + b / 64] >> (b % 64)) & 1) | (((P1[(size_t)a * CW + b / 64] >> (b % 64)) & 1) << 1)); }
    return wc_pairbad ? wc_pairbad[(long)a * nm + b] : 0;
}
/* allowed edge choices of pair (lo, hi), lo <= hi (bit e: allowed with e): from the planes when they exist, else PB */
static inline int pb_get(int lo, int hi) { return wc_planes ? (3 & ~wc_cbits(lo, hi)) : PB[(long)lo * nm + hi]; }
static void tri_prep(void) {
    free(TS_S); free(TS_M); free(TS_mn); TS_S = 0; TS_M = 0; TS_mn = 0; TS_N = 0;
    if (TS_RL) { for (int i = 0; i < TS_RLc; i++) free(TS_RL[i]); free(TS_RL); free(TS_RLn); }
    if (TS_DR) { for (int i = 0; i < TS_RLc; i++) { free(TS_DR[i]); free(TS_RLM[i]); } free(TS_DR); free(TS_RLM); TS_DR = 0; TS_RLM = 0; }
    TS_RLc = nm; TS_RL = calloc(nm ? nm : 1, sizeof(int *)); TS_RLn = calloc(nm ? nm : 1, sizeof(int));
    int n0 = nb + 1; long cap = 1024; TS_S = malloc(cap * 4); TS_M = malloc(cap * 16); TS_mn = malloc(cap);
    for (uint32_t S = 0; S < (1u << n0); S++) {
        int k = __builtin_popcount(S) + 3;
        if (!((k >= MINREG && k <= KMAXREG) || k == OMEGA || k == ALPHA)) continue;
        int dg[32] = {0}, mn = 99, mx = 0, bmn = 99;
        for (uint32_t m = S; m; m &= m - 1) { int v = __builtin_ctz(m), d = v < nb ? __builtin_popcount(Bg[v] & S) : 0;
            dg[v] = d; if (d < mn) mn = d; if (d > mx) mx = d; if (v < nb && d < bmn) bmn = d; }
        if (S && mx - mn > 3) continue;
        if (bmn == 99) bmn = 0;
        if (TS_N == cap) { cap *= 2; TS_S = realloc(TS_S, cap * 4); TS_M = realloc(TS_M, cap * 16); TS_mn = realloc(TS_mn, cap); }
        TS_S[TS_N] = S; TS_mn[TS_N] = (uint8_t)bmn; memset(TS_M[TS_N], 0, 16);
        for (uint32_t m = S & ((1u << nb) - 1); m; m &= m - 1) { int v = __builtin_ctz(m); TS_M[TS_N][dg[v] - bmn] |= 1u << v; }
        TS_N++;
    }
    free(TS_DOK); TS_DOK = malloc(sizeof(uint32_t) * (TS_N ? TS_N : 1));
    for (long q = 0; q < TS_N; q++) { uint32_t S = TS_S[q]; int k = __builtin_popcount(S) + 3, hu = (S >> nb) & 1; uint32_t ok = 0;
        for (int d = 0; d < 32; d++) if ((k >= MINREG && k <= KMAXREG) || (k == OMEGA && d == k - 1) || (k == ALPHA && d == 0)) ok |= 1u << d;
        if (hu) ok &= 1u << 3;
        TS_DOK[q] = ok; }
    free(TS_DOKB); { long pad = 64L * ((TS_N + 63) / 64 ? (TS_N + 63) / 64 : 1); TS_DOKB = malloc(pad); memset(TS_DOKB, 0xFE, pad); }
    for (long q = 0; q < TS_N; q++) { uint32_t ok = TS_DOK[q];
        TS_DOKB[q] = ok == 0xFFFFFFFFu ? 0xFF : ok == 0 ? 0xFE : (ok & (ok - 1)) == 0 ? (uint8_t)__builtin_ctz(ok) : 0xFD; }
    free(TS_X); TS_X = malloc(sizeof(*TS_X) * (TS_N ? TS_N : 1));
    for (long q = 0; q < TS_N; q++) { const uint32_t *D = TS_M[q]; TS_X[q][0] = D[1] | D[3]; TS_X[q][1] = D[2] | D[3];
        TS_X[q][2] = TS_S[q] & ((1u << nb) - 1); TS_X[q][3] = (uint32_t)TS_mn[q] | ((TS_S[q] >> nb) & 1) << 8; }
    TS_QW = (int)((TS_N + 63) / 64);
    TS_VEC = (long)nm * (64L * TS_QW + 8 * TS_QW) <= TS_VEC_MAX;
    if (TS_VEC) { TS_DR = calloc(nm ? nm : 1, sizeof(uint8_t *)); TS_RLM = calloc(nm ? nm : 1, sizeof(uint64_t *)); }
}
static const int *tri_rowlist(int r, int *n) {
    if (!TS_RL[r]) { uint32_t m = mk[r], ub = 1u << nb; int *L = malloc(sizeof(int) * (TS_N ? TS_N : 1)), c = 0;
        uint8_t *DV = 0; uint64_t *MV = 0;      /* the vector arrays, filled in the same pass (2026-10-27) */
        /* DV padded to whole 64-byte blocks: tri_fill reads 64 bytes per list word (2026-10-28; was TS_N + 16, a read
         * past the end when TS_N % 64 is 1..47 -- the stray bytes were masked off by the list bits, so verdicts were
         * right, but the read could cross a page and segfault: plan B stage 2) */
        if (TS_VEC) { long pad = 64L * (TS_QW ? TS_QW : 1); DV = malloc(pad); MV = calloc(TS_QW ? TS_QW : 1, 8); memset(DV + TS_N, 0, pad - TS_N); }
        for (long q = 0; q < TS_N; q++) { uint32_t S = TS_S[q], SB = S & ~ub; int lo = 99, hi = -1;
            if (DV) DV[q] = (uint8_t)(__builtin_popcount(m & SB) + ((S >> nb) & 1));
            for (int x = 0; x < 4; x++) { uint32_t D = TS_M[q][x]; if (!D) continue; int b = TS_mn[q] + x;
                if (D & ~m) { if (b < lo) lo = b; if (b > hi) hi = b; } if (D & m) { if (b + 1 < lo) lo = b + 1; if (b + 1 > hi) hi = b + 1; } }
            if (SB && hi - lo > 2) continue; if ((S & ub) && SB && (lo < 1 || hi > 3)) continue; L[c++] = (int)q;
            if (MV) MV[q >> 6] |= 1ULL << (q & 63); }
        TS_RL[r] = realloc(L, sizeof(int) * (c ? c : 1)); TS_RLn[r] = c;
        if (TS_VEC) { TS_DR[r] = DV; TS_RLM[r] = MV; } }
    *n = TS_RLn[r]; return TS_RL[r];
}
/* one candidate set q for the key (rj, rk, ejk, eaj, eak), d its required degree: OR its third rows into bad */
static inline __attribute__((always_inline)) void tri_fill_q(uint64_t *bad, long q, int d, uint32_t mj, uint32_t mq, int eaj, int eak) {
    uint32_t ub = 1u << nb, S = TS_S[q], SB = S & ~ub; int hu = (S >> nb) & 1, k = __builtin_popcount(S) + 3, W = CW;
    if (!((k >= MINREG && k <= KMAXREG) || (k == OMEGA && d == k - 1) || (k == ALPHA && d == 0))) return;
    if (hu && d != 3) return;
    /* every B vertex of S needs final degree d - 1 (then the third row must contain it: req) or d. Its degree before the
     * third row is mn + x + t (x its degree class in S, t = how many of the two rows contain it), so with V(y) = the
     * vertices with x + t = y: V(d - 1 - mn) | V(d - mn) must be all of SB, and req = V(d - 1 - mn) (2026-10-27; was a
     * loop over (x, t) with branches -- the same test) */
    uint32_t T[3] = { SB & ~(mj | mq), SB & (mj ^ mq), SB & mj & mq }; int mn = TS_mn[q]; const uint32_t *D = TS_M[q];
    int y1 = d - 1 - mn; uint32_t req = 0, keep = 0;
    for (int x = 0; x < 4; x++) { int t1 = y1 - x, t2 = t1 + 1;
        if (t1 >= 0 && t1 <= 2) req |= D[x] & T[t1];
        if (t2 >= 0 && t2 <= 2) keep |= D[x] & T[t2]; }
    if ((req | keep) != SB) return;
    if (__builtin_popcount(req) + hu + eaj + eak != d) return;
    uint64_t rows[MAXW_TRI]; for (int w = 0; w < W; w++) rows[w] = ~0ULL;
    for (uint32_t m = SB; m; m &= m - 1) { int v = __builtin_ctz(m);
        if (req >> v & 1) for (int w = 0; w < W; w++) rows[w] &= RB[(long)v * CW + w]; else for (int w = 0; w < W; w++) rows[w] &= ~RB[(long)v * CW + w]; }
    for (int w = 0; w < W; w++) bad[w] |= rows[w];
}
static void tri_fill_scalar(uint64_t *bad, int rj, int rk, int ejk, int eaj, int eak) {
    uint32_t mj = mk[rj], mq = mk[rk], ub = 1u << nb;
    for (int w = 0; w < CW; w++) bad[w] = 0;
    int nlj, nlk; const int *lj = tri_rowlist(rj, &nlj), *lk = tri_rowlist(rk, &nlk); const int *ql = nlj <= nlk ? lj : lk; long nq = nlj <= nlk ? nlj : nlk;
    for (long qi = 0; qi < nq; qi++) { long q = ql[qi];
        uint32_t S = TS_S[q], SB = S & ~ub; int hu = (S >> nb) & 1;
        int d = __builtin_popcount(mj & SB) + hu + ejk + eaj;
        if (d != __builtin_popcount(mq & SB) + hu + ejk + eak) continue;
        tri_fill_q(bad, q, d, mj, mq, eaj, eak);
    }
}
#if defined(__AVX2__)
#include <immintrin.h>
#elif defined(__SSE2__)
#include <emmintrin.h>
#endif
static void tri_fill(uint64_t *bad, int rj, int rk, int ejk, int eaj, int eak) {
    int nlj, nlk; tri_rowlist(rj, &nlj); tri_rowlist(rk, &nlk);
    if (!TS_VEC) { tri_fill_scalar(bad, rj, rk, ejk, eaj, eak); return; }
    uint32_t mj = mk[rj], mq = mk[rk]; const uint8_t *Dj = TS_DR[rj], *Dk = TS_DR[rk]; const uint64_t *Mj = TS_RLM[rj], *Mk = TS_RLM[rk];
    int delta = eak - eaj;                 /* in both lists, and Dj[q] + eaj == Dk[q] + eak */
    for (int w = 0; w < CW; w++) bad[w] = 0;
    for (int qw = 0; qw < TS_QW; qw++) { uint64_t c = Mj[qw] & Mk[qw]; if (!c) continue;
        uint64_t eq = 0; long base = (long)qw * 64;
        /* (2026-11-20) with the degree check: TS_DOKB any, other (checked below) or equal to d = Dj + ejk + eaj */
#if defined(__AVX2__)
        __m256i dv = _mm256_set1_epi8((char)delta);   /* 2026-11-06 prototype: 32 bytes per compare */
        __m256i ov = _mm256_set1_epi8((char)(ejk + eaj)), ff = _mm256_set1_epi8((char)0xFF), fd = _mm256_set1_epi8((char)0xFD);
        for (int b = 0; b < 64; b += 32) {
            __m256i a = _mm256_loadu_si256((const __m256i *)(Dj + base + b)), k2 = _mm256_loadu_si256((const __m256i *)(Dk + base + b));
            __m256i ob = _mm256_loadu_si256((const __m256i *)(TS_DOKB + base + b));
            __m256i m = _mm256_and_si256(_mm256_cmpeq_epi8(_mm256_sub_epi8(a, k2), dv),
                _mm256_or_si256(_mm256_or_si256(_mm256_cmpeq_epi8(ob, ff), _mm256_cmpeq_epi8(ob, fd)), _mm256_cmpeq_epi8(ob, _mm256_add_epi8(a, ov))));
            eq |= (uint64_t)(uint32_t)_mm256_movemask_epi8(m) << b; }
#elif defined(__SSE2__)
        __m128i dv = _mm_set1_epi8((char)delta);
        __m128i ov = _mm_set1_epi8((char)(ejk + eaj)), ff = _mm_set1_epi8((char)0xFF), fd = _mm_set1_epi8((char)0xFD);
        for (int b = 0; b < 64; b += 16) {
            __m128i a = _mm_loadu_si128((const __m128i *)(Dj + base + b)), k2 = _mm_loadu_si128((const __m128i *)(Dk + base + b));
            __m128i ob = _mm_loadu_si128((const __m128i *)(TS_DOKB + base + b));
            __m128i m = _mm_and_si128(_mm_cmpeq_epi8(_mm_sub_epi8(a, k2), dv),
                _mm_or_si128(_mm_or_si128(_mm_cmpeq_epi8(ob, ff), _mm_cmpeq_epi8(ob, fd)), _mm_cmpeq_epi8(ob, _mm_add_epi8(a, ov))));
            eq |= (uint64_t)(uint16_t)_mm_movemask_epi8(m) << b; }
#else
        for (int b = 0; b < 64; b++) { int ob = TS_DOKB[base + b];
            eq |= (uint64_t)((int)Dj[base + b] - (int)Dk[base + b] == delta && (ob == 0xFF || ob == 0xFD || ob == Dj[base + b] + ejk + eaj)) << b; }
#endif
        for (c &= eq; c; c &= c - 1) { long q = base + __builtin_ctzll(c); int d = Dj[q] + ejk + eaj;
            if (d >= 32 || (TS_DOKB[q] == 0xFD && !(TS_DOK[q] >> d & 1))) continue;
            /* branch-free form of tri_fill_q's test (its first two lines are TS_DOK): s = x + t per B vertex of S_q by
             * bit-plane adders (x its class, t = how many of rows j, k contain it); all s in {y, y + 1}, y = d - 1 - mn,
             * and req = {s == y} with |req| + hu + eaj + eak == d (2026-11-20; tri_fill_q's loop over classes branched) */
            const uint32_t *X = TS_X[q]; uint32_t sb = X[2], t0 = (mj ^ mq) & sb, t1 = mj & mq & sb;
            uint32_t s0 = X[0] ^ t0, c0 = X[0] & t0, s1 = X[1] ^ t1 ^ c0, s2 = (X[1] & t1) | (c0 & (X[1] ^ t1));
            int hu = (int)(X[3] >> 8); uint32_t ny = (uint32_t)(d - 1 - (int)(X[3] & 255)), ny1 = ny + 1;
            uint32_t ey = ((ny < 8) ? sb : 0) & ~((s0 ^ -(ny & 1)) | (s1 ^ -(ny >> 1 & 1)) | (s2 ^ -(ny >> 2 & 1)));
            uint32_t ey1 = ((ny1 < 8) ? sb : 0) & ~((s0 ^ -(ny1 & 1)) | (s1 ^ -(ny1 >> 1 & 1)) | (s2 ^ -(ny1 >> 2 & 1)));
            if ((ey | ey1) != sb || __builtin_popcount(ey) + hu + eaj + eak != d) continue;
            uint64_t rows[MAXW_TRI]; int W = CW; for (int w = 0; w < W; w++) rows[w] = ~0ULL;
            for (uint32_t m = sb; m; m &= m - 1) { int v = __builtin_ctz(m); const uint64_t *rb = RB + (long)v * CW;
                if (ey >> v & 1) for (int w = 0; w < W; w++) rows[w] &= rb[w]; else for (int w = 0; w < W; w++) rows[w] &= ~rb[w]; }
            for (int w = 0; w < W; w++) bad[w] |= rows[w]; }
    }
#ifdef TRI_CHECK
    { uint64_t chk[MAXW_TRI]; tri_fill_scalar(chk, rj, rk, ejk, eaj, eak);
      for (int w = 0; w < CW; w++) if (chk[w] != bad[w]) { fprintf(stderr, "TRI_CHECK: vector fill differs (rows %d %d, bits %d%d%d)\n", rj, rk, ejk, eaj, eak); exit(5); } }
#endif
}
static KC_TLS uint64_t *TF_BITS; static KC_TLS long TF_CAP; static KC_TLS uint64_t *PBS;
/* the memo arrays on 2 MB pages where the kernel allows (2026-11-20, madvise hint: fewer TLB misses on the random lookups,
 * ~1.5% on q03 seeds); freed with free() as before. NO_HUGE_MEMO builds use calloc / malloc. */
#include <sys/mman.h>
static void *hp_alloc(size_t n, int zero) {
#if !defined(NO_HUGE_MEMO) && defined(MADV_HUGEPAGE)
    size_t al = 2UL << 20, sz = (n + al - 1) / al * al; void *p = aligned_alloc(al, sz);
    if (p) { madvise(p, sz, MADV_HUGEPAGE); if (zero) memset(p, 0, sz); return p; }
#endif
    return zero ? calloc(1, n) : malloc(n);
}
/* caught-bitset of the key (j, k, ejk, eaj, eak), j < k: filled on first use. The memo is a cache: when the probe window
 * is full the home slot is overwritten (2026-10-22; before, a full table skipped the check -- sound but weaker and
 * labelling-dependent, JOURNAL 2026-10-19), so every answer is exact and the test does not depend on the row order. No
 * slot ever becomes empty, so lookups of the other keys are unaffected; an evicted key is just recomputed. */
#ifndef TRI_PROBES
#define TRI_PROBES 64
#endif
static KC_TLS long tri_evict;
static const uint64_t *tri_key(int j, int k, int ejk, int eaj, int eak) {
    uint64_t key = ((((uint64_t)j * nm + k) * 2 + ejk) * 2 + eaj) * 2 + eak;
    /* -DTRI_GROUP (2026-11-20): the 8 bit-variants of the pair (j, k) in 8 adjacent slots (home = hash(j, k) * 8 + variant,
     * probes step 8 so each variant keeps its lane): tri_restrict's lookups of one pair touch neighbouring memory. q03
     * seeds (rangekid10): -10%, with 8% more fills from the lanes; pool_filter on the vecfill fixtures: +57%, so not the
     * default. Exact either way: only where an answer is stored changes. */
#ifdef TRI_GROUP
    uint64_t h = (((((uint64_t)j * nm + k) * 0x9E3779B97F4A7C15ULL) >> (64 - TRI_BITS + 3)) << 3) | (key & 7);
    for (int probe = 0; probe < TRI_PROBES; probe++) { uint64_t s2 = (h + 8 * (uint64_t)probe) & ((1UL << TRI_BITS) - 1);
#else   /* one hash per key, probes step 1 */
    uint64_t h = (key * 0x9E3779B97F4A7C15ULL) >> (64 - TRI_BITS);
    for (int probe = 0; probe < TRI_PROBES; probe++) { uint64_t s2 = (h + probe) & ((1UL << TRI_BITS) - 1);
#endif
        if (TRI_SL[s2].gen != TRI_GEN) { TRI_SL[s2].gen = TRI_GEN; TRI_SL[s2].key = key; tri_fill(TF_BITS + s2 * CW, j, k, ejk, eaj, eak); tri_bad++; tri_fills_n++; return TF_BITS + s2 * CW; }
        if (TRI_SL[s2].key == key) { tri_hits++; return TF_BITS + s2 * CW; } }
    TRI_SL[h].key = key; tri_fill(TF_BITS + h * CW, j, k, ejk, eaj, eak); tri_bad++; tri_fills_n++; tri_evict++;   /* evict the home slot */
    return TF_BITS + h * CW;
}
/* --triple-prop: after picking row i with row j already chosen, E &= T_ij = rows l with some pair-allowed (e_ij, e_il,
 * e_jl) and no forbidden set through all three (chatgpt_ideas28 2.2) */
static KC_TLS int TRIPROP = 0;
/* --a-degrees (2026-10-17, chatgpt_ideas30 (c) / ideas28 1.4): the A vertex of a chosen row M has degree 1 + |M| + deg_A in
 * the window too, so deg_A in [l, u] = [max(0, LO - 1 - |M|), min(T - 1, HI - 1 - |M|)]. Against the rows chosen so far,
 * the pair bits give forced (only adjacency allowed) and possible (adjacency allowed) edges; a pick is rejected when some
 * chosen row has more forced edges than u, or fewer possible ones plus the picks still to come than l; a complete multiset
 * also needs T + S + 2 e_min <= T HI and T + S + 2 e_max >= T LO (S = sum of row sizes). Sound: the actual graph on A has
 * each pair at one allowed bit. Needs the pair bits (wc_pairbad); without them every bit counts as allowed. */
static KC_TLS int DEGA = 0, DG_ROW[64], DG_F[64], DG_P[64], DG_N = 0, DG_EF = 0, DG_EP = 0;
/* --pos-degrees (POSDEG, 2026-12-01, R(4,6) pilot): the positions form the neighbourhood A of u, an (s-1, t)-graph of the
 * family, so each A vertex x has N_A(x) an (s-2, t)-graph and A - N[x] an (s-1, t-1)-graph: deg_A(x) in
 * [PD_LO, PD_HI] = [max(0, T - N(s-1, t-1)), min(T - 1, N(s-2, t) - 1)], N from thr() (the family's value where its
 * table has it, else the classical R(s, t) >= the family's N, so the interval only widens: sound). Set per window in
 * wc_bounds (without POSDEG: [0, T - 1], i.e. no change); used by dg_ok (--a-degrees), the size totals
 * (2 e(A) in [T PD_LO, T PD_HI]) and wc_window's row-size cut (|M| in [LO - 1 - PD_HI, HI - 1 - PD_LO]). */
static KC_TLS int POSDEG = 0, PD_LO = 0, PD_HI = 1 << 20; static KC_TLS long pd_rows_cut = 0, pd_windows = 0;
static inline int dg_bits(int a, int b) { int lo = a < b ? a : b, hi = a < b ? b : a; return (PB || wc_planes) ? pb_get(lo, hi) : 3; }
/* can the A vertex of a row of size sz, with lo forced and at most hi possible A-edges, end with an allowed degree? */
static inline int dg_ok(int sz, int lo, int hi) {
    if (hi > wc_T - 1) hi = wc_T - 1;
    if (hi > PD_HI) hi = PD_HI; if (lo < PD_LO) lo = PD_LO;   /* --pos-degrees (no-op without it: [0, T - 1]) */
    if (!wc_DSET) { int l = wc_LO - 1 - sz, u = wc_HI - 1 - sz; if (l < 0) l = 0; if (u > wc_T - 1) u = wc_T - 1;
        return l <= u && lo <= u && hi >= l && lo <= hi; }   /* lo <= hi: always so before the PD clamp */
    if (lo > hi) return 0;
    uint64_t am = wc_DSET >> (1 + sz), rg = (hi >= 63 ? ~0ULL : (2ULL << hi) - 1) & ~((1ULL << lo) - 1);   /* bits lo..hi */
    return (am & rg) != 0;
}
static int dg_push(int i, int left_after) {   /* add row i; 0 = reject (state unchanged) */
    int sz = __builtin_popcount(mk[i]);
    int f = 0, pp = 0, fx[64], px[64];
    for (int q = 0; q < DG_N; q++) { int b = dg_bits(DG_ROW[q], i); fx[q] = (b == 2); px[q] = (b >> 1) & 1; f += fx[q]; pp += px[q]; }
    if (!dg_ok(sz, f, pp + left_after)) return 0;
    for (int q = 0; q < DG_N; q++)
        if (!dg_ok(__builtin_popcount(mk[DG_ROW[q]]), DG_F[q] + fx[q], DG_P[q] + px[q] + left_after)) return 0;
    for (int q = 0; q < DG_N; q++) { DG_F[q] += fx[q]; DG_P[q] += px[q]; }
    DG_ROW[DG_N] = i; DG_F[DG_N] = f; DG_P[DG_N] = pp; DG_N++; DG_EF += f; DG_EP += pp;
    return 1;
}
static void dg_pop(void) {
    DG_N--; int i = DG_ROW[DG_N]; DG_EF -= DG_F[DG_N]; DG_EP -= DG_P[DG_N];
    for (int q = 0; q < DG_N; q++) { int b = dg_bits(DG_ROW[q], i); DG_F[q] -= (b == 2); DG_P[q] -= (b >> 1) & 1; }
}
/* --a-degrees-future (2026-11-19, Gemini improvements1 #2, as an option to measure): after a pick, the la remaining picks are
 * rows of the candidate set E (search2 only ever picks from it), so for each chosen row r: if no row of E may be A-adjacent to r
 * (E & PBS[r, 1] empty) r gains no more A-edges; if no row of E may be non-adjacent (E & PBS[r, 0] empty) every remaining pick
 * is forced adjacent. dg_push assumes la possible and 0 forced for every r; this is the same test with those two refined.
 * Sound for the same reason as dg_push; needs PBS (the triple tables). */
static KC_TLS int DGE = 0; static KC_TLS long dge_pruned = 0;
static int dg_future(const uint64_t *E, int la) {
    for (int q = 0; q < DG_N; q++) { int r = DG_ROW[q]; const uint64_t *p0 = PBS + (long)r * 2 * CW, *p1 = p0 + CW; int c0 = 0, c1 = 0;
        for (int w = 0; w < CW; w++) { c0 |= (E[w] & p0[w]) != 0; c1 |= (E[w] & p1[w]) != 0; }
        if (!dg_ok(__builtin_popcount(mk[r]), DG_F[q] + (c0 ? 0 : la), DG_P[q] + (c1 ? la : 0))) return 0; }
    return 1;
}
static KC_TLS int QUADW;   /* (declared again with its initialiser below) */
static void tri_restrict(uint64_t *E, int i, int j) {
    int a = i < j ? i : j, b = i < j ? j : i; int Eab = pb_get(a, b);
    uint64_t T[MAXW_TRI]; for (int w = 0; w < CW; w++) T[w] = 0;
    for (int e = 0; e < 2; e++) { if (!(Eab >> e & 1)) continue;
        for (int pa = 0; pa < 2; pa++) for (int pb = 0; pb < 2; pb++) {
            const uint64_t *Sa = PBS + ((long)a * 2 + pa) * CW, *Sb = PBS + ((long)b * 2 + pb) * CW;
            /* 2026-11-06 prototype: only E & T matters, so a choice allowing no row of E needs no triple lookup. Not with
             * --quad-window: there the quad check needs these triple tables soon anyway, and skipping was 5% slower */
            if (!QUADW) { uint64_t any = 0; for (int w = 0; w < CW; w++) any |= E[w] & Sa[w] & Sb[w]; if (!any) continue; }
            const uint64_t *C = tri_key(a, b, e, pa, pb);
            for (int w = 0; w < CW; w++) T[w] |= Sa[w] & Sb[w] & ~C[w]; } }
    for (int w = 0; w < CW; w++) E[w] &= T[w];
}
static int triple_ok(int i, int j, int k) {
    /* (i is the newly picked row; j, k chosen earlier) */
    tri_tests++;
    if (j > k) { int t = j; j = k; k = t; }
    int ejk_ok = pb_get(j, k), eij_ok = pb_get(i < j ? i : j, i < j ? j : i), eik_ok = pb_get(i < k ? i : k, i < k ? k : i);
    for (int ejk = 0; ejk < 2; ejk++) { if (!(ejk_ok >> ejk & 1)) continue;
        for (int eij = 0; eij < 2; eij++) { if (!(eij_ok >> eij & 1)) continue;
            for (int eik = 0; eik < 2; eik++) { if (!(eik_ok >> eik & 1)) continue;
                const uint64_t *C = tri_key(j, k, ejk, eij, eik);
                if (!(C[i / 64] >> (i % 64) & 1)) return 1;                     /* some adjacency choice is clean */
            } } }
    return 0;
}
/* --quad-window and --struct-test (2026-10-22, with the user). Need the triple tables (TRIW, wc_tri_on); off otherwise
 * (sound: no pruning). An "m-set" is m chosen rows (positions; a row may repeat) whose A vertices a_1..a_m get the
 * C(m, 2) adjacency bits of an assignment. A forbidden set through all of a_1..a_m is S + {a_1..a_m} with S a subset of
 * B + u: regular of a forbidden size (MINREG..KMAXREG), an OMEGA-clique or an ALPHA-independent set. qs_scan lists, for
 * the m rows, every S that could be one and the A-degree vector it needs (each a_x needs exactly need_x neighbours among
 * the other m - 1); an assignment is bad for S iff its degree vector equals that need. Sets through fewer than m of the
 * a's are the pair table's and the triple tables' business.
 * --quad-window: every 4 chosen rows must have an assignment allowed by the pair table, clean on all 4 triples (triple
 * tables, those bits) and on all sets through the four -- checked at each pick against every chosen triple, memoised.
 * --struct-test: A (order T, no K_(OMEGA-1) -- with u it would be a K_OMEGA --, no I_ALPHA, clean) contains a K_s or an
 * I_t whenever T >= thr(s, t), the smallest order with no clean graph without both (T_ge / T_eq values, else Ramsey
 * numbers); with s = OMEGA - 1 or t = ALPHA the impossible side drops out. A complete multiset is rejected unless every
 * such requirement is met by a realisable s-clique (all bits 1) or t-independent set (all bits 0) among its rows. */
static KC_TLS int QUADW = 0, STRUCTT = 0; static KC_TLS long quad_tests, quad_hits, quad_bad, struct_tests, struct_rej;
#define QS_MAXM 5
static KC_TLS uint32_t *QS_S[QS_MAXM + 1]; static KC_TLS uint32_t (*QS_M[QS_MAXM + 1])[QS_MAXM + 1];
static KC_TLS uint8_t *QS_mn[QS_MAXM + 1]; static KC_TLS long QS_N[QS_MAXM + 1]; static KC_TLS int QS_ready[QS_MAXM + 1];
static KC_TLS uint32_t *QSX[QS_MAXM + 1][QS_MAXM + 1]; static KC_TLS uint16_t *QSB[QS_MAXM + 1];   /* 2026-11-06 prototype: degree-class planes, first-pass codes */
static void qs_free(void) { for (int m = 0; m <= QS_MAXM; m++) { free(QS_S[m]); free(QS_M[m]); free(QS_mn[m]); QS_S[m] = 0; QS_M[m] = 0; QS_mn[m] = 0; QS_N[m] = 0; QS_ready[m] = 0;
    for (int x = 0; x <= QS_MAXM; x++) { free(QSX[m][x]); QSX[m][x] = 0; } free(QSB[m]); QSB[m] = 0; } }
static void qs_prep(int m) {     /* subsets S of B + u that can be in a forbidden set through m A vertices */
    int n0 = nb + 1; long cap = 1024; QS_S[m] = malloc(cap * 4); QS_M[m] = malloc(cap * sizeof *QS_M[m]); QS_mn[m] = malloc(cap); QS_N[m] = 0;
    for (uint32_t S = 0; S < (1u << n0); S++) {
        int k = __builtin_popcount(S) + m;
        if (!((k >= MINREG && k <= KMAXREG) || k == OMEGA || k == ALPHA)) continue;
        int dg[32] = {0}, mn = 99, mx = 0, bmn = 99;
        for (uint32_t w = S; w; w &= w - 1) { int v = __builtin_ctz(w), d = v < nb ? __builtin_popcount(Bg[v] & S) : 0;
            dg[v] = d; if (d < mn) mn = d; if (d > mx) mx = d; if (v < nb && d < bmn) bmn = d; }
        if (S && mx - mn > m) continue;                   /* final degrees = dg + (0..m) must all be equal */
        if (bmn == 99) bmn = 0;
        if (QS_N[m] == cap) { cap *= 2; QS_S[m] = realloc(QS_S[m], cap * 4); QS_M[m] = realloc(QS_M[m], cap * sizeof *QS_M[m]); QS_mn[m] = realloc(QS_mn[m], cap); }
        QS_S[m][QS_N[m]] = S; QS_mn[m][QS_N[m]] = (uint8_t)bmn; memset(QS_M[m][QS_N[m]], 0, sizeof *QS_M[m]);
        for (uint32_t w = S & ((1u << nb) - 1); w; w &= w - 1) { int v = __builtin_ctz(w); QS_M[m][QS_N[m]][dg[v] - bmn] |= 1u << v; }
        QS_N[m]++;
    }
    /* 2026-11-06 prototype, for qs_scan's first pass: each set's degree class x (0..m) as three bit-planes over its B
     * vertices (QSX[m][k][q] = the vertices whose class has bit k), QSX[m][3][q] = its B vertices */
    for (int x = 0; x <= QS_MAXM; x++) { free(QSX[m][x]); QSX[m][x] = 0; }
    for (int k = 0; k < 4; k++) QSX[m][k] = calloc(QS_N[m] + 8, 4);
    free(QSB[m]); QSB[m] = malloc(2 * (QS_N[m] + 8));
    for (long q = 0; q < QS_N[m]; q++) for (int x = 0; x <= m; x++) { uint32_t D = QS_M[m][q][x];
        for (int k = 0; k < 3; k++) if (x >> k & 1) QSX[m][k][q] |= D;
        QSX[m][3][q] |= D; }
    QS_ready[m] = 1;
}
/* calls fn(need[], ctx) for every S that is a forbidden set through the m rows' A vertices for some assignment; need[x]
 * = the degree a_x must have among the m A vertices (0..m-1). Returns early (1) if fn returns 1. */
static int qs_scan(int m, const int *r, int (*fn)(const int *, void *), void *ctx) {
    if (!QS_ready[m]) qs_prep(m);
    uint32_t ub = 1u << nb, cnt[QS_MAXM + 1];        /* cnt[c] = B vertices in exactly c of the m rows */
    { uint32_t lv[QS_MAXM + 2] = {0}; lv[0] = (1u << nb) - 1;
      for (int x = 0; x < m; x++) { uint32_t row = mk[r[x]];
          for (int c = x + 1; c >= 1; c--) { uint32_t mv = lv[c - 1] & row; lv[c] |= mv; lv[c - 1] &= ~mv; } }
      for (int c = 0; c <= QS_MAXM; c++) cnt[c] = c <= m ? lv[c] : 0; }
    /* 2026-11-06 prototype, first pass (vectorises): bits[q] = the values x + c over the B vertices of S_q (x its degree
     * class in S_q, c the rows containing it); the final degrees mn + x + c must all be equal, so two or more bits = no
     * forbidden set. The same test as the old nested loop, which took d from the first non-empty (x, c). */
    /* bit-sliced version (2026-11-06): with c's binary planes C0..C2 over the B vertices, x + c for all vertices of S_q at
     * once by full adders (planes s0..s3); S_q passes iff every plane is uniform over its B vertices, and the uniform
     * value is x + c. QSB[q] = that value, 0xFFFF if not uniform, 0xFFFE if S_q has no B vertex */
    { uint32_t C0 = 0, C1 = 0, C2 = 0;
      for (int c = 1; c <= m; c++) { if (c & 1) C0 |= cnt[c]; if (c & 2) C1 |= cnt[c]; if (c & 4) C2 |= cnt[c]; }
      const uint32_t *X0 = QSX[m][0], *X1 = QSX[m][1], *X2 = QSX[m][2], *XB = QSX[m][3]; uint16_t *Bq = QSB[m]; long N = QS_N[m];
      for (long q = 0; q < N; q++) {
          uint32_t sb = XB[q], x0 = X0[q], x1 = X1[q], x2 = X2[q], c0 = C0 & sb, c1 = C1 & sb, c2 = C2 & sb;
          uint32_t s0 = x0 ^ c0, k0 = x0 & c0;
          uint32_t t1 = x1 ^ c1, s1 = t1 ^ k0, k1 = (x1 & c1) | (k0 & t1);
          uint32_t t2 = x2 ^ c2, s2 = t2 ^ k1, k2 = (x2 & c2) | (k1 & t2), s3 = k2;
          int uni = (s0 == 0 || s0 == sb) & (s1 == 0 || s1 == sb) & (s2 == 0 || s2 == sb) & (s3 == 0 || s3 == sb);
          int val = (s0 == sb) | (s1 == sb) << 1 | (s2 == sb) << 2 | (s3 == sb) << 3;
          Bq[q] = (uint16_t)(sb == 0 ? 0xFFFE : uni ? val : 0xFFFF); } }   /* (a compacted list of the passing sets was slower: no vectorising) */
    for (long q = 0; q < QS_N[m]; q++) {
        unsigned code = QSB[m][q]; if (code == 0xFFFF) continue;
        uint32_t S = QS_S[m][q], SB = S & ~ub; int hu = (S >> nb) & 1, k = __builtin_popcount(S) + m, mn = QS_mn[m][q];
        int d = code == 0xFFFE ? -1 : mn + (int)code, ok = 1;
        if (hu) { if (d < 0) d = m; else if (d != m) continue; }          /* u is adjacent to the m A vertices only */
        int need[QS_MAXM];
        if (d < 0) {                                       /* S empty: the m A vertices alone, any degree */
            for (int dd = 0; dd < m; dd++) {
                if (!((k >= MINREG && k <= KMAXREG) || (k == OMEGA && dd == k - 1) || (k == ALPHA && dd == 0))) continue;
                for (int x = 0; x < m; x++) need[x] = dd;
                if (fn(need, ctx)) return 1; }
            continue;
        }
        if (!((k >= MINREG && k <= KMAXREG) || (k == OMEGA && d == k - 1) || (k == ALPHA && d == 0))) continue;
        for (int x = 0; x < m && ok; x++) { need[x] = d - __builtin_popcount(mk[r[x]] & SB) - hu; if (need[x] < 0 || need[x] > m - 1) ok = 0; }
        if (ok && fn(need, ctx)) return 1;
    }
    return 0;
}
static const int QP[6][2] = { {0, 1}, {0, 2}, {0, 3}, {1, 2}, {1, 3}, {2, 3} };   /* pair order of a 4-set assignment */
static KC_TLS uint64_t QDEG[256];                     /* QDEG[need code] = assignments with that degree vector */
static KC_TLS int qdeg_ready;
static void qdeg_prep(void) {
    memset(QDEG, 0, sizeof QDEG);
    for (int a = 0; a < 64; a++) { int dg[4] = {0};
        for (int p = 0; p < 6; p++) if (a >> p & 1) { dg[QP[p][0]]++; dg[QP[p][1]]++; }
        QDEG[dg[0] | dg[1] << 2 | dg[2] << 4 | dg[3] << 6] |= 1ULL << a; }
    qdeg_ready = 1;
}
static int qs_cb4(const int *need, void *ctx) { *(uint64_t *)ctx |= QDEG[need[0] | need[1] << 2 | need[2] << 4 | need[3] << 6]; return 0; }
/* 2026-11-06 prototype: ctx = {bad, allowed}; stop the scan once every allowed assignment is caught (the answer is then
 * "not realisable" whatever the remaining sets catch) */
static int qs_cb4_stop(const int *need, void *ctx) { uint64_t *c = (uint64_t *)ctx; c[0] |= QDEG[need[0] | need[1] << 2 | need[2] << 4 | need[3] << 6]; return (c[1] & ~c[0]) == 0; }
static inline int pbits(int i, int j) { int lo = i < j ? i : j, hi = i < j ? j : i; return pb_get(lo, hi); }
/* triple (positions x, y, z of r) clean for bits exy, exz, eyz: some forbidden set through all three? (tri tables) */
static int tri_bad3(const int *r, int x, int y, int z, int exy, int exz, int eyz) {
    int j = r[y], k = r[z], ejk = eyz, eaj = exy, eak = exz;      /* third row r[x]; tri_key wants j <= k */
    if (j > k) { int tt = j; j = k; k = tt; tt = eaj; eaj = eak; eak = tt; }
    const uint64_t *C = tri_key(j, k, ejk, eaj, eak);
    return (C[r[x] / 64] >> (r[x] % 64)) & 1;
}
/* the assignments of a 4-set that pass the pair table and all four triples. 2026-11-06 prototype: as masks over the 64
 * assignments -- QA_PB[p][b] = assignments with pair p at bit b, QA_TB[z][c] = assignments whose triple without position
 * z has bits c = (exy, exz, eyz); each pair looked up once, each triple combination only while some assignment still
 * needs it. The same set as the loop over assignments (kept as quad_allowed_loop for the QUAD_CHECK build). */
static KC_TLS uint64_t QA_PB[6][2], QA_TB[4][8]; static KC_TLS int qa_ready;
static void qa_prep(void) {
    memset(QA_PB, 0, sizeof QA_PB); memset(QA_TB, 0, sizeof QA_TB);
    for (int a = 0; a < 64; a++) { int e[4][4];
        for (int p = 0; p < 6; p++) { int x = QP[p][0], y = QP[p][1], b = a >> p & 1; e[x][y] = e[y][x] = b; QA_PB[p][b] |= 1ULL << a; }
        for (int z = 0; z < 4; z++) { int t3[3], c = 0; for (int x = 0; x < 4; x++) if (x != z) t3[c++] = x;
            QA_TB[z][e[t3[0]][t3[1]] | e[t3[0]][t3[2]] << 1 | e[t3[1]][t3[2]] << 2] |= 1ULL << a; } }
    qa_ready = 1;
}
static uint64_t quad_allowed(const int *r) {
    if (!qa_ready) qa_prep();
    uint64_t ok = ~0ULL;
    for (int p = 0; p < 6 && ok; p++) { int b = pbits(r[QP[p][0]], r[QP[p][1]]);
        ok &= ((b & 1) ? QA_PB[p][0] : 0) | ((b & 2) ? QA_PB[p][1] : 0); }
    for (int z = 0; z < 4 && ok; z++) { int t3[3], c = 0; for (int x = 0; x < 4; x++) if (x != z) t3[c++] = x;
        for (int cb = 0; cb < 8 && ok; cb++) { if (!(ok & QA_TB[z][cb])) continue;
            if (tri_bad3(r, t3[0], t3[1], t3[2], cb & 1, (cb >> 1) & 1, (cb >> 2) & 1)) ok &= ~QA_TB[z][cb]; } }
    return ok;
}
#ifdef QUAD_CHECK
static uint64_t quad_allowed_loop(const int *r) {
    uint64_t ok = 0;
    for (int a = 0; a < 64; a++) { int e[4][4], good = 1;
        for (int p = 0; p < 6 && good; p++) { int x = QP[p][0], y = QP[p][1], b = a >> p & 1; e[x][y] = e[y][x] = b;
            if (!(pbits(r[x], r[y]) >> b & 1)) good = 0; }
        if (good) for (int z = 0; z < 4 && good; z++) {
            int t3[3], c = 0; for (int x = 0; x < 4; x++) if (x != z) t3[c++] = x;
            if (tri_bad3(r, t3[0], t3[1], t3[2], e[t3[0]][t3[1]], e[t3[0]][t3[2]], e[t3[1]][t3[2]])) good = 0; }
        if (good) ok |= 1ULL << a; }
    return ok;
}
#endif
#define QM_HB 22   /* 2026-11-06 prototype: 2^22 slots (64 MB) -- 2.5% faster than 2^20 on degree-10 graphs, 2^24 no better */
struct quad_slot { uint64_t key; unsigned gen; uint8_t val; };   /* 2026-11-06 prototype: one cache line per probe */
static KC_TLS struct quad_slot *QM_SL; static KC_TLS unsigned QM_GEN = 1;
static int quad_ok(int i, int j, int k, int l) {
    int r[4] = {i, j, k, l};
    for (int x = 1; x < 4; x++) for (int y = x; y > 0 && r[y - 1] > r[y]; y--) { int tt = r[y]; r[y] = r[y - 1]; r[y - 1] = tt; }
    quad_tests++;
    uint64_t key = (((uint64_t)r[0] * nm + r[1]) * nm + r[2]) * nm + r[3];
    uint64_t h = (key * 0x9E3779B97F4A7C15ULL) >> (64 - QM_HB);
    for (int probe = 0; probe < 16; probe++) { uint64_t s = (h + probe) & ((1UL << QM_HB) - 1);
        if (QM_SL[s].gen == QM_GEN && QM_SL[s].key == key) { quad_hits++; return QM_SL[s].val; }
        if (QM_SL[s].gen != QM_GEN) break; }
    if (!qdeg_ready) qdeg_prep();
    uint64_t allowed = quad_allowed(r), bad = 0;
#ifdef QUAD_CHECK
    if (quad_allowed_loop(r) != allowed) { fprintf(stderr, "QUAD_CHECK: quad_allowed differs\n"); exit(7); }
    { uint64_t bad0 = 0; if (allowed) qs_scan(4, r, qs_cb4, &bad0);
      uint64_t cx[2] = {0, allowed}; if (allowed) qs_scan(4, r, qs_cb4_stop, cx);
      if (((allowed & ~bad0) != 0) != ((allowed & ~cx[0]) != 0)) { fprintf(stderr, "QUAD_CHECK: early stop differs\n"); exit(7); } }
#endif
    { uint64_t cx[2] = {0, allowed}; if (allowed) qs_scan(4, r, qs_cb4_stop, cx); bad = cx[0]; }
    int res = (allowed & ~bad) != 0; if (!res) quad_bad++;
    for (int probe = 0; probe < 16; probe++) { uint64_t s = (h + probe) & ((1UL << QM_HB) - 1);
        if (QM_SL[s].gen != QM_GEN || probe == 15) { QM_SL[s].gen = QM_GEN; QM_SL[s].key = key; QM_SL[s].val = (uint8_t)res; break; } }
    return res;
}
/* --struct-test thresholds: the smallest order with no clean graph having no K_s and no I_t */
static int thr(int s, int t) {
    if (s > t) { int tt = s; s = t; t = tt; }
    if (s <= 1) return 1; if (s == 2) return t;
    static const int R[7][10] = { [3] = {0, 0, 0, 6, 9, 14, 18, 23, 28, 36}, [4] = {0, 0, 0, 0, 18, 25} };   /* Ramsey */
    int big = 1 << 20;
    if (MINREG == 6 && KMAXREG >= 64) {               /* ge: T_ge(s, t), RESULTS.md */
        static const int G[7][7] = { [3] = {0, 0, 0, 6, 9, 11, 14}, [4] = {0, 0, 0, 0, 13, 16, 18}, [5] = {0, 0, 0, 0, 0, 18, 20} };
        if (s <= 5 && t <= 6 && G[s][t]) return G[s][t];
    } else if (MINREG == 6 && KMAXREG == 6) {         /* eq: T_eq(s, t), RESULTS.md (5,6): the upper bound 37 */
        static const int E[7][7] = { [3] = {0, 0, 0, 6, 9, 12, 14}, [4] = {0, 0, 0, 0, 18, 19, 20}, [5] = {0, 0, 0, 0, 0, 26, 37} };
        if (s <= 5 && t <= 6 && E[s][t]) return E[s][t];
    }
    if (s <= 4 && t <= 9 && R[s][t]) return R[s][t];
    return big;
}
/* largest realisable clique (e = 1) or independent set (e = 0) among the positions, up to cap (<= QS_MAXM) */
struct qs_ctx5 { int e; };
static int qs_cb_fixed(const int *need, void *ctx) { int m = ((int *)ctx)[0], e = ((int *)ctx)[1];
    for (int x = 0; x < m; x++) if (need[x] != (e ? m - 1 : 0)) return 0; return 1; }
static int set_ok(const int *r, int m, int e) {          /* the m rows, all bits e: clean? (subsets checked by the caller) */
    if (m <= 1) return 1;
    if (m == 2) return pbits(r[0], r[1]) >> e & 1;
    if (m == 3) return !tri_bad3(r, 0, 1, 2, e, e, e);
    int ctx[2] = {m, e};
    return !qs_scan(m, r, qs_cb_fixed, ctx);
}
static KC_TLS long GS_STEPS, GS_BUDGET = -1;   /* --struct-root-stats: step budget of the root check (-1: none) */
static KC_TLS int GS_SORTED = 0;               /* pos sorted: equal rows adjacent, so each multiset is tried once */
static int grow_set(const int *pos, int np, int *cur, int m, int start, int e, int want) {
    if (m == want) return 1;
    for (int x = start; x < np; x++) { if (GS_SORTED && x > start && pos[x] == pos[x - 1]) continue;
        cur[m] = pos[x]; int ok = 1;
        if (GS_BUDGET >= 0 && ++GS_STEPS > GS_BUDGET) return 1;   /* out of budget: report "found" (never a false refutation) */
        /* every (m+1)-subset ending in x must be clean: check all subsets of size 2..m+1 containing the new one */
        for (int sz = 2; sz <= m + 1 && ok; sz++) {
            int idx[QS_MAXM], c[QS_MAXM];
            for (int q = 0; q < sz - 1; q++) idx[q] = q;   /* choose sz-1 of the m earlier ones */
            while (ok) { int rr[QS_MAXM]; for (int q = 0; q < sz - 1; q++) rr[q] = cur[idx[q]]; rr[sz - 1] = cur[m];
                (void)c; if (!set_ok(rr, sz, e)) ok = 0;
                int q = sz - 2; while (q >= 0 && idx[q] == m - (sz - 1) + q) q--;
                if (q < 0) break; idx[q]++; for (int q2 = q + 1; q2 < sz - 1; q2++) idx[q2] = idx[q2 - 1] + 1; } }
        if (ok && grow_set(pos, np, cur, m + 1, x + 1, e, want)) return 1;
    }
    return 0;
}
static int max_set(const int *pos, int np, int e, int cap) {
    int best = np > 0 ? 1 : 0, cur[QS_MAXM];
    for (int want = 2; want <= cap && want <= np; want++) { if (!grow_set(pos, np, cur, 0, 0, e, want)) break; best = want; }
    return best;
}
/* --struct-root-fast (2026-10-25; JOURNAL "A cheaper I5 root check", profile: the root check was ~92% of the generator's
 * time, nearly all of it grow_set): the root check's set searches by a bitset candidate search. Exact mode uses grow_set's
 * rules (pair table bit e; triples through tri_bad3; 4- and 5-sets through qs_scan, via set_ok): the candidates kept after
 * choosing x are those pair-compatible with x and triple-clean with x and each chosen row, a 4- / 5-set is checked when
 * its last row is chosen, equal rows are taken in order, and a branch stops when chosen + candidates < wanted -- the same
 * sets as grow_set, far fewer steps. For independent sets (e = 0) a relaxed pass runs first: pair table plus, for every
 * candidate triple, the order-6 regular sets through three pairwise non-adjacent A vertices -- with u (u is adjacent to
 * every A vertex and no B vertex): K3,3 = two non-adjacent B vertices adjacent to all three; with three B vertices: an
 * independent B triple whose adjacency to the three A vertices is r-regular both ways (r = 0 I6, 1 3K2, 2 C6, 3 K3,3;
 * 2K3 cannot occur) -- only when order-6 regular sets are forbidden (MINREG <= 6 <= KMAXREG); no triple tables, no
 * 4- / 5-sets. It allows every set the exact rules allow, so its largest set is an upper bound and the exact search
 * looks no further. Over the step budget counts as found (never a false refutation), as in grow_set. */
static KC_TLS int SRFAST = 0, SF_ON = 0;          /* SF_ON: inside struct_root with SRFAST */
/* The search runs over rows with a use count (a row of the position list repeated r times may be used up to r times:
 * twins), so candidate sets are row bitsets like the pair and triple tables and every filter is a whole-bitset AND:
 * pairs P[x] (pair table bit e, x itself iff self-compatible), triples ~tri_key(q, x) for each chosen q (exact), or
 * ~K33(q, x) = the rows holding a non-edge {b1, b2} of B inside mk[q] & mk[x] (relaxed; then the B-only sets per
 * candidate). Rows are chosen in non-decreasing order, so each multiset is tried once. */
static KC_TLS uint64_t *SF_P, *SF_LV, *SF_SELF; static KC_TLS int SF_RELAX, SF_E, SF_WANT, *SF_REP, SF_CNT[MAXW_TRI * 64];
static KC_TLS uint32_t SF_IT[4960]; static KC_TLS int SF_NIT = -1;   /* independent triples of B, as masks */
static inline int sf_order6(void) { return MINREG <= 6 && KMAXREG >= 6; }
static int sf_bonly_bad3(int i, int j, int k) {   /* rows i, j, k as pairwise non-adjacent A vertices: a forbidden 6-set
                                                     with three B vertices (I6, 3K2, C6, K3,3)? */
    uint32_t m0 = mk[i], m1 = mk[j], m2 = mk[k];
    if (SF_NIT < 0) { SF_NIT = 0;
        for (int x = 0; x < nb; x++) for (int y = x + 1; y < nb; y++) for (int z = y + 1; z < nb; z++)
            if (!(Bg[x] >> y & 1) && !(Bg[x] >> z & 1) && !(Bg[y] >> z & 1) && SF_NIT < 4960) SF_IT[SF_NIT++] = 1u << x | 1u << y | 1u << z; }
    for (int t = 0; t < SF_NIT; t++) { uint32_t T3 = SF_IT[t]; int d = __builtin_popcount(m0 & T3);
        if (__builtin_popcount(m1 & T3) != d || __builtin_popcount(m2 & T3) != d) continue;
        int ok = 1;
        for (uint32_t w = T3; w && ok; w &= w - 1) { int b = __builtin_ctz(w); if ((m0 >> b & 1) + (m1 >> b & 1) + (m2 >> b & 1) != d) ok = 0; }
        if (ok) return 1; }
    return 0;
}
static void sf_bonly_set(int i, int j, uint64_t *out) {   /* rows k with sf_bonly_bad3(i, j, k), as a bitset (2026-10-27):
                                                     for each independent B triple T3 with |m_i & T3| = |m_j & T3| = d, the
                                                     third row is forced on T3 (m_k at b = d - m_i(b) - m_j(b), which must
                                                     be 0 or 1) -- the rows with that trace on T3 */
    uint32_t m0 = mk[i], m1 = mk[j];
    if (SF_NIT < 0) { SF_NIT = 0;
        for (int x = 0; x < nb; x++) for (int y = x + 1; y < nb; y++) for (int z = y + 1; z < nb; z++)
            if (!(Bg[x] >> y & 1) && !(Bg[x] >> z & 1) && !(Bg[y] >> z & 1) && SF_NIT < 4960) SF_IT[SF_NIT++] = 1u << x | 1u << y | 1u << z; }
    for (int w = 0; w < CW; w++) out[w] = 0;
    for (int t = 0; t < SF_NIT; t++) { uint32_t T3 = SF_IT[t]; int d = __builtin_popcount(m0 & T3);
        if (__builtin_popcount(m1 & T3) != d) continue;
        int ok = 1; uint32_t want = 0;
        for (uint32_t w = T3; w && ok; w &= w - 1) { int b = __builtin_ctz(w), need = d - (int)(m0 >> b & 1) - (int)(m1 >> b & 1);
            if (need < 0 || need > 1) ok = 0; else if (need) want |= 1u << b; }
        if (!ok) continue;
        uint64_t rows[MAXW_TRI]; for (int w = 0; w < CW; w++) rows[w] = ~0ULL;
        for (uint32_t w = T3; w; w &= w - 1) { int b = __builtin_ctz(w); const uint64_t *R = RB + (long)b * CW;
            if (want >> b & 1) for (int u = 0; u < CW; u++) rows[u] &= R[u]; else for (int u = 0; u < CW; u++) rows[u] &= ~R[u]; }
        for (int u = 0; u < CW; u++) out[u] |= rows[u]; }
    if (nm % 64) out[CW - 1] &= (1ULL << (nm % 64)) - 1;
}
static void sf_k33(int q, int x, uint64_t *out) {  /* rows r with (q, x, r) a K3,3 with u: r holds a non-edge inside c */
    uint32_t c = mk[q] & mk[x]; for (int w = 0; w < CW; w++) out[w] = 0;
    for (uint32_t m1 = c; m1; m1 &= m1 - 1) { int b1 = __builtin_ctz(m1);
        for (uint32_t m2 = c & ~Bg[b1] & ~((2u << b1) - 1); m2; m2 &= m2 - 1) { int b2 = __builtin_ctz(m2);
            const uint64_t *r1 = RB + (long)b1 * CW, *r2 = RB + (long)b2 * CW;
            for (int w = 0; w < CW; w++) out[w] |= r1[w] & r2[w]; } }
}
static int sf_rec(int *ch, int d, const uint64_t *C) {
    if (d == SF_WANT) return 1;
    int cnt = 0; for (int w = 0; w < CW; w++) cnt += __builtin_popcountll(C[w]) + (QS_MAXM - 1) * __builtin_popcountll(C[w] & SF_SELF[w]);
    if (d + cnt < SF_WANT) return 0;                  /* an upper bound on the uses left */
    uint64_t *C2 = SF_LV + (long)(d + 1) * CW, F[MAXW_TRI];
    for (int w = 0; w < CW; w++) { uint64_t mw = C[w];
        while (mw) { int x = w * 64 + __builtin_ctzll(mw); mw &= mw - 1;
            if (GS_BUDGET >= 0 && ++GS_STEPS > GS_BUDGET) return 1;   /* out of budget: "found" */
            /* candidates after x: rows >= x pair-compatible with x (x itself only while it has uses left) */
            for (int u = 0; u < CW; u++) C2[u] = u < w ? 0 : C[u] & SF_P[(long)x * CW + u];
            C2[w] &= ~((1ULL << (x % 64)) - 1);
            if (SF_CNT[x] + 1 >= SF_REP[x]) C2[w] &= ~(1ULL << (x % 64));
            /* the K3,3 rule first (cheap; a subset of the triple tables' bad rows, so exact mode loses nothing), then the
             * count cut -- so hopeless branches never reach the 4- / 5-set checks or the triple-table fills */
            if (sf_order6() && SF_E == 0) for (int q = 0; q < d; q++) { sf_k33(ch[q], x, F); for (int u = 0; u < CW; u++) C2[u] &= ~F[u]; }
            int c2 = 0; for (int u = 0; u < CW; u++) c2 += __builtin_popcountll(C2[u]) + (QS_MAXM - 1) * __builtin_popcountll(C2[u] & SF_SELF[u]);
            if (d + 1 + c2 < SF_WANT) continue;
            if (!SF_RELAX && d >= 3) {      /* every 4- / 5-subset of chosen + x that contains x */
                int ok = 1, rr[QS_MAXM];
                for (int sz = 4; sz <= d + 1 && ok; sz++) {
                    int idx[QS_MAXM]; for (int q = 0; q < sz - 1; q++) idx[q] = q;
                    while (ok) { for (int q = 0; q < sz - 1; q++) rr[q] = ch[idx[q]]; rr[sz - 1] = x;
                        if (!set_ok(rr, sz, SF_E)) ok = 0;
                        int q = sz - 2; while (q >= 0 && idx[q] == d - (sz - 1) + q) q--;
                        if (q < 0) break; idx[q]++; for (int q2 = q + 1; q2 < sz - 1; q2++) idx[q2] = idx[q2 - 1] + 1; } }
                if (!ok) continue; }
            if (!SF_RELAX) for (int q = 0; q < d; q++) {   /* the triple tables for (ch[q], x, candidate) */
                int j = ch[q] < x ? ch[q] : x, k = ch[q] < x ? x : ch[q];
                const uint64_t *Tb = tri_key(j, k, SF_E, SF_E, SF_E); for (int u = 0; u < CW; u++) C2[u] &= ~Tb[u]; }
            if (SF_RELAX && d > 0) {        /* the B-only order-6 sets: one bitset per chosen row (was a test per candidate) */
#ifdef SF_CHECK
                uint64_t chk[MAXW_TRI]; for (int u = 0; u < CW; u++) chk[u] = C2[u];
                for (int u = w; u < CW; u++) for (uint64_t t = chk[u]; t; t &= t - 1) { int y = u * 64 + __builtin_ctzll(t);
                    for (int q = 0; q < d; q++) if (sf_bonly_bad3(ch[q], x, y)) { chk[u] &= ~(1ULL << (y % 64)); break; } }
#endif
                for (int q = 0; q < d; q++) { sf_bonly_set(ch[q], x, F); for (int u = 0; u < CW; u++) C2[u] &= ~F[u]; }
#ifdef SF_CHECK
                for (int u = 0; u < CW; u++) if (chk[u] != C2[u]) { fprintf(stderr, "SF_CHECK: B-only bitset differs\n"); exit(6); }
#endif
            }
            if (d > 0) { c2 = 0; for (int u = 0; u < CW; u++) c2 += __builtin_popcountll(C2[u]) + (QS_MAXM - 1) * __builtin_popcountll(C2[u] & SF_SELF[u]);
                if (d + 1 + c2 < SF_WANT) continue; }
            ch[d] = x; SF_CNT[x]++;
            int found = sf_rec(ch, d + 1, C2);
            SF_CNT[x]--; if (found) return 1;
        } }
    return 0;
}
static int sf_max(int e, int cap, int relax) {         /* largest set up to cap (SF_P built for bit e) */
    int best = nm > 0 ? 1 : 0, ch[QS_MAXM]; SF_E = e; SF_RELAX = relax;
    for (int want = 2; want <= cap; want++) { SF_WANT = want;
        for (int w = 0; w < CW; w++) SF_LV[w] = 0;
        for (int i = 0; i < nm; i++) if (SF_REP[i] > 0) SF_LV[i / 64] |= 1ULL << (i % 64);
        if (!sf_rec(ch, 0, SF_LV)) break; best = want; }
    return best;
}
static int max_set_fast(const int *pos, int np, int e, int cap) {
    if (np <= 1 || cap <= 1 || nm > MAXW_TRI * 64 || CW > MAXW_TRI) return max_set(pos, np, e, cap);
    int *rep = calloc(nm, sizeof(int)); for (int x = 0; x < np; x++) rep[pos[x]]++;
    SF_REP = rep; memset(SF_CNT, 0, sizeof(int) * nm);
    SF_P = calloc((size_t)nm * CW, sizeof(uint64_t)); SF_SELF = calloc(CW, sizeof(uint64_t));
    SF_LV = malloc(sizeof(uint64_t) * (QS_MAXM + 2) * CW);
    for (int i = 0; i < nm; i++) { if (rep[i] > 1) SF_SELF[i / 64] |= 1ULL << (i % 64);
        for (int j = 0; j < nm; j++) if (rep[i] && rep[j] && (i != j || rep[i] > 1) && (pbits(i, j) >> e & 1)) SF_P[(long)i * CW + j / 64] |= 1ULL << (j % 64); }
    int lim = cap;
    if (e == 0 && cap >= 3 && sf_order6()) { long s0 = GS_STEPS;   /* relaxed pass, its own budget */
        GS_STEPS = 0; int rb = sf_max(0, cap, 1);
        if (GS_BUDGET < 0 || GS_STEPS <= GS_BUDGET) lim = rb;     /* finished: an upper bound */
        GS_STEPS = s0; }
    int r = sf_max(e, lim, 0);
    free(SF_P); free(SF_SELF); free(SF_LV); free(rep); SF_P = SF_SELF = SF_LV = 0;
    return r;
}
/* the K_s-or-I_t requirements of an A of order T, met by some subsets of the positions pos[0..np-1] (row indices,
 * repeats allowed)? */
static int struct_req(const int *pos, int np, int T) {
    int capK = OMEGA - 2, capI = ALPHA - 1;
    if (capK > 4) capK = 4; if (capI > QS_MAXM) capI = QS_MAXM;
    int sK = -1, sI = -1;
    for (int s = 2; s <= OMEGA - 1; s++) for (int t = 2; t <= ALPHA; t++) {
        if (T < thr(s, t)) continue;
        if (s <= OMEGA - 2 && s <= capK) { if (sK < 0) sK = SF_ON ? max_set_fast(pos, np, 1, capK) : max_set(pos, np, 1, capK); if (s <= sK) continue; }
        if (t <= ALPHA - 1 && t <= capI) { if (sI < 0) sI = SF_ON ? max_set_fast(pos, np, 0, capI) : max_set(pos, np, 0, capI); if (t <= sI) continue; }
        if ((s <= OMEGA - 2 && s > capK) || (t <= ALPHA - 1 && t > capI)) continue;   /* beyond what is checked: no prune */
        return 0;
    }
    return 1;
}
static int struct_ok(void) {            /* the complete multiset TSTK[0..TDEP-1] meets every K_s-or-I_t requirement */
    struct_tests++;
    if (!struct_req(TSTK, TDEP, TDEP)) { struct_rej++; return 0; }
    return 1;
}
/* The structure requirement on all candidate rows (each repeated up to min(its twin limit, 5) times if self-compatible),
 * at the root of a window: the T rows of A are among them, so if no K_s / I_t that A must contain can be found there,
 * no multiset works. 'F' fail, '.' met, '?' step budget (1e8) exhausted (counts as met). --struct-root (STRUCTROOT):
 * PRUNE on 'F' before the search (2026-10-23); --struct-root-stats (SRSTATS): only report it (sroot= field). */
static KC_TLS int SRSTATS = 0, STRUCTROOT = 0; static KC_TLS long sr_windows, sr_fail, sr_budget; static KC_TLS char wc_sr_char = '-';
static char struct_root(int T) {
    int *pos = malloc(sizeof(int) * ((size_t)nm * QS_MAXM + 1)), np = 0;
    for (int i = 0; i < nm; i++) { int self = CB[(long)i * CW + i / 64] >> (i % 64) & 1, rep = self ? QS_MAXM : 1;
        if (MUWIN && MUW && MUW[i] < rep) rep = MUW[i] < 1 ? 1 : MUW[i];
        for (int q = 0; q < rep; q++) pos[np++] = i; }
    GS_STEPS = 0; GS_BUDGET = 100000000; GS_SORTED = 1; SF_ON = SRFAST; SF_NIT = -1;
    int ok = struct_req(pos, np, T); int out = GS_STEPS > GS_BUDGET;
    GS_BUDGET = -1; GS_SORTED = 0; SF_ON = 0; free(pos); sr_windows++;
    if (out) { sr_budget++; return '?'; }
    if (!ok) { sr_fail++; return 'F'; }
    return '.';
}
/* (2026-10-27) The class bitsets used to hold at most 1,024 rows (CW <= 17): above that both colouring bounds returned "no
 * bound", so --clique-bound and --demand-bounds did nothing on the largest B -- every one of quarter 3's 58 hardest
 * case-18 end checks has 1,115-1,542 rows. Now up to MAXW_TRI words (4,096 rows); on three of those graphs the window then
 * refutes at 2e6 nodes in ~15 s, where it was UNKNOWN at 1e7 (tests/test_window_core_bigrows.sh). */
/* Weighted colouring bound with column weights (2026-10-16, chatgpt_ideas27 (5)-(11); --demand-bounds): over the allowed
 * rows D, mode 0 weighs row i by w_i = |M_i cap Tm|, mode 1 by w_i = [M_i cap Tm = empty]; a pairwise-compatible
 * multiset uses at most one row per class of pairwise incompatible rows, row i at most cap_i = min(left, remaining twin
 * limit) times (1 if not self-compatible), so the total weight of the remaining picks is at most the sum over classes of
 * max cap_i * w_i. Stops as soon as the sum reaches `stop`. */
static int colour_bound_w(const uint64_t *D, int left, uint32_t Tm, int mode, int stop) {
    static KC_TLS uint64_t cls[64][MAXW_TRI]; int ncl = 0, wsum = 0, cmaxw[64];
    if (CW > MAXW_TRI) return 1 << 20;
    for (int w = 0; w < CW; w++) { uint64_t m = D[w];
        while (m) { int i = w * 64 + __builtin_ctzll(m); m &= m - 1;
            int wt = mode ? ((mk[i] & Tm) == 0) : __builtin_popcount(mk[i] & Tm);
            if (!wt) continue;                                  /* weight 0: contributes nothing, needs no class */
            int selfc = (CB[(long)i * CW + w] >> (i % 64)) & 1;
            int cap = selfc ? (MUWIN ? MUW[i] - USE[i] : left) : 1; if (cap > left) cap = left; if (cap < 1) cap = 1;
            int c = 0;
            /* 2026-11-06 prototype: cls[c] = the union of the compatibility rows of class c's members, so row i may join c
             * iff i is not in it (CB is symmetric: some member compatible with i <=> i in that member's row) -- one bit test
             * per class instead of a CW-word intersection; the same classes as before */
            for (; c < ncl; c++) if (!((cls[c][w] >> (i % 64)) & 1)) break;
            if (c == ncl) { if (ncl == 64) return 1 << 20; memset(cls[c], 0, sizeof(uint64_t) * CW); cmaxw[c] = 0; ncl++; }
            { const uint64_t *ci = CB + (long)i * CW; for (int x = 0; x < CW; x++) cls[c][x] |= ci[x]; }
            int v = cap * wt; if (v > cmaxw[c]) { wsum += v - cmaxw[c]; cmaxw[c] = v; if (wsum >= stop) return wsum; }
        } }
    return wsum;
}
static int colour_bound(const uint64_t *D, int left) {
    static KC_TLS uint64_t cls[64][MAXW_TRI]; int ncl = 0, wsum = 0, cmaxw[64];
    if (CW > MAXW_TRI) return 1 << 20;   /* too many rows for the class bitsets: no bound */
    for (int w = 0; w < CW; w++) { uint64_t m = D[w];
        while (m) { int i = w * 64 + __builtin_ctzll(m); m &= m - 1;
            int selfc = (CB[(long)i * CW + w] >> (i % 64)) & 1;
            int cap = selfc ? (MUWIN ? MUW[i] - USE[i] : left) : 1; if (cap > left) cap = left; if (cap < 1) cap = 1;
            int c = 0;
            /* 2026-11-06 prototype: cls[c] = the union of the compatibility rows of class c's members, so row i may join c
             * iff i is not in it (CB is symmetric: some member compatible with i <=> i in that member's row) -- one bit test
             * per class instead of a CW-word intersection; the same classes as before */
            for (; c < ncl; c++) if (!((cls[c][w] >> (i % 64)) & 1)) break;
            if (c == ncl) { if (ncl == 64) return 1 << 20; memset(cls[c], 0, sizeof(uint64_t) * CW); cmaxw[c] = 0; ncl++; }
            { const uint64_t *ci = CB + (long)i * CW; for (int x = 0; x < CW; x++) cls[c][x] |= ci[x]; }
            if (cap > cmaxw[c]) { wsum += cap - cmaxw[c]; cmaxw[c] = cap; if (wsum >= left) return wsum; }
        } }
    return wsum;
}
/* search2's per-node arrays D, Db, E come from S2B, 3 * CW words per depth (wc_T - left), sized in wc_window -- they used
 * to be malloc'd and freed at every node (2026-10-27; the same search) */
static KC_TLS uint64_t *S2B; static KC_TLS long S2CAP;
/* Progress and tree-size estimate (2026-11-21, the user: "add the top-level progress report with the rough estimate"; off
 * unless wc_progress, so no other answer or count changes). (1) Progress: at depths 0 and 1 search2 records how many
 * candidate rows the node branches on (wc_pg_n: the rows of D covering the branch column, or all of D) and which of them is
 * being searched (wc_pg_k, 1-based); after a node-limit abort they say where the search stopped ("branch k of n"). Later
 * branches are usually smaller (each forbids the rows before it), so k / n overstates what is left. (2) Estimate (Knuth's
 * random-probe estimator): after a search ends UNKNOWN, wc_estimate runs wc_probes random root-to-leaf paths of the same
 * tree -- at each node the same prune tests, then one candidate picked uniformly (the rows before it forbidden, as in the
 * search), the path weight multiplied by the number of candidates; a candidate that fails a test ends the path (its subtree
 * has no nodes). The mean over paths of the summed weights is an unbiased estimate of the number of nodes the full search
 * would count (the counter --node-limit caps); its spread is large on lopsided trees, so it is a rough guide. Probes use a
 * fixed seed per graph and window (reproducible) and leave nodes and every search state as they were. */
static KC_TLS int wc_progress, wc_probe;
static KC_TLS long wc_pg_k[2], wc_pg_n[2], wc_probes = 1000;
static KC_TLS double wc_pw, wc_est, wc_est_last = -1;
static KC_TLS uint64_t wc_rng;
static uint64_t wc_rand(void) { wc_rng ^= wc_rng >> 12; wc_rng ^= wc_rng << 25; wc_rng ^= wc_rng >> 27; return wc_rng * 0x2545F4914F6CDD1DULL; }
static int search2(uint64_t *C, int left, int sumsz) {
    if (left == 0) {
        if (sumsz < SMIN || sumsz > SMAX) return 0;
        for (int b = 0; b < nb; b++) if (col[b] < cmin[b] || col[b] > cmax[b]) return 0;
        if (wc_DSET) for (int b = 0; b < nb; b++) if (!(cmask[b] >> col[b] & 1)) return 0;
        if (DEGA && (wc_T + sumsz + 2 * DG_EF > wc_T * wc_HI || wc_T + sumsz + 2 * DG_EP < wc_T * wc_LO)) return 0;
        if (STRUCTT && wc_tri_on && !struct_ok()) return 0;
        return 1;
    }
    if (++nodes > NODE_LIMIT) return -1;
    if (wc_probe) wc_est += wc_pw;
    uint64_t *D = S2B + (long)(wc_T - left) * 3 * CW, *Db = D + CW, *E = D + 2 * CW; memcpy(D, C, sizeof(uint64_t) * CW);
    /* per column: nd = the fewest further hits, rm = the most further hits (interval: cmin - col, cmax - col; degree set:
     * the lowest / highest h in [0, left] with col + h allowed -- none: no completion) */
    int nd[KC_MAXN], rm[KC_MAXN]; uint32_t sat = 0;
    if (wc_DSET) { uint32_t lm = left >= 31 ? ~0u : (2u << left) - 1;
        for (int b = 0; b < nb; b++) { uint32_t ok = (cmask[b] >> col[b]) & lm; if (!ok) return 0;
            nd[b] = __builtin_ctz(ok); rm[b] = 31 - __builtin_clz(ok); if (!rm[b]) sat |= 1u << b; } }
    else for (int b = 0; b < nb; b++) { if (col[b] > cmax[b]) { return 0; } nd[b] = cmin[b] - col[b]; rm[b] = cmax[b] - col[b]; if (!rm[b]) sat |= 1u << b; }
    /* 2026-11-06 prototype: column-wise with the row bitsets instead of a pass over the rows -- drop the rows hitting a
     * saturated column (D &= ~RB[b]), smallest / largest row size from the per-size bitsets SZB, and per needy column
     * the number of rows covering it (popcount of D & RB[b]); the same values as the row loop */
    for (uint32_t q = sat; q; q &= q - 1) { const uint64_t *rb = RB + (long)__builtin_ctz(q) * CW; for (int w = 0; w < CW; w++) D[w] &= ~rb[w]; }
    int smin = 99, smax = -1, any = 0;
    { uint64_t o = 0; for (int w = 0; w < CW; w++) o |= D[w]; any = o != 0; }
    if (any) {
        for (int z = 0; z <= nb; z++) { uint64_t o = 0; const uint64_t *sz = SZB + (long)z * CW; for (int w = 0; w < CW; w++) o |= D[w] & sz[w]; if (o) { smin = z; break; } }
        for (int z = nb; z >= 0; z--) { uint64_t o = 0; const uint64_t *sz = SZB + (long)z * CW; for (int w = 0; w < CW; w++) o |= D[w] & sz[w]; if (o) { smax = z; break; } }
    }
    if (!any || sumsz + left * smin > SMAX || sumsz + left * smax < SMIN) { return 0; }
    int need = 0, best = -1, bestscore = 1 << 30;
    for (int b = 0; b < nb; b++) { int d = nd[b];
        if (d > 0) { int cntb = 0; const uint64_t *rb = RB + (long)b * CW; for (int w = 0; w < CW; w++) cntb += __builtin_popcountll(D[w] & rb[w]);
            if (d > left || !cntb) { return 0; } need += d;
            int score = cntb * 64 / d; if (score < bestscore) { bestscore = score; best = b; } } }
    if (need > left * smax) { return 0; }
    /* 2026-11-06 prototype: the same prune tests in a cheaper order (a node is pruned iff any test fires, so the order
     * changes no answer): the coverage test prunes most (counts on 6 degree-10 / 2,000 order-12 graphs: 3.3M / 260k of
     * 22M / 2.3M calls), so it runs first; the all-column incidence test almost never fires (3k / 0) and runs last of the
     * colouring tests on D */
    if (DEMANDB && left > 0) {
        /* (1) minimum coverage: at most colour_bound_w(rows avoiding b) of the remaining picks avoid b */
        for (int b = 0; b < nb; b++) { int room = rm[b]; if (room >= left) continue;
            int avoid = colour_bound_w(D, left, 1u << b, 1, left - room);   /* only "avoid < left - room" matters: stop there (2026-11-06) */
            if (left - avoid > room) { return 0; } }
    }
    if (CLIQUEB && left > 1 && colour_bound(D, left) < left) { return 0; }
    if (DEMANDB && left > 0) {
        /* (2) incidence totals on pairs of the most deficient columns and on T = B */
        int b1 = -1, b2 = -1, d1 = 0, d2 = 0;
        for (int b = 0; b < nb; b++) { int d = nd[b]; if (d > d1) { b2 = b1; d2 = d1; b1 = b; d1 = d; } else if (d > d2) { b2 = b; d2 = d; } }
        if (b2 >= 0 && colour_bound_w(D, left, (1u << b1) | (1u << b2), 0, d1 + d2) < d1 + d2) { return 0; }
        if (need > 0 && colour_bound_w(D, left, (1u << nb) - 1, 0, need) < need) { return 0; }
    }
    if (CLIQUEB) {   /* a column needing d more hits gets them from pairwise-compatible rows containing it */
        for (int b = 0; b < nb; b++) { int d = nd[b]; if (d < 2) continue;
            for (int x = 0; x < CW; x++) Db[x] = D[x] & RB[(long)b * CW + x];
            if (colour_bound(Db, d) < d) { return 0; } }
        
    }
    int r = 0, dep = wc_T - left; long ncand = 0, kpick = -1, kseen = 0;
    if (wc_progress && (wc_probe || dep < 2)) {   /* the candidates this node branches on (progress / probe) */
        for (int w = 0; w < CW; w++) ncand += __builtin_popcountll(best >= 0 ? D[w] & RB[(long)best * CW + w] : D[w]);
        if (wc_probe) { if (!ncand) return 0; kpick = (long)(wc_rand() % (uint64_t)ncand); }
        else { wc_pg_n[dep] = ncand; wc_pg_k[dep] = 0; if (dep == 0) wc_pg_k[1] = wc_pg_n[1] = 0; }
    }
    for (int w = 0; w < CW && r == 0; w++) { uint64_t m = D[w];
        while (m && r == 0) { int i = w * 64 + __builtin_ctzll(m); m &= m - 1;
            if (best >= 0 && !(mk[i] >> best & 1)) continue;      /* column branch: only rows covering `best` */
            if (wc_probe) { long k = kseen++;                       /* probe: forbid the rows before the pick, stop after it */
                if (k > kpick) goto probe_done;
                if (k < kpick) { D[w] &= ~(1ULL << (i % 64)); continue; } }
            else if (wc_progress && dep < 2) wc_pg_k[dep]++;
            /* every triple with two chosen rows. 2026-11-06 prototype: with --triple-prop the candidates were already
             * restricted by tri_restrict for every chosen pair (the same predicate: tri_key(min, max, e, e_l-min, e_l-max)
             * with pair-allowed bits), so every row here passes; the loop runs only without --triple-prop (and in the
             * TRIPROP_CHECK build, which stops if a candidate ever fails) */
#ifdef TRIPROP_CHECK
            if (TRIW && wc_tri_on && TRIPROP) { for (int p = 0; p < TDEP; p++) for (int q2 = p + 1; q2 < TDEP; q2++)
                if (!triple_ok(i, TSTK[p], TSTK[q2])) { fprintf(stderr, "TRIPROP_CHECK: candidate fails a triple\n"); exit(8); } }
#endif
            if (TRIW && wc_tri_on && !TRIPROP) { int okt = 1;
                for (int p = 0; p < TDEP && okt; p++) for (int q2 = p + 1; q2 < TDEP && okt; q2++) okt = triple_ok(i, TSTK[p], TSTK[q2]);
                if (!okt) { D[w] &= ~(1ULL << (i % 64)); continue; } }
            if (QUADW && wc_tri_on && TDEP >= 3) { int okq = 1;              /* every quadruple with three chosen rows */
                for (int p = 0; p < TDEP && okq; p++) for (int q = p + 1; q < TDEP && okq; q++) for (int s = q + 1; s < TDEP && okq; s++)
                    okq = quad_ok(i, TSTK[p], TSTK[q], TSTK[s]);
                if (!okq) { D[w] &= ~(1ULL << (i % 64)); continue; } }
            if (DEGA && !dg_push(i, left - 1)) { D[w] &= ~(1ULL << (i % 64)); continue; }   /* A-vertex degrees */
            for (int x = 0; x < CW; x++) E[x] = D[x] & CB[(long)i * CW + x];
            if (MUWIN && ++USE[i] >= MUW[i]) E[w] &= ~(1ULL << (i % 64));   /* row i used up: no further twin */
            if (TRIW && wc_tri_on && TRIPROP) for (int p = 0; p < TDEP; p++) tri_restrict(E, i, TSTK[p]);
            if (DGE && DEGA && PBS && left > 1 && !dg_future(E, left - 1)) {   /* --a-degrees-future (undo as below) */
                if (MUWIN) USE[i]--; dg_pop(); D[w] &= ~(1ULL << (i % 64)); dge_pruned++; continue; }
            if (TRIW && wc_tri_on) TSTK[TDEP++] = i;
            for (uint32_t q = mk[i]; q; q &= q - 1) col[__builtin_ctz(q)]++;
            if (wc_probe) wc_pw *= (double)ncand;
            r = search2(E, left - 1, sumsz + __builtin_popcount(mk[i]));
            if (wc_probe) wc_pw /= (double)ncand;
            for (uint32_t q = mk[i]; q; q &= q - 1) col[__builtin_ctz(q)]--;
            if (MUWIN) USE[i]--;
            if (DEGA) dg_pop();
            if (TRIW && wc_tri_on) TDEP--;
            D[w] &= ~(1ULL << (i % 64));                           /* forbid row i for the later branches */
        } }
probe_done:
    return r;
}

/* Capacity pre-filter (2026-10-16, `gemini_ideas21.txt`; default for window tests, --no-prefilter turns it off): necessary
 * conditions on the multiset of T rows that need only the rows and B's degrees, checked before the pair table is built.
 * With cmin/cmax the column bounds of the window: a row hitting a column with cmax = 0 is unusable; a usable row can be
 * used at most m(r) = min over its columns of cmax times (each use adds 1 to every column it hits; T for the empty row);
 * column y can be hit at most reach(y) = sum of m(r) over the usable rows containing it, so at most
 * Ueff(y) = min(cmax(y), reach(y)) times. Prune if: the usable rows allow fewer than T picks; some Ueff(y) < cmin(y); the
 * lightest possible T picks (each row at most m(r) times) weigh more than min(SMAX, sum of Ueff); or the heaviest possible
 * T picks weigh less than max(SMIN, sum of cmin) -- the weights of the chosen rows sum to the column totals, which lie in
 * [sum cmin, sum Ueff] and in [SMIN, SMAX]. Each is necessary for a PASS, so only PASS/UNKNOWN -> PRUNE can change, and
 * only where no valid multiset exists. Returns 1 if pruned. Uses the current T, cmin, cmax, SMIN, SMAX (and, with
 * --mu-window, m(r) is also capped by the row's twin limit MUW). */
static KC_TLS int PREFILTER = 1;
static KC_TLS long pre_tests, pre_pruned;
static int prefilter(void) {
    uint32_t sat = 0; for (int b = 0; b < nb; b++) if (cmax[b] <= 0) sat |= 1u << b;
    long cnt[33] = {0}, picks = 0, reach[32] = {0};
    for (int i = 0; i < nm; i++) {
        uint32_t m = mk[i]; if (m & sat) continue;
        int mm = wc_T; for (uint32_t q = m; q; q &= q - 1) { int b = __builtin_ctz(q); if (cmax[b] < mm) mm = cmax[b]; }
        if (MUWIN && MUW[i] < mm) mm = MUW[i];
        cnt[__builtin_popcount(m)] += mm; picks += mm;
        for (uint32_t q = m; q; q &= q - 1) reach[__builtin_ctz(q)] += mm;
    }
    if (picks < wc_T) return 1;
    long sumU = 0, sumL = 0;
    for (int b = 0; b < nb; b++) {
        long u = cmax[b] < reach[b] ? cmax[b] : reach[b];
        if (u < cmin[b]) return 1;
        sumU += u; sumL += cmin[b];
    }
    long need = wc_T, lo = 0; for (int z = 0; z <= 32 && need; z++) { long k = cnt[z] < need ? cnt[z] : need; lo += k * z; need -= k; }
    need = wc_T; long hi = 0; for (int z = 32; z >= 0 && need; z--) { long k = cnt[z] < need ? cnt[z] : need; hi += k * z; need -= k; }
    if (lo > sumU || lo > SMAX) return 1;
    if (hi < sumL || hi < SMIN) return 1;
    return 0;
}


/* ---- per-graph API ---- */
static KC_TLS uint64_t *wc_C0; static KC_TLS int wc_tbl;
static void wc_end(void) {
    free(CB); CB = 0; free(RB); RB = 0; free(SZB); SZB = 0; free(wc_C0); wc_C0 = 0; free(MUW); MUW = 0; free(USE); USE = 0;
    free(PB); PB = 0; free(PBS); PBS = 0; free(wc_pairbad); wc_pairbad = 0; free(wc_planes); wc_planes = 0; wc_tbl = 0; qs_free();
}
/* new graph (nb, Bg, mk, nm set): twin limits up to MUWCAP if MUWIN (a value at the cap, or >= tmax, = no limit) */
static void wc_begin(int tmax) {
    wc_end(); TRI_GEN++; QM_GEN++; TDEP = 0;
    if (MUWIN) {
        MUW = malloc(sizeof(int) * (nm ? nm : 1)); USE = calloc(nm ? nm : 1, sizeof(int));
        int mc0 = MUCAP; if (MUCAP > MUWCAP) MUCAP = MUWCAP;     /* twin search only up to MUWCAP: mu_of's search is */
        /* 2026-11-06 prototype: a row that is not self-compatible (two twins cannot coexist for either adjacency) has
         * mu = 1 -- exactly mu_of's "!ok[0] && !ok[1]" case -- so the pair test (compat_fast, cheap) decides it and
         * mu_of runs only for the self-compatible rows */
        for (int i = 0; i < nm; i++) { int ob = compat_bits_fast(i, i), u = ob ? mu_of_known(mk[i], ob) : 1;
#ifdef MU_CHECK
            { int u0 = mu_of(mk[i]); if (u0 != u) { fprintf(stderr, "MU_CHECK: row %u: mu_of %d, new %d (bits %d)\n", mk[i], u0, u, ob); exit(6); } }
#endif
            MUW[i] = (u >= MUCAP || u >= tmax) ? 64 : u; }      /* (at the cap = no limit: sound)                   */
        MUCAP = mc0;
    }
}
/* column bounds of window (T, LO, HI); returns 1 if some column has an empty range */
static int wc_bounds(int T, int LO, int HI) {
    wc_T = T; wc_LO = LO; wc_HI = HI; int inf = 0;
    for (int b = 0; b < nb; b++) { int d = __builtin_popcount(Bg[b]);
        cmin[b] = LO - d < 0 ? 0 : LO - d; cmax[b] = HI - d > T ? T : HI - d; col[b] = 0;
        if (wc_DSET) {   /* allowed counts c in [0, T] with d + c in the set */
            uint64_t s = (b == wc_CCOL ? wc_DSET & wc_CSET : wc_DSET) >> d; cmask[b] = (uint32_t)(s & (T >= 31 ? 0xFFFFFFFFULL : (2ULL << T) - 1));
            if (!cmask[b]) { inf = 1; continue; }
            cmin[b] = __builtin_ctz(cmask[b]); cmax[b] = 31 - __builtin_clz(cmask[b]); }
        if (cmax[b] < cmin[b] || cmax[b] < 0) inf = 1; }
    SMIN = T * LO - T - 2 * EAMAX; SMAX = T * HI - T - 2 * EAMIN;
    PD_LO = 0; PD_HI = T - 1;
    if (POSDEG) {   /* --pos-degrees: see POSDEG; e(A) = sum deg_A / 2, so 2 e(A) in [T PD_LO, T PD_HI] (rounded to even) */
        int a = thr(OMEGA - 2, ALPHA), c = thr(OMEGA - 1, ALPHA - 1);
        if (a - 1 < PD_HI) PD_HI = a - 1; if (T - c > PD_LO) PD_LO = T - c;
        if (PD_LO > PD_HI) inf = 1;
        long emin = ((long)T * PD_LO + 1) / 2, emax = ((long)T * PD_HI) / 2;
        if (emin < EAMIN) emin = EAMIN; if (emax > EAMAX) emax = EAMAX;
        SMIN = T * LO - T - 2 * (int)emax; SMAX = T * HI - T - 2 * (int)emin; }
    return inf;
}
/* compatibility and column bitsets from the pair table (compat()), and the triple tables if TRIW (pair bits from
 * wc_pairbad; without it every adjacency choice counts as allowed, which only weakens the check) */
/* PB[a * nm + b] (b >= a) = the allowed edge choices of pair (a, b) (bit e: allowed with e) -- from the planes a word at a
 * time when they exist, else from the byte table */
static void wc_fill_pb(void) {
    if (!wc_planes) { for (int a = 0; a < nm; a++) for (int b2 = a; b2 < nm; b2++) PB[(long)a * nm + b2] = (uint8_t)(3 & ~wc_cbits(a, b2)); return; }
    const uint64_t *P0 = wc_planes, *P1 = wc_planes + (size_t)nm * CW;
    for (int a = 0; a < nm; a++) { const uint64_t *r0 = P0 + (size_t)a * CW, *r1 = P1 + (size_t)a * CW; uint8_t *o = PB + (long)a * nm;
        for (int w = a / 64; w < CW; w++) { uint64_t x0 = ~r0[w], x1 = ~r1[w]; int b0 = w * 64, lo = b0 < a ? a - b0 : 0, hi = nm - b0 < 64 ? nm - b0 : 64;
            for (int k = lo; k < hi; k++) o[b0 + k] = (uint8_t)(((x0 >> k) & 1) | (((x1 >> k) & 1) << 1)); } }
}
static void wc_tables(void) {
    CW = (nm + 63) / 64; CB = calloc((size_t)(nm ? nm : 1) * CW, sizeof(uint64_t));
    /* 2026-11-06 prototype: read the filled pair table directly (compat() per pair cost a call and a branch each) */
    uint64_t lastw = (nm % 64) ? (1ULL << (nm % 64)) - 1 : ~0ULL;
    if (wc_planes) {   /* compatible iff not caught with both edge choices: one AND-NOT per word (planes symmetric) */
        const uint64_t *P0 = wc_planes, *P1 = wc_planes + (size_t)nm * CW;
        for (int i = 0; i < nm; i++) { uint64_t *cb = CB + (long)i * CW; const uint64_t *r0 = P0 + (size_t)i * CW, *r1 = P1 + (size_t)i * CW;
            for (int w = 0; w < CW; w++) cb[w] = ~(r0[w] & r1[w]); cb[CW - 1] &= lastw; }
    } else
    for (int i = 0; i < nm; i++) { const uint8_t *pr = pl + (long)i * nm;
        for (int j = i; j < nm; j++) { int ok = pr[j] != 0xFF ? pr[j] : compat(i, j);
            if (ok) { CB[(long)i * CW + j / 64] |= 1ULL << (j % 64); CB[(long)j * CW + i / 64] |= 1ULL << (i % 64); } } }
    wc_C0 = calloc(CW ? CW : 1, sizeof(uint64_t)); for (int i = 0; i < nm; i++) wc_C0[i / 64] |= 1ULL << (i % 64);    RB = calloc((size_t)nb * CW + 1, sizeof(uint64_t));
    SZB = calloc((size_t)(nb + 1) * CW + 1, sizeof(uint64_t));
    for (int i = 0; i < nm; i++) SZB[(long)__builtin_popcount(mk[i]) * CW + i / 64] |= 1ULL << (i % 64);
    for (int i = 0; i < nm; i++) for (uint32_t q = mk[i]; q; q &= q - 1) RB[(long)__builtin_ctz(q) * CW + i / 64] |= 1ULL << (i % 64);
    wc_tri_on = TRIW && CW <= MAXW_TRI && nb + 1 <= 20;
    /* pair bits for the A-degree checks: with the kept planes pb_get / dg_bits read them directly (as the triple path
     * does), so PB (nm^2 bytes) is built only without planes. 2026-12-01: it was built in both cases -- 4.4 GB on a
     * 66,600-row classical (3,6) side, an unchecked malloc that segfaulted under ulimit -v (R(4,6) pilot). */
    if (DEGA && !wc_tri_on && !wc_planes && wc_pairbad) {
        PB = malloc((size_t)nm * nm + 1);
        if (!PB) { fprintf(stderr, "pool_filter: out of memory for the pair bits (%ld rows)\n", (long)nm); exit(4); }
        wc_fill_pb(); }
    if (wc_tri_on) {
        if (TRI_SL && TRI_ALLOC_BITS != TRI_BITS) { free(TRI_SL); TRI_SL = 0; TF_CAP = 0; }
        if (!TRI_SL) { TRI_SL = hp_alloc((1UL << TRI_BITS) * sizeof(struct tri_slot), 1); TRI_ALLOC_BITS = TRI_BITS; }
        if (QUADW && !QM_SL) { QM_SL = calloc(1UL << QM_HB, sizeof(struct quad_slot)); }
        if (TF_CAP < (long)CW << TRI_BITS) { free(TF_BITS); TF_CAP = (long)CW << TRI_BITS; TF_BITS = hp_alloc(8 * TF_CAP, 0); }
        tri_prep(); if (!wc_planes) { PB = malloc((size_t)nm * nm + 1);
            if (!PB) { fprintf(stderr, "pool_filter: out of memory for the pair bits (%ld rows)\n", (long)nm); exit(4); }
            wc_fill_pb(); }   /* planes: pb_get reads them (cheaper than building PB, even with --quad-window) */
        PBS = calloc((size_t)nm * 2 * CW + 1, sizeof(uint64_t));
        if (wc_planes) {   /* PBS row (a, pp) = the rows b2 whose pair with a is allowed with edge pp: NOT plane pp, per word */
            for (int a = 0; a < nm; a++) for (int pp = 0; pp < 2; pp++) { const uint64_t *r = wc_planes + (size_t)pp * nm * CW + (size_t)a * CW;
                uint64_t *o = PBS + ((long)a * 2 + pp) * CW; for (int w = 0; w < CW; w++) o[w] = ~r[w]; o[CW - 1] &= lastw; }
        } else
        for (int a = 0; a < nm; a++) for (int b2 = 0; b2 < nm; b2++) { int lo = a < b2 ? a : b2, hi = a < b2 ? b2 : a; int bits = PB[(long)lo * nm + hi];
            for (int pp = 0; pp < 2; pp++) if (bits >> pp & 1) PBS[((long)a * 2 + pp) * CW + b2 / 64] |= 1ULL << (b2 % 64); }
    }
    wc_tbl = 1;
}
/* one window: 1 PASS, 0 PRUNE, -1 UNKNOWN; with use_prefilter the capacity pre-filter runs first (counted) */
/* wc_stage: what decided the last wc_window call that returned PRUNE -- 'B' an empty column range, 'C' the capacity
 * pre-filter, 'S' the root structure check, 'R' the search (the generator's --window-log-compact stage letters) */
static KC_TLS char wc_stage = 'R';
/* the estimate after an UNKNOWN (see above search2); wc_est_last = mean summed path weight over wc_probes probes */
static void wc_estimate(int T) {
    long nodes0 = nodes; double sum = 0;
    wc_rng = 0x9E3779B97F4A7C15ULL ^ ((uint64_t)nm * 1000003u) ^ ((uint64_t)T << 40) ^ ((uint64_t)nb << 48); if (!wc_rng) wc_rng = 1;
    wc_probe = 1;
    for (long p = 0; p < wc_probes; p++) {
        nodes = 0; TDEP = 0; DG_N = DG_EF = DG_EP = 0; wc_pw = 1; wc_est = 0;
        search2(wc_C0, T, 0); sum += wc_est;
    }
    wc_probe = 0; nodes = nodes0; wc_est_last = wc_probes > 0 ? sum / wc_probes : -1;
}
static int wc_window(int T, int LO, int HI, int use_prefilter) {
    wc_stage = 'B';
    if (wc_bounds(T, LO, HI)) return 0;
    wc_stage = 'C';
    if (use_prefilter && PREFILTER) { pre_tests++; if (prefilter()) { pre_pruned++; return 0; } }
    if (!wc_tbl) wc_tables();
    nodes = 0; TDEP = 0; DG_N = DG_EF = DG_EP = 0;
    wc_stage = 'S';
    wc_sr_char = (SRSTATS || STRUCTROOT) && wc_tri_on ? struct_root(T) : '-';
    if (STRUCTROOT && wc_sr_char == 'F') return 0;
    wc_stage = 'R';
    { long need = (long)(T + 2) * 3 * (CW ? CW : 1); if (S2CAP < need) { free(S2B); S2B = malloc(8 * need); S2CAP = need; } }
    wc_est_last = -1;
    const uint64_t *C0 = wc_C0;
    if (POSDEG) {   /* row-size cut: a position's row has |M| = deg - 1 - deg_A with deg in [LO, HI], deg_A in [PD_LO, PD_HI] */
        static KC_TLS uint64_t *pd_c = 0; static KC_TLS long pd_cap = 0;
        if (pd_cap < CW + 1) { free(pd_c); pd_c = calloc(CW + 1, sizeof(uint64_t)); pd_cap = CW + 1; }
        int slo = LO - 1 - PD_HI, shi = HI - 1 - PD_LO; if (slo < 0) slo = 0; if (shi > nb) shi = nb;
        for (int w = 0; w < CW; w++) { uint64_t x = 0; for (int s = slo; s <= shi; s++) x |= SZB[(long)s * CW + w]; pd_c[w] = x & wc_C0[w]; }
        long kept = 0; for (int w = 0; w < CW; w++) kept += __builtin_popcountll(pd_c[w]);
        pd_rows_cut += nm - kept; pd_windows++;
        C0 = pd_c; }
    int r = search2((uint64_t *)C0, T, 0);
    if (r == -1 && wc_progress) wc_estimate(T);
    return r;
}
#endif
