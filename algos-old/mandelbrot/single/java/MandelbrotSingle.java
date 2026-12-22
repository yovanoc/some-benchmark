// mandelbrot, single-threaded, the plain algorithm of the single-thread table (see single/README.md):
// each pixel iterated on its own in scalar 64-bit floating point, at most 50 iterations with an
// escape test after each one, 8 pixels packed per byte, each row written through a
// BufferedOutputStream (default size).

import java.io.BufferedOutputStream;
import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

public final class MandelbrotSingle {
    static final int ITERATIONS = 50;

    public static void main(String[] args) throws IOException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 200;
        int rowBytes = (n + 7) / 8;
        double inv = 2.0 / n;
        byte[] row = new byte[rowBytes];
        OutputStream out = new BufferedOutputStream(new FileOutputStream(FileDescriptor.out));
        out.write(("P4\n" + n + " " + n + "\n").getBytes(StandardCharsets.US_ASCII));
        for (int y = 0; y < n; y++) {
            double ci = y * inv - 1.0;
            java.util.Arrays.fill(row, (byte) 0);
            for (int x = 0; x < n; x++) {
                double cr = x * inv - 1.5;
                double zr = 0, zi = 0, tr = 0, ti = 0;
                for (int i = 0; i < ITERATIONS && tr + ti <= 4.0; i++) {
                    zi = 2.0 * zr * zi + ci;
                    zr = tr - ti + cr;
                    tr = zr * zr;
                    ti = zi * zi;
                }
                if (tr + ti <= 4.0) {
                    row[x / 8] |= (byte) (0x80 >> (x % 8));
                }
            }
            out.write(row);
        }
        out.flush();
    }
}
