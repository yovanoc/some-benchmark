// fannkuch-redux, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the n! permutations, in the counting order of the single-thread program,
// split into BENCH_CPU contiguous blocks of indices, one java.lang.Thread per block; each thread
// rebuilds the generator state at the start of its block (factorial number system).

public final class FannkuchRedux {
    static void block(int n, long first, long last, long[] checksums, int[] flipsOut, int slot) {
        long checksum = 0;
        int maxFlips = 0;
        if (first < last) {
            int[] perm = new int[16], perm1 = new int[16], count = new int[16];
            for (int i = 0; i < n; i++) perm1[i] = i;
            long idx = first, f = 1;
            for (int i = 1; i < n; i++) f *= i;
            for (int i = n - 1; i > 0; i--) {
                long d = idx / f;
                idx %= f;
                count[i] = i + 1 - (int) d;
                for (long s = 0; s < d; s++) {
                    int p0 = perm1[0];
                    for (int j = 0; j < i; j++) perm1[j] = perm1[j + 1];
                    perm1[i] = p0;
                }
                f /= i;
            }
            int r = 1;
            for (long p = first; ; p++) {
                System.arraycopy(perm1, 0, perm, 0, n);
                int flips = 0, k;
                while ((k = perm[0]) != 0) {
                    int k2 = (k + 1) >> 1;
                    for (int i = 0; i < k2; i++) {
                        int t = perm[i];
                        perm[i] = perm[k - i];
                        perm[k - i] = t;
                    }
                    flips++;
                }
                if (flips > maxFlips) maxFlips = flips;
                checksum += p % 2 == 0 ? flips : -flips;
                if (p + 1 == last) break;
                while (true) {
                    int p0 = perm1[0];
                    for (int i = 0; i < r; i++) perm1[i] = perm1[i + 1];
                    perm1[r] = p0;
                    if (--count[r] > 0) break;
                    r++;
                }
                while (r != 1) {
                    count[r - 1] = r;
                    r--;
                }
            }
        }
        checksums[slot] = checksum;
        flipsOut[slot] = maxFlips;
    }

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
        }
        return Runtime.getRuntime().availableProcessors();
    }

    public static void main(String[] args) throws InterruptedException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 11;
        int nt = threads();
        long total = 1;
        for (int i = 2; i <= n; i++) total *= i;
        long[] checksums = new long[nt];
        int[] flips = new int[nt];
        Thread[] running = new Thread[nt];
        for (int t = 0; t < nt; t++) {
            long first = total * t / nt, last = total * (t + 1) / nt;
            int slot = t;
            running[t] = new Thread(() -> block(n, first, last, checksums, flips, slot));
            running[t].start();
        }
        long checksum = 0;
        int maxFlips = 0;
        for (int t = 0; t < nt; t++) {
            running[t].join();
            checksum += checksums[t];
            maxFlips = Math.max(maxFlips, flips[t]);
        }
        System.out.print(checksum + "\nPfannkuchen(" + n + ") = " + maxFlips + "\n");
    }
}
