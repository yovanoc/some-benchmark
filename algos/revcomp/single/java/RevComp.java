// revcomp, single table (SPEC.md, annex A.12), on one thread. The whole standard input is read
// into one array (System.in.readAllBytes), then taken line by line. A header line is written as
// is; the lines of a sequence are compacted in place in that array (System.arraycopy), end to end
// without their newlines, right after their header line. At the next header and at the end, the
// sequence is complemented through the 256-entry COMP table, one lookup per nucleotide read from
// its end, into an output array of lines of 60, written in one write (an unbuffered
// FileOutputStream on standard output).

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

    static void flush(byte[] seq, int off, int len) throws IOException {
        int lines = (len + LINE - 1) / LINE;
        byte[] out = new byte[len + lines];
        fill(seq, off, len, out, 0, lines);
        OUT.write(out);
    }

    public static void main(String[] args) throws IOException {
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
                if (start >= 0) flush(input, start, end - start);
                OUT.write(input, pos, next - pos);
                start = end = next;
            } else if (start >= 0) {
                System.arraycopy(input, pos, input, end, eol - pos);
                end += eol - pos;
            }
            pos = next;
        }
        if (start >= 0) flush(input, start, end - start);
    }
}
