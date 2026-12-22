// fasta, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, the
// single-thread algorithm by blocks of 1024 lines; for each block the main thread steps the linear
// congruential generator once per nucleotide, a fixed pool of BENCH_CPU threads (ExecutorService)
// (contiguous runs of lines, no thread created per block) choose the nucleotides by the linear
// search of the single program, then the main thread writes the block.

import java.io.BufferedOutputStream;
import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

public final class Fasta {
    static final int IM = 139968;
    static final int IA = 3877;
    static final int IC = 29573;
    static final int LINE = 60;
    static final int BLOCK_LINES = 1024;
    static int seed = 42;

    static final byte[] ALU = ("GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG"
        + "GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA"
        + "CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT"
        + "ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA"
        + "GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG"
        + "AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC"
        + "AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA").getBytes(StandardCharsets.US_ASCII);

    static double randomNext() {
        seed = (seed * IA + IC) % IM;
        return (double) seed / IM;
    }

    static void repeat(OutputStream out, String header, int count) throws IOException {
        out.write(header.getBytes(StandardCharsets.US_ASCII));
        byte[] line = new byte[LINE + 1];
        int pos = 0;
        while (count > 0) {
            int n = Math.min(count, LINE);
            for (int i = 0; i < n; i++) {
                line[i] = ALU[pos];
                pos = pos + 1 == ALU.length ? 0 : pos + 1;
            }
            line[n] = '\n';
            out.write(line, 0, n + 1);
            count -= n;
        }
    }

    static final ExecutorService POOL = Executors.newFixedThreadPool(threads());

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
        }
        return Runtime.getRuntime().availableProcessors();
    }

    static void lines(double[] r, byte[] out, double[] cumulative, byte[] symbols, int m, int first, int last) {
        int k = symbols.length;
        for (int l = first; l < last; l++) {
            int start = l * LINE, n = Math.min(m - start, LINE), at = l * (LINE + 1);
            for (int i = 0; i < n; i++) {
                double x = r[start + i];
                int j = 0;
                while (j < k - 1 && x >= cumulative[j]) j++;
                out[at + i] = symbols[j];
            }
            out[at + n] = '\n';
        }
    }

    static void random(OutputStream out, String header, String symbolText, double[] probabilities, int count)
            throws IOException {
        byte[] symbols = symbolText.getBytes(StandardCharsets.US_ASCII);
        double[] cumulative = new double[probabilities.length];
        double sum = 0;
        for (int i = 0; i < probabilities.length; i++) {
            sum += probabilities[i];
            cumulative[i] = sum;
        }
        out.write(header.getBytes(StandardCharsets.US_ASCII));
        int nt = threads();
        double[] r = new double[BLOCK_LINES * LINE];
        byte[] block = new byte[BLOCK_LINES * (LINE + 1)];
        while (count > 0) {
            int m = Math.min(count, BLOCK_LINES * LINE), nl = (m + LINE - 1) / LINE;
            for (int i = 0; i < m; i++) r[i] = randomNext();
            List<Callable<Object>> parts = new ArrayList<>(nt);
            for (int t = 0; t < nt; t++) {
                int first = nl * t / nt, last = nl * (t + 1) / nt;
                parts.add(Executors.callable(() -> lines(r, block, cumulative, symbols, m, first, last)));
            }
            try {
                for (Future<Object> f : POOL.invokeAll(parts)) f.get();
            } catch (InterruptedException | ExecutionException e) {
                throw new IOException(e);
            }
            out.write(block, 0, m + nl);
            count -= m;
        }
    }

    public static void main(String[] args) throws IOException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 1000;
        OutputStream out = new BufferedOutputStream(new FileOutputStream(FileDescriptor.out));
        repeat(out, ">ONE Homo sapiens alu\n", n * 2);
        random(out, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
            new double[] {0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02},
            n * 3);
        random(out, ">THREE Homo sapiens frequency\n", "acgt",
            new double[] {0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008}, n * 5);
        out.flush();
        POOL.shutdown();
    }
}
