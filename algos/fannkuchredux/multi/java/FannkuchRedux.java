// fannkuch-redux, multi table (SPEC.md, annex A.3): the single's algorithm, with the n! permutations
// numbered in its counting order and split into T = BENCH_CPU contiguous blocks of indices
// [n!*t/T, n!*(t+1)/T) (64-bit bounds), one java.lang.Thread per block, created once and joined.
// Each thread rebuilds the generator state at the first index of its block (factorial number
// system), then flips each permutation element by element in int[16] arrays as the single does;
// the sign of a permutation's flips in the checksum follows its global index. The checksums are
// added and the maximums combined on the main thread.

public final class FannkuchRedux {
    record Result(long checksum, int maxFlips) {}

    static long factorial(int n) {
        long f = 1;
        for (int i = 2; i <= n; i++) f *= i;
        return f;
    }

    // bloc(first, last) of the annex: the permutations of indices first .. last-1.
    static Result block(int n, long first, long last) {
        long checksum = 0;
        int maxFlips = 0;
        if (first >= last) return new Result(checksum, maxFlips);
        int[] perm = new int[16], perm1 = new int[16], count = new int[16];
        for (int i = 0; i < n; i++) perm1[i] = i;
        long idx = first, f = factorial(n - 1);
        for (int i = n - 1; i >= 1; i--) {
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
            int flips = 0;
            for (int k = perm[0]; k != 0; k = perm[0]) {
                for (int i = 0, h = (k + 1) / 2; i < h; i++) {
                    int t = perm[i];
                    perm[i] = perm[k - i];
                    perm[k - i] = t;
                }
                flips++;
            }
            maxFlips = Math.max(maxFlips, flips);
            checksum += p % 2 == 0 ? flips : -flips;
            if (p + 1 == last) return new Result(checksum, maxFlips);
            while (true) {
                int p0 = perm1[0];
                for (int i = 0; i < r; i++) perm1[i] = perm1[i + 1];
                perm1[r] = p0;
                count[r]--;
                if (count[r] > 0) break;
                r++;
            }
            while (r != 1) {
                count[r - 1] = r;
                r--;
            }
        }
    }

    // T: BENCH_CPU when it holds a positive integer, else the number of logical processors.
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
        long total = factorial(n);
        Result[] results = new Result[nt];
        Thread[] running = new Thread[nt];
        for (int t = 0; t < nt; t++) {
            long first = total * t / nt, last = total * (t + 1) / nt;
            int slot = t;
            running[t] = new Thread(() -> results[slot] = block(n, first, last));
            running[t].start();
        }
        long checksum = 0;
        int maxFlips = 0;
        for (int t = 0; t < nt; t++) {
            running[t].join();
            checksum += results[t].checksum();
            maxFlips = Math.max(maxFlips, results[t].maxFlips());
        }
        System.out.print(checksum + "\nPfannkuchen(" + n + ") = " + maxFlips + "\n");
    }
}
