// revcomp, opt table (SPEC.md §5.4, annex A.12): the single program's algorithm and structure (the
// whole input read into one array by System.in.readAllBytes, each sequence compacted in place after
// its header line, one COMP lookup per nucleotide read from the end, each sequence written in one
// write), with standard threads in a free split (family 1) and processing overlapped with the
// splitting into lines, which opt allows: once a sequence is complete, a thread fills and writes
// it, with its header, while the main thread compacts the next one; that thread is awaited (its
// FutureTask) before the next one starts, so the output keeps the input's order. The output lines
// of a sequence are split into contiguous runs, one per thread, the calling one taking the last.
// At most T = BENCH_CPU (else the number of logical processors) threads compute: T-1 fill a
// sequence while the main thread compacts the next, T fill the last one; with one, everything runs
// in turn on the main thread. No other family applies: no structure to lay out, no boxing.

import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.FutureTask;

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

    // Writes the header seq[header..off), then the reverse complement of seq[off..off+len) filled by
    // nt threads, the calling one included.
    static void flush(byte[] seq, int header, int off, int len, int nt) throws IOException, InterruptedException {
        int lines = (len + LINE - 1) / LINE;
        byte[] out = new byte[len + lines];
        Thread[] workers = new Thread[nt - 1];
        for (int t = 0; t < nt - 1; t++) {
            int first = (int) ((long) lines * t / nt), last = (int) ((long) lines * (t + 1) / nt);
            workers[t] = new Thread(() -> fill(seq, off, len, out, first, last));
            workers[t].start();
        }
        fill(seq, off, len, out, (int) ((long) lines * (nt - 1) / nt), lines);
        for (Thread w : workers) w.join();
        OUT.write(seq, header, off - header);
        OUT.write(out);
    }

    public static void main(String[] args) throws IOException, InterruptedException, ExecutionException {
        int nt = threads();
        for (int i = 0; i < 256; i++) COMP[i] = (byte) i;
        String from = "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy", to = "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR";
        for (int i = 0; i < from.length(); i++) COMP[from.charAt(i)] = (byte) to.charAt(i);
        byte[] input = System.in.readAllBytes();
        // The current header line is input[header..start), its sequence compacted in
        // input[start..end); header < 0 before the first one. writer: the thread filling and writing
        // the sequence before, which only reads below the current header line.
        int header = -1, start = -1, end = -1;
        FutureTask<Void> writer = null;
        for (int pos = 0; pos < input.length;) {
            int eol = pos;
            while (eol < input.length && input[eol] != '\n') eol++;
            int next = Math.min(eol + 1, input.length);
            if (input[pos] == '>') {
                if (header >= 0) {
                    if (writer != null) writer.get();
                    int h = header, s = start, len = end - start;
                    if (nt > 1) {
                        writer = new FutureTask<>(() -> {
                            flush(input, h, s, len, nt - 1);
                            return null;
                        });
                        new Thread(writer).start();
                    } else {
                        flush(input, h, s, len, 1);
                    }
                }
                header = pos;
                start = end = next;
            } else if (header >= 0) {
                System.arraycopy(input, pos, input, end, eol - pos);
                end += eol - pos;
            }
            pos = next;
        }
        if (writer != null) writer.get();
        if (header >= 0) flush(input, header, start, end - start, nt);
    }
}
