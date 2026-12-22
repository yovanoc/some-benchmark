// spectral-norm, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, each
// matrix-vector product split into BENCH_CPU blocks of contiguous rows, run by a fixed pool of
// BENCH_CPU threads (ExecutorService) created once. The result is rounded to 9 decimals from its
// exact binary value (BigDecimal, half even), as printf of the C library.

import java.math.BigDecimal;
import java.math.RoundingMode;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

public final class SpectralNorm {
    static double a(int i, int j) {
        return 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1);
    }

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
        }
        return Runtime.getRuntime().availableProcessors();
    }

    static ExecutorService POOL;

    static void product(int nt, double[] v, double[] out, boolean transposed) throws InterruptedException {
        int n = v.length;
        List<Callable<Object>> parts = new ArrayList<>(nt);
        for (int t = 0; t < nt; t++) {
            int from = (int) ((long) n * t / nt), to = (int) ((long) n * (t + 1) / nt);
            parts.add(Executors.callable(() -> {
                for (int i = from; i < to; i++) {
                    double s = 0;
                    for (int j = 0; j < n; j++) s += (transposed ? a(j, i) : a(i, j)) * v[j];
                    out[i] = s;
                }
            }));
        }
        for (Future<Object> f : POOL.invokeAll(parts)) {
            try {
                f.get();
            } catch (ExecutionException e) {
                throw new IllegalStateException(e);
            }
        }
    }

    public static void main(String[] args) throws InterruptedException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 5500;
        int nt = threads();
        POOL = Executors.newFixedThreadPool(nt);
        double[] u = new double[n], v = new double[n], t = new double[n];
        java.util.Arrays.fill(u, 1.0);
        for (int i = 0; i < 10; i++) {
            product(nt, u, t, false);
            product(nt, t, v, true);
            product(nt, v, t, false);
            product(nt, t, u, true);
        }
        double vbv = 0, vv = 0;
        for (int i = 0; i < n; i++) {
            vbv += u[i] * v[i];
            vv += v[i] * v[i];
        }
        System.out.print(new BigDecimal(Math.sqrt(vbv / vv)).setScale(9, RoundingMode.HALF_EVEN).toPlainString() + "\n");
        POOL.shutdown();
    }
}
