// fasta, multi table (SPEC.md, annex A.4): the single program's algorithm, with the random
// sequences in blocks of B = 16384 lines of 60. For each block the main thread steps the one
// generator once per nucleotide, in order; then T threads (BENCH_CPU, new Thread started then
// joined for each block) each choose the nucleotides of a contiguous run of lines, L*t/T to
// L*(t+1)/T, by the single's linear search into the block buffer; then the main thread writes the
// block in one write through the BufferedOutputStream of the default size. The ALU repeat stays on
// the main thread, line by line.

import java.io.BufferedOutputStream;
import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;

public final class Fasta {
    static final int IM = 139968;
    static final int IA = 3877;
    static final int IC = 29573;
    static final int LINE = 60;
    static final int BLOCK_LINES = 16384;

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

    static void random(OutputStream out, int nt, String header, String symbolText, double[] probabilities, int count)
            throws IOException, InterruptedException {
        byte[] symbols = symbolText.getBytes(StandardCharsets.US_ASCII);
        double[] cumulative = new double[probabilities.length];
        double sum = 0;
        for (int i = 0; i < probabilities.length; i++) {
            sum += probabilities[i];
            cumulative[i] = sum;
        }
        out.write(header.getBytes(StandardCharsets.US_ASCII));
        double[] r = new double[BLOCK_LINES * LINE];
        byte[] block = new byte[BLOCK_LINES * (LINE + 1)];
        Thread[] running = new Thread[nt];
        while (count > 0) {
            int m = Math.min(count, BLOCK_LINES * LINE), nl = (m + LINE - 1) / LINE;
            for (int i = 0; i < m; i++) {
                r[i] = randomNext();
            }
            for (int t = 0; t < nt; t++) {
                int first = nl * t / nt, last = nl * (t + 1) / nt;
                running[t] = new Thread(() -> lines(r, block, cumulative, symbols, m, first, last));
                running[t].start();
            }
            for (Thread t : running) {
                t.join();
            }
            out.write(block, 0, m + nl);
            count -= m;
        }
    }

    public static void main(String[] args) throws IOException, InterruptedException {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 1000;
        int nt = threads();
        OutputStream out = new BufferedOutputStream(new FileOutputStream(FileDescriptor.out));
        repeat(out, ">ONE Homo sapiens alu\n", n * 2);
        random(out, nt, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
            new double[] {0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02},
            n * 3);
        random(out, nt, ">THREE Homo sapiens frequency\n", "acgt",
            new double[] {0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008}, n * 5);
        out.flush();
    }
}
