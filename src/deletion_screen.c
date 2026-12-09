/* deletion_screen -- scripts/deletion_screen.py in C, with an early exit and a shared pass table (2026-10-11).
 *
 * Keeps exactly the order-n POOL graphs ALL of whose one-vertex deletions are in the PASS set (order n - 1), as
 * deletion_screen.py does (see its header for why the screen is sound). Two differences, neither changing the result:
 *   - each deletion is canonicalised in-process (nauty() with the process's own workspace; single-threaded -- P
 *     processes, never threads) and looked up at once; a graph is dropped at its first deletion missing from the pass
 *     set (almost every graph fails on its first or second);
 *   - the pass set can be written once as a table file (--build) that several processes mmap: the operating system
 *     keeps one copy in memory however many processes read it.
 * Canonical forms: nauty's (not necessarily labelg's labelling -- both sides use this program's, so it does not
 * matter). Key of a canonical graph on m vertices: its upper triangle packed into 64 bits when m(m-1)/2 <= 63 (m <= 11:
 * exact), else a 64-bit hash of its rows -- a collision can only make a deletion look like it passed, i.e. keep a graph
 * that should go, never the reverse, so the screen stays sound.
 * Input lines: the first token is the g6; POOL lines are written out whole, in input order; empty lines are skipped;
 * PASS lines containing "result=PRUNE" are skipped (a pool_filter .win file can be given, as for the Python script).
 * Mixed orders in either file are an error.
 *
 * Usage: deletion_screen --build PASS TABLE                      write the table file
 *        deletion_screen [--range K/P] [--out FILE] POOL TABLE   screen (POOL '-' = stdin); TABLE from --build
 *        deletion_screen [--range K/P] [--out FILE] --pass PASS POOL   build the table in memory instead
 * --range K/P (0 <= K < P): only the lines starting in the K-th of P equal byte ranges of POOL (a regular file), so P
 * processes split a large pool without copying it; the P outputs concatenated in K order = the whole run's output.
 * stderr: "deletion_screen: pass set N, pool M (order n), kept K" (the Python script's summary line). */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include "nauty.h"

#define MAXV 32
static const char MAGIC[8] = { 'D', 'S', 'C', 'R', 'T', 'B', 'L', '1' };
typedef struct { char magic[8]; uint32_t order, pad; uint64_t nslots, count; } Header;

static void die(const char *msg, const char *arg) { fprintf(stderr, "deletion_screen: %s%s\n", msg, arg ? arg : ""); exit(2); }

/* g6 -> adjacency rows (bit j of a[i]); returns n, or -1 if the token is not a valid g6 string */
static int g6_decode(const char *s, size_t len, uint32_t *a) {
    if (len < 1 || s[0] < 63 || s[0] > 63 + MAXV) return -1;
    int n = s[0] - 63; size_t need = 1 + ((size_t)n * (n - 1) / 2 + 5) / 6;
    if (len != need) return -1;
    memset(a, 0, sizeof(uint32_t) * n);
    int k = 0;
    for (int j = 1; j < n; j++) for (int i = 0; i < j; i++, k++) {
        int c = s[1 + k / 6] - 63;
        if (c < 0 || c > 63) return -1;
        if (c >> (5 - k % 6) & 1) { a[i] |= 1u << j; a[j] |= 1u << i; }
    }
    return n;
}

static uint64_t mix(uint64_t x) { x ^= x >> 33; x *= 0xff51afd7ed558ccdULL; x ^= x >> 33; x *= 0xc4ceb9fe1a85ec53ULL; x ^= x >> 33; return x; }

