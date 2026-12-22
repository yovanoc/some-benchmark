/* mandelbrot, langage pur, single (SPEC.md, annex A.8): an n x n bitmap of the Mandelbrot set,
 * written as a binary PBM. Each pixel c = (x * inv - 1.5, y * inv - 1.0), inv = 2 / n, is iterated
 * on its own in scalar 64-bit floating point, z = z^2 + c from z = 0, at most 50 times, with the
 * escape test after each iteration; a pixel still inside sets its bit in the row (leftmost pixel in
 * the most significant bit). One thread; each row goes through the buffered stdout of the C
 * library (default buffer) as soon as it is computed. No FMA: -ffp-contract=off in build. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define ITERATIONS 50

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 200;
    int row_bytes = (n + 7) / 8;
    double inv = 2.0 / n;
    unsigned char *row = malloc(row_bytes);
    printf("P4\n%d %d\n", n, n);
    for (int y = 0; y < n; y++) {
        double ci = y * inv - 1.0;
        memset(row, 0, row_bytes);
        for (int x = 0; x < n; x++) {
            double cr = x * inv - 1.5;
            double zr = 0.0, zi = 0.0, tr = 0.0, ti = 0.0;
            int i = 0;
            while (i < ITERATIONS && tr + ti <= 4.0) {
                zi = 2.0 * zr * zi + ci;
                zr = tr - ti + cr;
                tr = zr * zr;
                ti = zi * zi;
                i++;
            }
            if (tr + ti <= 4.0) row[x / 8] |= 0x80 >> (x % 8);
        }
        fwrite(row, 1, row_bytes, stdout);
    }
    free(row);
    return 0;
}
