/* triple_kappa -- kappa refined by triples (exploratory, 2026-10-04).
 *
 * kappa(B) is a maximum-weight clique of the PAIRWISE compatibility graph of B's depth-0 rows. In a real
 * witness all rows coexist at once, so every three of them must too: kappa3(B) = the largest multiset of
 * rows (each row m at most mu(m) times) in which every pair is compatible AND every triple is jointly
 * realisable (B + u + a1 + a2 + a3 clean, K_OMEGA-free, I_ALPHA-free for some choice of the three edges
 * among the a's). kappa3 <= kappa, and deg(u) <= kappa3(non-N(u)) by the same argument as the lemma.
 *
 * Input: mask-list lines "<g6> <mask> ..." (glue --depth0-list). --complement-input as in pool_filter
 * (A-side lists -> kappa'). Output: "<g6> masks=n kappa=K kappa3=K3[+] nodes=N".
 * --quads: also require every four rows to be jointly realisable (64 choices of the six edges among the
 * four new vertices) -> kappa4 <= kappa3 (printed as kappa4=). Quadruples cached in a 4M-entry hash table
 * (assumes far fewer distinct quadruples are visited per graph).
 * --mu-cap C (default 14): cap on a row's multiplicity mu. A cap below the true mu can only lower the result,
 * so a capped value is still a lower bound for the uncapped one (useful at small orders, where the mu search is slow).
 * --target T: decision mode "kappa3 (kappa4) >= T?" for pruning. Pairs first: a completed pairs search below T
 * discards (kappa3 <= kappa). Both searches start at T - 1 and stop at the first T rows; a node-limit hit keeps.
 * mu cap raised to >= T. Line: "<g6> masks=n target=T result=keep|discard via=found|limit|pairs|triples|quads ...".
 * Worker mode: HIST keys 0 = discard, 1 = keep; full lines only for kept graphs.
 * Usage: triple_kappa --omega W --alpha A [--maxreg M] [--complement-input] [--node-limit N] [--quads] [--mu-cap C] < lists */
#define KC_TLS
#include "kappa_core.h"

static int CI = 0, QUADS = 0;   /* --quads: also require every four rows to be jointly realisable (kappa4) */
static long TNODES, TLIMIT = 20000000;
static int nv; static int *row;          /* expanded vertices: row index (copies of self-compatible rows) */
static uint8_t *tri;                     /* triple cache nv^3: 0 unknown, 1 ok, 2 bad */
static uint64_t *pad; static int PW;     /* pair adjacency over expanded vertices */

