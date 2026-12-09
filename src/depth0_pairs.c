/*
 * depth0_pairs.c -- turn glue's depth-0 completions into "<graph> <mask>" lines.
 *
 * A depth-0 run is glue with the single-vertex pool K1 on the other side
 * (see gluing.md, "Gluing pools: Case 1/2 and depth-0 reductions"). Every
 * completion has the pool graph G on vertices 0..n-1, u at n and the new
 * vertex at n+1 -- in the B role directly (B, u, v), in the A role after
 * glue un-mirrors its output (A, u, w). For each completion this prints the
 * g6 of G (the induced subgraph on 0..n-1, i.e. the first n(n-1)/2 bits of
 * the g6 body -- identical to G's line in the input pool) and the new
 * vertex's mask into G as a decimal integer (bit i = adjacent to vertex i).
 *
 * Usage: depth0_pairs <n> < completions.g6 > pairs.txt
 * COUNT and DONE lines are skipped. Exits 1 on any line whose graph is not
 * of order n+2.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

static int getbit(const char *body, long t) {
    return ((body[t / 6] - 63) >> (5 - t % 6)) & 1;
}

int main(int argc, char **argv) {
    if (argc != 2) { fprintf(stderr, "usage: %s <n> < completions.g6\n", argv[0]); return 1; }
    int n = atoi(argv[1]);
    if (n < 1 || n > 62) { fprintf(stderr, "n out of range\n"); return 1; }
    int N = n + 2;
    long prefix_bits = (long)n * (n - 1) / 2;
    long prefix_chars = (prefix_bits + 5) / 6;
    long body_chars = ((long)N * (N - 1) / 2 + 5) / 6;
    long vrow = (long)(n + 1) * n / 2;           /* index of edge (0, n+1) */
    char line[4096], out[256];
    long lineno = 0;
    while (fgets(line, sizeof line, stdin)) {
        lineno++;
        if (!strncmp(line, "COUNT", 5) || !strncmp(line, "DONE", 4)) continue;
        size_t len = strcspn(line, "\r\n");
        if (len == 0) continue;
        if (line[0] - 63 != N || (long)len != 1 + body_chars) {
            fprintf(stderr, "line %ld: not a graph of order %d\n", lineno, N);
            return 1;
        }
        const char *body = line + 1;
        out[0] = (char)(n + 63);
        for (long c = 0; c < prefix_chars; c++) {
            int v = 0;
            for (int k = 0; k < 6; k++) {
                long t = c * 6 + k;
                v = (v << 1) | (t < prefix_bits ? getbit(body, t) : 0);
            }
            out[1 + c] = (char)(v + 63);
        }
        out[1 + prefix_chars] = '\0';
        uint64_t mask = 0;
        for (int i = 0; i < n; i++)
            if (getbit(body, vrow + i)) mask |= 1ULL << i;
        printf("%s %llu\n", out, (unsigned long long)mask);
    }
    return 0;
}
