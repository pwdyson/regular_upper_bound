/*
 * pendant.c (2026-11-29, D13) -- for each graph H on stdin (g6, order n <= 62; a line may
 * be "<g6>" or "<order> <g6>", the last field is used), write the n graphs H + a new vertex u adjacent to exactly one vertex
 * v of H (v = 0..n-1, u = vertex n), in g6, one per line, streamed. The C replacement of runs/d13_sizing_20261128/pendant.py
 * (same output, same order: tests/test_pendant.sh compares them). No nauty, no project headers.
 * Build: cc -O3 -o pendant pendant.c        Usage: pendant < h.g6 > p.g6     (stderr: "pendant: N graphs in, M out")
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAXN 62

static int adj[MAXN + 1][MAXN + 1];

static int decode(const char *s, int *n) {
    int m = s[0] - 63, k = 0, len;
    if (m < 1 || m > MAXN) return -1;
    len = (int)strlen(s);
    if (len != 1 + (m * (m - 1) / 2 + 5) / 6) return -1;
    for (int j = 1; j < m; j++)
        for (int i = 0; i < j; i++, k++) {
            int x = s[1 + k / 6] - 63;
            if (x < 0 || x > 63) return -1;
            adj[i][j] = adj[j][i] = (x >> (5 - k % 6)) & 1;
        }
    for (int i = 0; i < m; i++) adj[i][i] = 0;
    *n = m;
    return 0;
}

static void encode(int n, char *out) {
    int k = 0, x = 0, p = 1;
    out[0] = (char)(n + 63);
    for (int j = 1; j < n; j++)
        for (int i = 0; i < j; i++) {
            x = (x << 1) | adj[i][j];
            if (++k % 6 == 0) { out[p++] = (char)(x + 63); x = 0; }
        }
    if (k % 6) out[p++] = (char)((x << (6 - k % 6)) + 63);
    out[p] = 0;
}

int main(void) {
    char line[4096], *f, *last, out[4096];
    long in = 0, outn = 0;
    while (fgets(line, sizeof line, stdin)) {
        int n;
        last = NULL;
        for (f = strtok(line, " \t\r\n"); f; f = strtok(NULL, " \t\r\n")) last = f;
        if (!last) continue;
        if (decode(last, &n) != 0 || n + 1 > MAXN) { fprintf(stderr, "pendant: bad g6 at input line %ld\n", in + 1); return 1; }
        in++;
        for (int i = 0; i <= n; i++) adj[i][n] = adj[n][i] = 0;
        for (int v = 0; v < n; v++) {
            adj[v][n] = adj[n][v] = 1;
            encode(n + 1, out);
            if (puts(out) == EOF) { fprintf(stderr, "pendant: write failed\n"); return 1; }
            adj[v][n] = adj[n][v] = 0;
            outn++;
        }
    }
    if (ferror(stdin)) { fprintf(stderr, "pendant: read error\n"); return 1; }
    fprintf(stderr, "pendant: %ld graphs in, %ld out\n", in, outn);
    return 0;
}
