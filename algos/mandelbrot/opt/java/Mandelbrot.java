// mandelbrot, langage pur, opt (SPEC.md, annex A.8 and §5.4): the single algorithm (each pixel
// iterated on its own in scalar 64-bit floating point, at most 50 iterations, escape test after
// each one, 8 pixels per byte) on standard threads with a dynamic split (§5.4, family 1): the
// image, kept in memory, is cut into 64 * T blocks of contiguous rows, and T = BENCH_CPU threads
// (default: the logical processors; java.lang.Thread, started once then joined) take them one at a
// time from an AtomicInteger, so the heavy rows across the middle of the set are shared out instead
// of falling to the middle blocks of the multi's static split. The main thread then writes the
// image row by row through a BufferedOutputStream (default size), as the single does. No other
// family applies: no data structure but the image, no boxing, no allocation in the loop. Java
// never fuses a multiply and an add on its own (SPEC.md §4.7).

import java.io.BufferedOutputStream;
import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.atomic.AtomicInteger;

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
        int rowBytes = (n + 7) / 8;
        byte[] image = new byte[n * rowBytes];
        int blocks = 64 * nt;
        AtomicInteger next = new AtomicInteger();
        Thread[] workers = new Thread[nt];
        for (int t = 0; t < nt; t++) {
            workers[t] = new Thread(() -> {
                for (int b; (b = next.getAndIncrement()) < blocks; ) {
                    rows(n, (int) ((long) n * b / blocks), (int) ((long) n * (b + 1) / blocks), image);
                }
            });
            workers[t].start();
        }
        for (Thread w : workers) w.join();
        OutputStream out = new BufferedOutputStream(new FileOutputStream(FileDescriptor.out));
        out.write(("P4\n" + n + " " + n + "\n").getBytes(StandardCharsets.US_ASCII));
        for (int y = 0; y < n; y++) out.write(image, y * rowBytes, rowBytes);
        out.flush();
    }
}
