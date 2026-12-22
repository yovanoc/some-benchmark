// fasta, opt table (SPEC.md §5.4, annex A.4): the single program's algorithm and output (one
// generator stepped once per nucleotide in output order, a linear search in the cumulative
// probabilities), with standard threads in a free split (family 1). The random sequences go by
// blocks of 16384 lines of 60, in a pipeline whose three stages run at once: one task draws block
// k+1, the main thread writes block k-1 in one write through the BufferedOutputStream of the
// default size, and every thread that is free chooses the nucleotides of block k, taking the next
// run of 256 lines from an AtomicInteger. The generator, sequential, sets the pace; in the multi
// program the search and the write wait for it, here they run beside it. The tasks of each block
// go to a fixed pool of BENCH_CPU - 1 threads (ExecutorService), created once, and the main thread
// searches beside them: at most BENCH_CPU threads; with one, the stages run in turn on the main
// thread. The ALU repeat stays on the main thread, line by line. No other family applies in Java:
// the draws, the text and the probabilities are already arrays of primitives (families 3 and 6),
// and Java has no inlining control or aliasing annotation (families 4 and 5).

import java.io.BufferedOutputStream;
import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.atomic.AtomicInteger;

public final class Fasta {
    static final int IM = 139968;
    static final int IA = 3877;
    static final int IC = 29573;
    static final int LINE = 60;
    static final int BLOCK = 16384 * LINE;
    static final int RUN_LINES = 256;

    static final byte[] ALU = ("GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG"
        + "GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA"
        + "CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT"
        + "ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA"
        + "GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG"
        + "AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC"
        + "AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA").getBytes(StandardCharsets.US_ASCII);

    // seed < IM, so seed * IA + IC < 2^31: the signed int gives the annex's unsigned 32-bit values.
    static int seed = 42;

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

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) {
                return t;
            }
        } catch (NumberFormatException e) {
            // unset or not a number: the number of processors
        }
        return Runtime.getRuntime().availableProcessors();
    }

    static void draw(double[] r, int n) {
        for (int i = 0; i < n; i++) {
            r[i] = randomNext();
        }
    }

    // The nucleotides of the lines first to last of a block of m draws r: line l at byte 61*l of text.
    static void lines(double[] r, byte[] text, double[] cumulative, byte[] symbols, int m, int first, int last) {
        int k = symbols.length;
        for (int l = first; l < last; l++) {
            int start = l * LINE, n = Math.min(m - start, LINE), at = l * (LINE + 1);
            for (int i = 0; i < n; i++) {
                double x = r[start + i];
                int j = 0;
                while (j < k - 1 && x >= cumulative[j]) {
                    j++;
                }
                text[at + i] = symbols[j];
            }
            text[at + n] = '\n';
        }
    }

    // Block k: its m draws r and its text of nl lines of 61 bytes, cut into runs of RUN_LINES lines
    // that the threads take one by one.
    static final class Block {
        final double[] r;
        final byte[] text;
        final double[] cumulative;
        final byte[] symbols;
        final int m, nl, runs;
        final AtomicInteger taken = new AtomicInteger();

        Block(double[] r, byte[] text, double[] cumulative, byte[] symbols, int m) {
            this.r = r;
            this.text = text;
            this.cumulative = cumulative;
            this.symbols = symbols;
            this.m = m;
            this.nl = (m + LINE - 1) / LINE;
            this.runs = (nl + RUN_LINES - 1) / RUN_LINES;
        }

        void search() {
            for (int run; (run = taken.getAndIncrement()) < runs; ) {
                int first = run * RUN_LINES;
                lines(r, text, cumulative, symbols, m, first, Math.min(first + RUN_LINES, nl));
            }
        }
    }

    static void random(OutputStream out, ExecutorService pool, int nt, String header, String symbolText,
            double[] probabilities, int count) throws IOException, InterruptedException, ExecutionException {
        byte[] symbols = symbolText.getBytes(StandardCharsets.US_ASCII);
        double[] cumulative = new double[probabilities.length];
        double sum = 0;
        for (int i = 0; i < probabilities.length; i++) {
            sum += probabilities[i];
            cumulative[i] = sum;
        }
        out.write(header.getBytes(StandardCharsets.US_ASCII));
        int size = Math.min(count, BLOCK), bytes = size + (size + LINE - 1) / LINE;
        double[] r = new double[size], rNext = new double[size];
        byte[] text = new byte[bytes], textPrev = new byte[bytes];
        int prev = 0;
        draw(r, size);
        List<Future<?>> running = new ArrayList<>(nt);
        for (int start = 0; start < count; ) {
            int m = Math.min(count - start, BLOCK), next = Math.min(count - start - m, BLOCK);
            Block b = new Block(r, text, cumulative, symbols, m);
            double[] ahead = rNext;
            running.clear();
            if (nt > 1) {
                running.add(pool.submit(() -> {
                    draw(ahead, next);
                    b.search();
                }));
                for (int t = 2; t < nt; t++) {
                    running.add(pool.submit(b::search));
                }
            } else {
                draw(ahead, next);
            }
            out.write(textPrev, 0, prev);
            b.search();
            for (Future<?> f : running) {
                f.get();
            }
            double[] rt = r;
            r = rNext;
            rNext = rt;
            byte[] tt = text;
            text = textPrev;
            textPrev = tt;
            prev = m + b.nl;
            start += m;
        }
        out.write(textPrev, 0, prev);
    }

    public static void main(String[] args) throws IOException, InterruptedException, ExecutionException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 1000;
        int nt = threads();
        OutputStream out = new BufferedOutputStream(new FileOutputStream(FileDescriptor.out));
        // Threads start with the first tasks: none with BENCH_CPU=1. close() waits for them and stops them.
        try (ExecutorService pool = Executors.newFixedThreadPool(Math.max(1, nt - 1))) {
            repeat(out, ">ONE Homo sapiens alu\n", n * 2);
            random(out, pool, nt, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
                new double[] {0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02},
                n * 3);
            random(out, pool, nt, ">THREE Homo sapiens frequency\n", "acgt",
                new double[] {0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008}, n * 5);
        }
        out.flush();
    }
}
