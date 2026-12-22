/* mandelbrot, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
 * each pixel iterated on its own in scalar 64-bit floating point, at most 50 iterations with an
 * escape test after each one, 8 pixels packed per byte, each row written through the buffered
 * stdout of the C library. */
#include <stdio.h>
#include <stdlib.h>

#define ITERATIONS 50

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 200;
    int row_bytes = (n + 7) / 8;
    double inv = 2.0 / n;
    unsigned char *row = malloc(row_bytes);
    printf("P4\n%d %d\n", n, n);
    for (int y = 0; y < n; y++) {
        double ci = y * inv - 1.0;
        for (int b = 0; b < row_bytes; b++) row[b] = 0;
        for (int x = 0; x < n; x++) {
            double cr = x * inv - 1.5;
            double zr = 0, zi = 0, tr = 0, ti = 0;
            int i = 0;
            while (i < ITERATIONS && tr + ti <= 4.0) {
                zi = 2.0 * zr * zi + ci;
                zr = tr - ti + cr;
                tr = zr * zr;
                ti = zi * zi;
                i++;
            }
            if (tr + ti <= 4.0) row[x / 8] |= (unsigned char)(0x80 >> (x % 8));
        }
        fwrite(row, 1, row_bytes, stdout);
    }
    free(row);
    return 0;
}
