// spectral-norm, opt table (SPEC.md §5.4, annex A.13): a copy of the multi program, as §5.4 allows
// when no family gains 3 %; the trials and their measurements are in JOURNAL.md. Threads created
// once and a standard barrier (java.util.concurrent.Phaser) between the 40 products (family 1) took
// 0.98 × the multi's time on the bench machine; the JIT already inlines A(i, j), and Java has no
// other family of §5.4 that applies here. The multi's description follows.
//
// spectral-norm, multi table (SPEC.md, annex A.13): the single's algorithm (A(i, j) divided for each
// element, one scalar sum per row in the order j = 0 … n-1), with each of the 40 matrix-vector
// products split into T = BENCH_CPU blocks of contiguous rows [n*t/T, n*(t+1)/T), one
// java.lang.Thread per block, started then joined for every product. The dot products and the output
// are computed on the main thread as in the single, so the result does not depend on T; it is
// printed with 9 decimals rounded from its exact binary value (BigDecimal, SPEC.md §4.7).

import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.Arrays;

public final class SpectralNorm {
    // int, as C: (i+j)(i+j+1) overflows past n = 23170, far above the sizes of bench-sizes.txt.
    static double a(int i, int j) {
        return 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);
    }

    // T: BENCH_CPU when it holds a positive integer, else the number of logical processors.
    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
            // absent or not an integer
        }
        return Runtime.getRuntime().availableProcessors();
    }

    // The rows i in [from, to) of A·v, or of Aᵗ·v if transposed, into out.
    static void rows(double[] v, double[] out, int from, int to, boolean transposed) {
        for (int i = from; i < to; i++) {
            double s = 0.0;
            if (transposed) {
                for (int j = 0; j < v.length; j++) s += a(j, i) * v[j];
            } else {
                for (int j = 0; j < v.length; j++) s += a(i, j) * v[j];
            }
            out[i] = s;
        }
    }

    static void product(int nt, double[] v, double[] out, boolean transposed) throws InterruptedException {
        int n = v.length;
        Thread[] workers = new Thread[nt];
        for (int t = 0; t < nt; t++) {
            int from = (int) ((long) n * t / nt), to = (int) ((long) n * (t + 1) / nt);
            workers[t] = new Thread(() -> rows(v, out, from, to, transposed));
            workers[t].start();
        }
        for (Thread w : workers) w.join();
    }

    public static void main(String[] args) throws InterruptedException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 5500;
        int nt = threads();
        double[] u = new double[n], v = new double[n], tmp = new double[n];
        Arrays.fill(u, 1.0);
        for (int r = 0; r < 10; r++) {
            product(nt, u, tmp, false);
            product(nt, tmp, v, true);
            product(nt, v, tmp, false);
            product(nt, tmp, u, true);
        }
        double vbv = 0.0, vv = 0.0;
        for (int i = 0; i < n; i++) {
            vbv += u[i] * v[i];
            vv += v[i] * v[i];
        }
        // Formatter would round the text of Double.toString, a double rounding (SPEC.md §4.7).
        System.out.print(new BigDecimal(Math.sqrt(vbv / vv)).setScale(9, RoundingMode.HALF_EVEN).toPlainString() + "\n");
    }
}