static int triple_ok_rows(uint32_t m1, uint32_t m2, uint32_t m3) {
    int u = nb, a1 = nb + 1, a2 = nb + 2, a3 = nb + 3;
    for (int e = 0; e < 8; e++) {
        uint32_t g[KC_MAXN + 8]; memcpy(g, Bg, sizeof(uint32_t) * nb);
        g[u] = (1u << a1) | (1u << a2) | (1u << a3);
        uint32_t ms[3] = {m1, m2, m3}; int as[3] = {a1, a2, a3};
        for (int t = 0; t < 3; t++) {
            g[as[t]] = ms[t] | (1u << u);
            for (int v = 0; v < nb; v++) if (ms[t] >> v & 1) g[v] |= 1u << as[t];
        }
        if (e & 1) { g[a1] |= 1u << a2; g[a2] |= 1u << a1; }
        if (e & 2) { g[a1] |= 1u << a3; g[a3] |= 1u << a1; }
        if (e & 4) { g[a2] |= 1u << a3; g[a3] |= 1u << a2; }
        /* B + u is clean, so every bad set contains an a: check those through a3, then a2 (without a3),
         * then a1 (without a2, a3) -- vertices beyond n are ignored by bad_containing. */
        if (!bad_containing(g, nb + 4, 1u << a3) && !bad_containing(g, nb + 3, 1u << a2) &&
            !bad_containing(g, nb + 2, 1u << a1)) return 1;
    }
    return 0;
}
static int triple_ok(int x, int y, int z) {
    int s[3] = {x, y, z};
    for (int i = 0; i < 2; i++) for (int j = 0; j < 2 - i; j++) if (s[j] > s[j + 1]) { int t = s[j]; s[j] = s[j + 1]; s[j + 1] = t; }
    long id = ((long)s[0] * nv + s[1]) * nv + s[2];
    if (!tri[id]) tri[id] = triple_ok_rows(mk[row[s[0]]], mk[row[s[1]]], mk[row[s[2]]]) ? 1 : 2;
    return tri[id] == 1;
}
/* four rows: B + u + a1..a4 for some choice of the six edges among the a's */
static int quad_ok_rows(uint32_t m1, uint32_t m2, uint32_t m3, uint32_t m4) {
    int u = nb, a[4] = {nb + 1, nb + 2, nb + 3, nb + 4}; uint32_t ms[4] = {m1, m2, m3, m4};
    int pi[6] = {0, 0, 0, 1, 1, 2}, pj[6] = {1, 2, 3, 2, 3, 3};
    for (int e = 0; e < 64; e++) {
        uint32_t g[KC_MAXN + 8]; memcpy(g, Bg, sizeof(uint32_t) * nb);
        g[u] = 0;
        for (int t = 0; t < 4; t++) {
            g[u] |= 1u << a[t];
            g[a[t]] = ms[t] | (1u << u);
            for (int v = 0; v < nb; v++) if (ms[t] >> v & 1) g[v] |= 1u << a[t];
        }
        for (int q = 0; q < 6; q++) if (e >> q & 1) { g[a[pi[q]]] |= 1u << a[pj[q]]; g[a[pj[q]]] |= 1u << a[pi[q]]; }
        if (!bad_containing(g, nb + 5, 1u << a[3]) && !bad_containing(g, nb + 4, 1u << a[2]) &&
            !bad_containing(g, nb + 3, 1u << a[1]) && !bad_containing(g, nb + 2, 1u << a[0])) return 1;
    }
    return 0;
}
/* small open-addressing cache for quadruples (key: sorted 4-tuple of expanded vertices) */
static uint64_t *qk; static uint8_t *qv; static long qcap;
static int quad_ok(int w, int x, int y, int z) {
    int s4[4] = {w, x, y, z};
    for (int i = 0; i < 4; i++) for (int j = 0; j < 3 - i; j++) if (s4[j] > s4[j + 1]) { int t = s4[j]; s4[j] = s4[j + 1]; s4[j + 1] = t; }
    uint64_t key = ((((uint64_t)s4[0] * 1024 + s4[1]) * 1024 + s4[2]) * 1024 + s4[3]) + 1;
    long h = (long)((key * 0x9E3779B97F4A7C15ULL) >> 20) & (qcap - 1);
    while (qk[h] && qk[h] != key) h = (h + 1) & (qcap - 1);
    if (!qk[h]) { qk[h] = key; qv[h] = quad_ok_rows(mk[row[s4[0]]], mk[row[s4[1]]], mk[row[s4[2]]], mk[row[s4[3]]]) ? 1 : 2; }
    return qv[h] == 1;
}
static int TARGET = 0;   /* --target T: decision mode, see main() */
static int best3; static int *cur, ncur;   /* cur: one slot per expanded vertex (was a fixed 64) */
static void clique3(int *cand, int nc) {
    if (ncur > best3) best3 = ncur;
    if (TARGET && best3 >= TARGET) return;
    if (++TNODES > TLIMIT) return;
    for (int i = 0; i < nc; i++) {
        if (ncur + (nc - i) <= best3) return;
        int c = cand[i], ok = 1;
        for (int p = 0; p < ncur && ok; p++) for (int q = p + 1; q < ncur && ok; q++) if (!triple_ok(c, cur[p], cur[q])) ok = 0;
        if (QUADS) for (int p = 0; p < ncur && ok; p++) for (int q = p + 1; q < ncur && ok; q++)
            for (int r = q + 1; r < ncur && ok; r++) if (!quad_ok(c, cur[p], cur[q], cur[r])) ok = 0;
        if (!ok) continue;
        int *nx = malloc(sizeof(int) * (nc ? nc : 1)), nn = 0;
        for (int j = i + 1; j < nc; j++) if (pad[(long)c * PW + (cand[j] >> 6)] >> (cand[j] & 63) & 1) nx[nn++] = cand[j];
        cur[ncur++] = c; clique3(nx, nn); ncur--; free(nx);
        if (TARGET && best3 >= TARGET) return;
    }
}
static int read_g6(const char *s, uint32_t *adj) {
    int n = s[0] - 63; memset(adj, 0, sizeof(uint32_t) * KC_MAXN);
    int bp = 0; const char *p = s + 1;
    for (int j = 1; j < n; j++) for (int i = 0; i < j; i++) {
        if (((p[bp / 6] - 63) >> (5 - bp % 6)) & 1) { adj[i] |= 1u << j; adj[j] |= 1u << i; }
        bp++;
    }
    return n;
}
int main(int argc, char **argv) {
    KMAXREG = 1 << 20; MUCAP = 14;
    /* Worker mode (coord.py/worker.py convention, as pool_filter's):
     *   triple_kappa <k> <input> <output_base> [options] [--report-min R]
     * writes <output_base>.g6: full lines only for graphs with kappa3 (kappa4) >= R or a node-limit hit,
     * then "HIST <order> <k3>:<count> ..." over every graph of the batch, COUNT <order> <lines>, DONE <graphs>.
     * Files: only <input> and <output_base>.g6 (worker.py keeps both in its own tmp/). */
    int first = 1, worker = 0, report_min = 1 << 30; FILE *in = stdin, *out = stdout; char outpath[4096];
    if (argc >= 4 && argv[1][0] >= '0' && argv[1][0] <= '9' && argv[2][0] != '-' && argv[3][0] != '-') {
        worker = 1; MINREG = atoi(argv[1]);
        in = fopen(argv[2], "r"); if (!in) { fprintf(stderr, "cannot open %s\n", argv[2]); return 1; }
        snprintf(outpath, sizeof outpath, "%s.g6", argv[3]);
        out = fopen(outpath, "w"); if (!out) { fprintf(stderr, "cannot write %s\n", outpath); return 1; }
        first = 4;
    }
    long hist[64] = {0}, processed = 0, written = 0; int horder = 0;
    for (int i = first; i < argc; i++) {
        if (!strcmp(argv[i], "--omega")) OMEGA = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--alpha")) ALPHA = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--maxreg")) KMAXREG = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--complement-input")) CI = 1;
        else if (!strcmp(argv[i], "--node-limit")) TLIMIT = atol(argv[++i]);
        else if (!strcmp(argv[i], "--quads")) QUADS = 1;
        else if (!strcmp(argv[i], "--mu-cap")) MUCAP = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--target")) TARGET = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--report-min")) report_min = atoi(argv[++i]);
        else { fprintf(stderr, "bad arg %s\n", argv[i]); return 1; }
    }
    if (!OMEGA || !ALPHA) { fprintf(stderr, "need --omega --alpha\n"); return 1; }
    static char line[1 << 20]; long lineno = 0;
    while (fgets(line, sizeof line, in)) {
        lineno++;
        if (!strncmp(line, "COUNT", 5) || !strncmp(line, "DONE", 4)) continue;
        char *tok = strtok(line, " \n"); if (!tok) continue;
        { const char *why; if (g6_check(tok, KC_MAXN, &why) < 0) {   /* every input g6 validated (2026-10-29) */
            fprintf(stderr, "triple_kappa: input line %ld: bad g6 '%.80s': %s\n", lineno, tok, why); return 1; } }
        char g6[64]; strncpy(g6, tok, 63); g6[63] = 0;
        nb = read_g6(g6, Bg);
        int cap = 1024; mk = malloc(sizeof(uint32_t) * cap); nm = 0;
        while ((tok = strtok(NULL, " \n"))) { if (nm == cap) { cap *= 2; mk = realloc(mk, sizeof(uint32_t) * cap); } mk[nm++] = (uint32_t)strtoul(tok, 0, 10); }
        if (CI) {
            uint32_t full = (1u << nb) - 1;
            for (int v = 0; v < nb; v++) Bg[v] = ~Bg[v] & full & ~(1u << v);
            for (int q = 0; q < nm; q++) mk[q] = ~mk[q] & full;
        }
        long idn = (long)nm * nm; pl = malloc(idn ? idn : 1); memset(pl, 0xFF, idn ? idn : 1); built = 0;
        NODE_LIMIT = 50000000;
        if (TARGET && MUCAP < TARGET) MUCAP = TARGET;   /* a capped mu could only lower kappa: with cap >= T a row at the
                                                          cap alone reaches T, so a discard never rests on a capped mu */
        KC_TARGET = TARGET;
        int so, k = nm ? kappa(&so) : 0, klim = nodes > NODE_LIMIT;
        if (TARGET && k < TARGET && !klim) {   /* pairs alone prove kappa < T, hence kappa3/kappa4 < T: discard */
            if (!worker) fprintf(out, "%s masks=%d target=%d result=discard via=pairs nodes=%ld\n", g6, nm, TARGET, nodes);
            if (!worker) fflush(out);
            processed++; horder = nb; hist[0]++; free(pl); free(mk); continue;
        }
        /* expanded vertices */
        nv = 0; row = malloc(sizeof(int) * (size_t)(nm * (MUCAP > 2 ? MUCAP : 2) + 1));   /* each row <= max(mu, 2) copies (was nm * 4) */
        for (int i = 0; i < nm; i++) {
            int c = 1;
            if (compat(i, i)) { c = mu_of(mk[i]); if (c < 2) c = 2; }
            for (int t = 0; t < c; t++) row[nv++] = i;
        }
        PW = (nv + 63) / 64; pad = calloc((size_t)nv * PW, sizeof(uint64_t));
        for (int x = 0; x < nv; x++) for (int y = x + 1; y < nv; y++)
            if (row[x] == row[y] || compat(row[x], row[y])) { pad[(long)x * PW + (y >> 6)] |= 1ULL << (y & 63); pad[(long)y * PW + (x >> 6)] |= 1ULL << (x & 63); }
        tri = calloc((size_t)nv * nv * nv, 1);
        int *cand = malloc(sizeof(int) * (size_t)(nv > 0 ? nv : 1)); for (int i = 0; i < nv; i++) cand[i] = i;
        {   /* try expanded vertices with the most pair-compatible partners first (stable; order only, the answer is
             * unchanged): large sets are found early, which makes --target keeps fast and raises the bound sooner */
            int *deg = calloc((size_t)(nv > 0 ? nv : 1), sizeof(int));
            for (int x = 0; x < nv; x++) for (int w = 0; w < PW; w++) deg[x] += __builtin_popcountll(pad[(long)x * PW + w]);
            for (int i = 1; i < nv; i++) { int c = cand[i], q = i; while (q > 0 && deg[cand[q - 1]] < deg[c]) { cand[q] = cand[q - 1]; q--; } cand[q] = c; }
            free(deg);
        }
        cur = malloc(sizeof(int) * (size_t)(nv + 1));
        if (QUADS && nv >= 1024) { fprintf(stderr, "%s: %d expanded vertices, quad cache key needs < 1024\n", g6, nv); return 1; }
        if (QUADS) { qcap = 1 << 22; qk = calloc(qcap, sizeof *qk); qv = calloc(qcap, 1); }
        best3 = TARGET ? TARGET - 1 : 0; ncur = 0; TNODES = 0; clique3(cand, nv);
        if (QUADS) { free(qk); free(qv); }
        free(cur);
        int lim = TNODES > TLIMIT;
        if (TARGET) {   /* keep: found T rows, or undecided (a node limit hit); discard only on a completed search */
            int keep = best3 >= TARGET || lim || klim;
            const char *via = best3 >= TARGET ? "found" : (lim || klim) ? "limit" : QUADS ? "quads" : "triples";
            if (!worker || keep)
                fprintf(out, "%s masks=%d target=%d result=%s via=%s nodes=%ld tnodes=%ld\n", g6, nm, TARGET, keep ? "keep" : "discard", via, nodes, TNODES);
            if (keep) written++;
            if (!worker) fflush(out);
            processed++; horder = nb; hist[keep]++;
            free(cand); free(tri); free(pad); free(row); free(pl); free(mk);
            continue;
        }
        if (!worker || best3 >= report_min || lim) {
            fprintf(out, "%s masks=%d kappa=%d%s %s=%d%s nodes=%ld\n", g6, nm, k, klim ? "+" : "", QUADS ? "kappa4" : "kappa3", best3, lim ? "+" : "", TNODES);
            written++;
        }
        if (!worker) fflush(out);
        processed++; horder = nb; hist[best3 < 63 ? best3 : 63]++;
        free(cand); free(tri); free(pad); free(row); free(pl); free(mk);
    }
    if (worker) {
        fprintf(out, "HIST %d", horder);
        for (int k = 0; k < 64; k++) if (hist[k]) fprintf(out, " %d:%ld", k, hist[k]);
        fprintf(out, "\n"); written++;
        fprintf(out, "COUNT %d %ld\n", horder, written);
        fprintf(out, "DONE %ld\n", processed);
        fclose(out); fclose(in);
    }
    return 0;
}
