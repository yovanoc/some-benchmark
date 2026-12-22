// revcomp, multi table (SPEC.md, annex A.12): the single program's algorithm (the whole input read
// into one array by System.in.readAllBytes, each sequence compacted in place after its header line,
// one COMP lookup per nucleotide read from the end, each sequence written in one write), with the
// output of each sequence filled by T standard threads (java.lang.Thread, created then joined for
// each sequence), thread t taking the contiguous output lines L*t/T to L*(t+1)/T (64-bit bounds).
// Reading, splitting into lines and writing stay on the main thread. T = BENCH_CPU, else the number
// of logical processors.

import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;

public final class RevComp {
    static final int LINE = 60;
    static final byte[] COMP = new byte[256];
    static final FileOutputStream OUT = new FileOutputStream(FileDescriptor.out);

    // Output lines first..last-1 of the reverse complement of the sequence seq[off..off+len).
    static void fill(byte[] seq, int off, int len, byte[] out, int first, int last) {
        for (int l = first; l < last; l++) {
            int end = Math.min(LINE * (l + 1), len);
            for (int i = LINE * l; i < end; i++) out[i + l] = COMP[seq[off + len - 1 - i] & 0xff];
            out[end + l] = '\n';
        }
    }

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
            // unset or not a number: the number of processors
        }
        return Runtime.getRuntime().availableProcessors();
    }

    static void flush(byte[] seq, int off, int len, int nt) throws IOException, InterruptedException {
        int lines = (len + LINE - 1) / LINE;
        byte[] out = new byte[len + lines];
        Thread[] workers = new Thread[nt];
        for (int t = 0; t < nt; t++) {
            int first = (int) ((long) lines * t / nt), last = (int) ((long) lines * (t + 1) / nt);
            workers[t] = new Thread(() -> fill(seq, off, len, out, first, last));
            workers[t].start();
        }
        for (Thread w : workers) w.join();
        OUT.write(out);
    }

    public static void main(String[] args) throws IOException, InterruptedException {
        int nt = threads();
        for (int i = 0; i < 256; i++) COMP[i] = (byte) i;
        String from = "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy", to = "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR";
        for (int i = 0; i < from.length(); i++) COMP[from.charAt(i)] = (byte) to.charAt(i);
        byte[] input = System.in.readAllBytes();
        // The sequence being read, compacted in input[start..end); start < 0 before the first header.
        int start = -1, end = -1;
        for (int pos = 0; pos < input.length;) {
            int eol = pos;
            while (eol < input.length && input[eol] != '\n') eol++;
            int next = Math.min(eol + 1, input.length);
            if (input[pos] == '>') {
                if (start >= 0) flush(input, start, end - start, nt);
                OUT.write(input, pos, next - pos);
                start = end = next;
            } else if (start >= 0) {
                System.arraycopy(input, pos, input, end, eol - pos);
                end += eol - pos;
            }
            pos = next;
        }
        if (start >= 0) flush(input, start, end - start, nt);
    }
}
