/* canon_parent_filter.c (2026-12-05, D14c; the user: "build it") -- canonical-parent acceptance for one-vertex extensions.
 *
 * Reads g6 children on stdin, all of one order n (2..64). Each child is a parent (its first n-1 vertices, labels as
 * given) plus a new last vertex n-1, as written by extend_graphs --no-complement-pruning (children of one parent are
 * consecutive). A child is ACCEPTED iff
 *   (1) its new vertex n-1 lies in the same Aut(child)-orbit as lab[n-1], the vertex nauty's canonical labelling puts
 *       last (densenauty, default partition, getcanon) -- the canonical deletion is then the new vertex, up to automorphism;
 *   (2) its canonical form has not been accepted before for the same parent (two extensions of one parent by
 *       neighbourhoods in one Aut(parent)-orbit give isomorphic children; both pass (1)).
 * If the parents are pairwise non-isomorphic and every clean child of each is given, the accepted children are exactly
 * one per isomorphism class of the clean order-n graphs whose canonical deletion is clean -- for a hereditary family
 * (eq6_4_6 etc.) every class once. Accepted children are written as read (original labelling).
 * stderr: "canon_parent_filter: in=<n> accepted=<a> orbit_rejected=<r> dup=<d> parents=<p>".
 * Test mutants (tests only): --mutant-no-orbit (accept iff vertex n-1 == lab[n-1] exactly, not its orbit),
 * --mutant-no-dedup (skip (2)). Exit 1 on a malformed line, mixed orders or n > 64. Uses nauty only (no rangeki code).
 * Build: make bin/canon_parent_filter. Test: tests/test_canon_chain.sh.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "gtools.h"

#define MAXL 64

int main(int argc, char **argv) {
    int mut_orbit = 0, mut_dedup = 0;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--mutant-no-orbit")) mut_orbit = 1;
        else if (!strcmp(argv[i], "--mutant-no-dedup")) mut_dedup = 1;
        else { fprintf(stderr, "usage: canon_parent_filter [--mutant-no-orbit] [--mutant-no-dedup] < children.g6\n"); return 2; }
    }
    char *line = NULL; size_t cap = 0; ssize_t len;
    long long nin = 0, nacc = 0, nrej = 0, ndup = 0, npar = 0;
    int n0 = -1;
    graph g[MAXL], h[MAXL], cg[MAXL];
    int lab[MAXL], ptn[MAXL], orbits[MAXL];
    char prevpar[512] = "";
    if (WORDSIZE < MAXL) { fprintf(stderr, "canon_parent_filter: needs nauty WORDSIZE 64 (have %d)\n", WORDSIZE); return 1; }
    /* canonical strings accepted for the current parent */
    int nseen = 0, capseen = 0; char **seen = NULL;
    DEFAULTOPTIONS_GRAPH(options); statsblk stats;
    options.getcanon = TRUE;
    while ((len = getline(&line, &cap, stdin)) > 0) {
        while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r')) line[--len] = 0;
        if (len == 0) continue;
        int n = graphsize(line);
        if (n < 2 || n > MAXL) { fprintf(stderr, "canon_parent_filter: bad order %d at line %lld\n", n, nin + 1); return 1; }
        if (n0 < 0) n0 = n;
        else if (n != n0) { fprintf(stderr, "canon_parent_filter: mixed orders %d / %d at line %lld\n", n0, n, nin + 1); return 1; }
        if ((size_t)len != (size_t)G6LEN(n)) { fprintf(stderr, "canon_parent_filter: malformed g6 at line %lld\n", nin + 1); return 1; }
        nin++;
        int m = 1;
        stringtograph(line, g, m);
        /* parent key: the first n-1 vertices */
        for (int i = 0; i < n - 1; i++) { h[i] = g[i]; DELELEMENT(&h[i], n - 1); }
        char *ps = ntog6(h, m, n - 1);
        if (strcmp(ps, prevpar) != 0) {
            if (strlen(ps) >= sizeof prevpar) { fprintf(stderr, "canon_parent_filter: parent key too long\n"); return 1; }
            strcpy(prevpar, ps); npar++;
            for (int i = 0; i < nseen; i++) free(seen[i]);
            nseen = 0;
        }
        densenauty(g, lab, ptn, orbits, &options, &stats, m, n, cg);
        int ok = mut_orbit ? (lab[n - 1] == n - 1) : (orbits[n - 1] == orbits[lab[n - 1]]);
        if (!ok) { nrej++; continue; }
        char *cs = ntog6(cg, m, n);
        int dup = 0;
        if (!mut_dedup)
            for (int i = 0; i < nseen; i++) if (!strcmp(seen[i], cs)) { dup = 1; break; }
        if (dup) { ndup++; continue; }
        if (!mut_dedup) {
            if (nseen == capseen) { capseen = capseen ? 2 * capseen : 64; seen = realloc(seen, capseen * sizeof *seen); if (!seen) return 1; }
            seen[nseen++] = strdup(cs);
        }
        nacc++;
        fputs(line, stdout); fputc('\n', stdout);
    }
    if (ferror(stdout) || fflush(stdout)) { fprintf(stderr, "canon_parent_filter: write error\n"); return 1; }
    fprintf(stderr, "canon_parent_filter: in=%lld accepted=%lld orbit_rejected=%lld dup=%lld parents=%lld\n", nin, nacc, nrej, ndup, npar);
    return 0;
}
