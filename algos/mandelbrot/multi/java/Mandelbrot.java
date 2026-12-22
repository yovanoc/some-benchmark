// mandelbrot, langage pur, multi (SPEC.md, annex A.8): the single algorithm (each pixel iterated on
// its own in scalar 64-bit floating point, at most 50 iterations, escape test after each one, 8
// pixels per byte) with the rows split into T = BENCH_CPU (default: the logical processors) static
// contiguous blocks: thread t (java.lang.Thread, started once then joined) computes rows n*t/T to
// n*(t+1)/T - 1 straight into the image kept in memory, which the main thread then writes at once
// after the header. Java never fuses a multiply and an add on its own (SPEC.md §4.7).

import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;

public final class Mandelbrot {
    static final int ITERATIONS = 50;

    // BENCH_CPU when it holds a positive integer, else the logical processors.
    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
            // absent or not a number
        }
        return Runtime.getRuntime().availableProcessors();
    }

    // Computes rows first to last-1 of the image.
    static void rows(int n, int first, int last, byte[] image) {
        int rowBytes = (n + 7) / 8;
        double inv = 2.0 / n;
        for (int y = first; y < last; y++) {
            int row = y * rowBytes;
            double ci = y * inv - 1.0;
            for (int x = 0; x < n; x++) {
                double cr = x * inv - 1.5;
                double zr = 0.0, zi = 0.0, tr = 0.0, ti = 0.0;
                for (int i = 0; i < ITERATIONS && tr + ti <= 4.0; i++) {
                    zi = 2.0 * zr * zi + ci;
                    zr = tr - ti + cr;
                    tr = zr * zr;
                    ti = zi * zi;
                }
                if (tr + ti <= 4.0) image[row + x / 8] |= (byte) (0x80 >> (x % 8));
            }
        }
    }

    public static void main(String[] args) throws IOException, InterruptedException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 200;
        int nt = threads();
        byte[] image = new byte[n * ((n + 7) / 8)];
        Thread[] workers = new Thread[nt];
        for (int t = 0; t < nt; t++) {
            int first = (int) ((long) n * t / nt), last = (int) ((long) n * (t + 1) / nt);
            workers[t] = new Thread(() -> rows(n, first, last, image));
            workers[t].start();
        }
        for (Thread w : workers) w.join();
        FileOutputStream out = new FileOutputStream(FileDescriptor.out);
        out.write(("P4\n" + n + " " + n + "\n").getBytes(StandardCharsets.US_ASCII));
        out.write(image);
    }
}
