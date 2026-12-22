// reverse-complement, single-threaded, the plain algorithm of the single-thread table (see
// single/README.md): the whole standard input read into memory, each sequence gathered without its
// newlines, then complemented one byte at a time through a 256-entry table, from the end, into an
// output buffer of lines of 60, written with one write.

import java.io.FileDescriptor;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;

public final class RevCompSingle {
    static final int LINE = 60;
    static final byte[] COMP = new byte[256];

    static void fill(byte[] seq, int len, byte[] out, int first, int last) {
        for (int l = first; l < last; l++) {
            int end = Math.min((l + 1) * LINE, len);
            for (int i = l * LINE; i < end; i++) out[i + l] = COMP[seq[len - 1 - i] & 0xff];
            out[end + l] = '\n';
        }
    }

    static void flush(OutputStream out, byte[] seq, int len) throws IOException {
        int lines = (len + LINE - 1) / LINE;
        byte[] buffer = new byte[len + lines];
        fill(seq, len, buffer, 0, lines);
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
