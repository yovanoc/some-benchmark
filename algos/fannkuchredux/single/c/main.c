/* fannkuch-redux, single table (SPEC.md, annex A.3), one thread: the n! permutations of 0..n-1 in
 * the counting order of the annex (perm1 rotated by the counters count), one by one; each is copied
 * into perm and its prefix perm[0..k], k = perm[0], reversed element by element until perm[0] is 0.
 * Prints the checksum (flips added for even permutation indices, subtracted for odd ones) and the
 * maximum number of flips. */
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 11;
    int perm[16], perm1[16], count[16], maxFlips = 0, checksum = 0, permCount = 0, r = n;
    for (int i = 0; i < n; i++) perm1[i] = i;
    for (;;) {
        while (r != 1) { count[r - 1] = r; r--; }
        for (int i = 0; i < n; i++) perm[i] = perm1[i];
        int flips = 0, k;
        while ((k = perm[0]) != 0) {
            for (int i = 0; i < (k + 1) / 2; i++) { int t = perm[i]; perm[i] = perm[k - i]; perm[k - i] = t; }
            flips++;
        }
        if (flips > maxFlips) maxFlips = flips;
        checksum += permCount % 2 == 0 ? flips : -flips;
        for (;;) {
            if (r == n) {
                printf("%d\nPfannkuchen(%d) = %d\n", checksum, n, maxFlips);
                return 0;
            }
            int p0 = perm1[0];
            for (int i = 0; i < r; i++) perm1[i] = perm1[i + 1];
            perm1[r] = p0;
            if (--count[r] > 0) break;
            r++;
        }
        permCount++;
    }
}
