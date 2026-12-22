// Optimized table (see SPEC.md, section 5.4): the program of the multi-thread table. The blocks of lines
// on an ExecutorService gained nothing on this input (2.16 s against 2.14 s: three sequences and
// a run dominated by input and output), and an optimized program is never slower than the single
// and multi programs of its language.
//
// reverse-complement, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose complement of each sequence is split into
// BENCH_CPU contiguous runs of output lines, one thread per run, created then joined for every
// sequence; reading, gathering and writing stay on the main thread.

import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;

public final class RevComp {
    static final int LINE = 60;
    static final byte[] COMP = new byte[256];

    static void fill(byte[] seq, int len, byte[] out, int first, int last) {
        for (int l = first; l < last; l++) {
            int end = Math.min((l + 1) * LINE, len);
            for (int i = l * LINE; i < end; i++) out[i + l] = COMP[seq[len - 1 - i] & 0xff];
            out[end + l] = '\n';
        }
    }

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
        }
        return Runtime.getRuntime().availableProcessors();
    }

    static void flush(OutputStream out, byte[] seq, int len) throws IOException {
        int lines = (len + LINE - 1) / LINE;
        byte[] buffer = new byte[len + lines];
        int nt = threads();
        Thread[] running = new Thread[nt];
        for (int t = 0; t < nt; t++) {
            int first = lines * t / nt, last = lines * (t + 1) / nt;
            running[t] = new Thread(() -> fill(seq, len, buffer, first, last));
            running[t].start();
        }
        for (Thread t : running) {
            try {
                t.join();
            } catch (InterruptedException e) {
                throw new IOException(e);
            }
        }
        out.write(buffer);
    }

    public static void main(String[] args) throws IOException {
        for (int i = 0; i < 256; i++) COMP[i] = (byte) i;
        String from = "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy", to = "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR";
        for (int i = 0; i < from.length(); i++) COMP[from.charAt(i)] = (byte) to.charAt(i);
        byte[] input = System.in.readAllBytes();
        OutputStream out = new FileOutputStream(FileDescriptor.out);
        byte[] seq = new byte[input.length];
        int len = 0;
        boolean started = false;
        for (int pos = 0; pos < input.length;) {
            int end = pos;
            while (end < input.length && input[end] != '\n') end++;
            if (input[pos] == '>') {
                if (started) flush(out, seq, len);
                started = true;
                len = 0;
                out.write(input, pos, Math.min(end + 1, input.length) - pos);
            } else {
                System.arraycopy(input, pos, seq, len, end - pos);
                len += end - pos;
            }
            pos = end + 1;
        }
        if (started) flush(out, seq, len);
        out.flush();
    }
}