/* key of the canonical form of the graph on the vertices of mask V (rows a) */
static uint64_t canon_key(const uint32_t *a, int n, uint32_t V) {
    int idx[MAXV], vs[MAXV], m = 0;
    for (int v = 0; v < n; v++) if (V >> v & 1) { idx[v] = m; vs[m++] = v; }
    int M = SETWORDSNEEDED(m);
    graph g[MAXV * 2], cg[MAXV * 2]; int lab[MAXV], ptn[MAXV], orbits[MAXV];
    static DEFAULTOPTIONS_GRAPH(options); statsblk stats;
    options.getcanon = TRUE;
    EMPTYGRAPH(g, M, m);
    for (int x = 0; x < m; x++) for (uint32_t w = a[vs[x]] & V; w; w &= w - 1) ADDELEMENT(GRAPHROW(g, x, M), idx[__builtin_ctz(w)]);
    static setword workspace[160 * MAXV * 2];  /* single-threaded: one workspace for the process */
    nauty(g, lab, ptn, NULL, orbits, &options, &stats, workspace, 160 * MAXV * 2, M, m, cg);
    uint64_t key = 0;
    if (m * (m - 1) / 2 <= 63) {
        int k = 0;
        for (int j = 1; j < m; j++) for (int i = 0; i < j; i++, k++) if (ISELEMENT(GRAPHROW(cg, i, M), j)) key |= 1ULL << k;
    } else {
        key = 0x9e3779b97f4a7c15ULL * (uint64_t)m;
        for (int i = 0; i < m; i++) {
            uint64_t row = 0;
            for (int j = 0; j < m; j++) if (ISELEMENT(GRAPHROW(cg, i, M), j)) row |= 1ULL << j;
            key = mix(key ^ row ^ ((uint64_t)i << 40));
        }
    }
    return key | 1ULL << 63;     /* never 0 = empty slot */
}

/* open addressing, linear probing; nslots a power of two */
static uint64_t *T; static uint64_t NS, CNT; static uint32_t ORDER;
static int t_has(uint64_t k) {
    for (uint64_t h = mix(k) & (NS - 1);; h = (h + 1) & (NS - 1)) { if (T[h] == k) return 1; if (!T[h]) return 0; }
}
static void t_add(uint64_t k) {
    for (uint64_t h = mix(k) & (NS - 1);; h = (h + 1) & (NS - 1)) { if (T[h] == k) return; if (!T[h]) { T[h] = k; CNT++; return; } }
}

/* first token of a line: start and length */
static int first_token(const char *line, const char **s, size_t *len) {
    const char *p = line; while (*p == ' ' || *p == '\t') p++;
    const char *q = p; while (*q && *q != ' ' && *q != '\t' && *q != '\n' && *q != '\r') q++;
    *s = p; *len = q - p; return q > p;
}

static void build_table(const char *passfile) {
    FILE *f = fopen(passfile, "r"); if (!f) die("cannot read ", passfile);
    uint64_t *keys = NULL; size_t nk = 0, cap = 0; char *line = NULL; size_t lc = 0; uint32_t a[MAXV];
    ORDER = 0;
    while (getline(&line, &lc, f) > 0) {
        const char *s; size_t len;
        if (!first_token(line, &s, &len) || strstr(line, "result=PRUNE")) continue;
        int n = g6_decode(s, len, a);
        if (n < 0) die("not a g6 line in the pass set: ", line);
        if (!ORDER) ORDER = n; else if ((uint32_t)n != ORDER) die("mixed orders in the pass set", NULL);
        if (nk == cap) { cap = cap ? 2 * cap : 1 << 20; keys = realloc(keys, cap * sizeof *keys); if (!keys) die("out of memory", NULL); }
        keys[nk++] = canon_key(a, n, n == 32 ? 0xffffffffu : (1u << n) - 1);
    }
    fclose(f); free(line);
    for (NS = 1024; NS < 2 * nk; NS <<= 1) ;
    T = calloc(NS, sizeof *T); if (!T) die("out of memory", NULL);
    CNT = 0; for (size_t i = 0; i < nk; i++) t_add(keys[i]);
    free(keys);
}

static void write_table(const char *path) {
    char tmp[4096]; snprintf(tmp, sizeof tmp, "%s.tmp", path);
    FILE *f = fopen(tmp, "wb"); if (!f) die("cannot write ", tmp);
    Header h; memcpy(h.magic, MAGIC, 8); h.order = ORDER; h.pad = 0; h.nslots = NS; h.count = CNT;
    if (fwrite(&h, sizeof h, 1, f) != 1 || fwrite(T, sizeof *T, NS, f) != NS || fclose(f)) die("write failed: ", tmp);
    if (rename(tmp, path)) die("cannot rename to ", path);
}

