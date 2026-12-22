// fasta, single table (SPEC.md, annex A.4): the ALU sequence repeated over 2n nucleotides, then 3n
// and 5n nucleotides drawn from the IUB and HOMO probabilities. One linear congruential generator
// (seed 42), stepped once per nucleotide in output order and divided by IM in double; the
// nucleotide is the first symbol whose cumulative probability exceeds the draw, found by a linear
// search. Lines of 60, each written in one write through a BufferedOutputStream of the default
// size, on one thread.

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
        int k = symbols.length;
        byte[] line = new byte[LINE + 1];
        while (count > 0) {
            int n = Math.min(count, LINE);
            for (int i = 0; i < n; i++) {
                double r = randomNext();
                int j = 0;
                while (j < k - 1 && r >= cumulative[j]) {
                    j++;
                }
                line[i] = symbols[j];
            }
            line[n] = '\n';
            out.write(line, 0, n + 1);
            count -= n;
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
    }
}
