// mandelbrot, optimized table (see SPEC.md, section 5.4), the multi-thread algorithm: the single-thread
// algorithm on blocks of contiguous rows (64 per thread) taken dynamically by a fixed pool of
// BENCH_CPU threads (ExecutorService), the image kept in memory and written once all the threads
// are joined.

import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

public final class Mandelbrot {
    static final int ITERATIONS = 50;

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
        }
        return Runtime.getRuntime().availableProcessors();
    }

    static void rows(int n, int first, int last, byte[] image) {
        int rowBytes = (n + 7) / 8;
        double inv = 2.0 / n;
        for (int y = first; y < last; y++) {
            double ci = y * inv - 1.0;
            for (int x = 0; x < n; x++) {
                double cr = x * inv - 1.5;
                double zr = 0, zi = 0, tr = 0, ti = 0;
                for (int i = 0; i < ITERATIONS && tr + ti <= 4.0; i++) {
                    zi = 2.0 * zr * zi + ci;
                    zr = tr - ti + cr;
                    tr = zr * zr;
                    ti = zi * zi;
                }
                if (tr + ti <= 4.0) image[y * rowBytes + x / 8] |= (byte) (0x80 >> (x % 8));
            }
        }
    }

    public static void main(String[] args) throws IOException, InterruptedException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 200;
        int nt = threads();
        byte[] image = new byte[(n + 7) / 8 * n];
        int blocks = 64 * nt;
        ExecutorService pool = Executors.newFixedThreadPool(nt);
        for (int b = 0; b < blocks; b++) {
            int first = (int) ((long) n * b / blocks), last = (int) ((long) n * (b + 1) / blocks);
            pool.execute(() -> rows(n, first, last, image));
        }
        pool.shutdown();
        pool.awaitTermination(1, TimeUnit.DAYS);
        FileOutputStream out = new FileOutputStream(FileDescriptor.out);
        out.write(("P4\n" + n + " " + n + "\n").getBytes(StandardCharsets.US_ASCII));
        out.write(image);
        out.flush();
    }
}