static void map_table(const char *path) {
    int fd = open(path, O_RDONLY); if (fd < 0) die("cannot read ", path);
    struct stat st; fstat(fd, &st);
    if ((size_t)st.st_size < sizeof(Header)) die("not a table file: ", path);
    void *p = mmap(NULL, st.st_size, PROT_READ, MAP_SHARED, fd, 0); if (p == MAP_FAILED) die("mmap failed: ", path);
    close(fd);
    const Header *h = p;
    if (memcmp(h->magic, MAGIC, 8) || (size_t)st.st_size != sizeof(Header) + h->nslots * sizeof(uint64_t)
        || !h->nslots || (h->nslots & (h->nslots - 1))) die("not a table file (or truncated): ", path);
    ORDER = h->order; NS = h->nslots; CNT = h->count; T = (uint64_t *)((char *)p + sizeof(Header));
}

int main(int argc, char **argv) {
    const char *out = NULL, *pass = NULL; int rk = 0, rp = 1, ai = 1;
    if (argc >= 4 && !strcmp(argv[1], "--build")) {
        build_table(argv[2]); write_table(argv[3]);
        fprintf(stderr, "deletion_screen: pass set %llu (order %u) -> %s (%llu slots)\n", (unsigned long long)CNT, ORDER, argv[3], (unsigned long long)NS);
        return 0;
    }
    for (; ai < argc && argv[ai][0] == '-' && argv[ai][1]; ai++) {
        if (!strcmp(argv[ai], "--out") && ai + 1 < argc) out = argv[++ai];
        else if (!strcmp(argv[ai], "--pass") && ai + 1 < argc) pass = argv[++ai];
        else if (!strcmp(argv[ai], "--range") && ai + 1 < argc) {
            if (sscanf(argv[++ai], "%d/%d", &rk, &rp) != 2 || rp < 1 || rk < 0 || rk >= rp) die("bad --range ", argv[ai]);
        } else die("unknown option ", argv[ai]);
    }
    if (argc - ai != (pass ? 1 : 2)) {
        fprintf(stderr, "usage: deletion_screen --build PASS TABLE\n"
                        "       deletion_screen [--range K/P] [--out FILE] POOL TABLE\n"
                        "       deletion_screen [--range K/P] [--out FILE] --pass PASS POOL\n");
        return 2;
    }
    const char *pool = argv[ai];
    if (pass) build_table(pass); else map_table(argv[ai + 1]);

    FILE *fin = strcmp(pool, "-") ? fopen(pool, "r") : stdin; if (!fin) die("cannot read ", pool);
    long long end = -1;                      /* --range: lines starting in [start, end) */
    if (rp > 1) {
        if (fin == stdin) die("--range needs a regular file", NULL);
        struct stat st; fstat(fileno(fin), &st);
        long long sz = st.st_size, start = sz * rk / rp; end = sz * (rk + 1) / rp;
        if (start > 0) {                     /* the line containing byte start - 1 belongs to the previous range */
            fseeko(fin, start - 1, SEEK_SET); int c; while ((c = getc(fin)) != EOF && c != '\n') ;
        }
    }
    FILE *fout = out ? fopen(out, "w") : stdout; if (!fout) die("cannot write ", out);
    char *line = NULL; size_t lc = 0; ssize_t ll; uint32_t a[MAXV]; int order = 0;
    long long seen = 0, kept = 0;
    while ((end < 0 || ftello(fin) < end) && (ll = getline(&line, &lc, fin)) > 0) {
        const char *s; size_t len;
        if (!first_token(line, &s, &len)) continue;
        int n = g6_decode(s, len, a);
        if (n < 0) die("not a g6 line in the pool: ", line);
        if (!order) order = n; else if (n != order) die("mixed orders in the pool", NULL);
        seen++;
        if (CNT == 0 || (uint32_t)(n - 1) != ORDER) continue;   /* nothing passes (an empty set, or another order) */
        uint32_t all = n == 32 ? 0xffffffffu : (1u << n) - 1; int ok = 1;
        for (int v = 0; v < n && ok; v++) ok = t_has(canon_key(a, n, all & ~(1u << v)));
        if (ok) { fputs(line, fout); if (line[ll - 1] != '\n') fputc('\n', fout); kept++; }
    }
    if (ferror(fin)) die("read error on ", pool);
    if (fflush(fout) || (out && fclose(fout))) die("write failed: ", out ? out : "stdout");
    char os[16]; if (order) snprintf(os, sizeof os, "%d", order); else strcpy(os, "None");
    fprintf(stderr, "deletion_screen: pass set %llu, pool %lld (order %s), kept %lld\n", (unsigned long long)CNT, seen, os, kept);
    return 0;
}
