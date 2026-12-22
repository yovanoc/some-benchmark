import com.github.luben.zstd.Zstd;
import com.github.luben.zstd.ZstdCompressCtx;
import com.github.luben.zstd.ZstdDecompressCtx;
import com.github.luben.zstd.util.ZstdVersion;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.Locale;

/**
 * zstd, écosystème eco-single (SPEC.md, annexe A.16), with zstd-jni (com.github.luben), the Zstandard
 * library of the Java ecosystem: a binding of libzstd, whose native library is bundled in its jar. One
 * 64-bit LCG generates a text corpus (words and numbers, sentences, lines of about 72 columns), then a
 * binary corpus (32-byte records), of m MiB each. For each corpus: its FNV-1a hash, then for level 1
 * and level 3 a ZstdCompressCtx (the level's default parameters, checksum on, content size by default,
 * no workers: one thread) compresses it once, then r times (timed), each time into a frame of its own,
 * kept; the corpus's ZstdDecompressCtx, reused, decompresses the first frame, then the r others
 * (timed), into one preallocated array, compared with the corpus after each decompression. The round
 * trip is ok if every output equals the corpus and every frame descriptor declares the checksum and
 * the content size. Arguments: m and r. Standard output: hashes and round trip checks; standard
 * error: zstd-jni version, sizes, ratios and best throughputs (MB = 10^6 bytes).
 */
public class ZstdEcoSingle {
    static long state = 0x9E3779B97F4A7C15L;

    /** Next 31 random bits (64-bit LCG of Knuth's MMIX, high bits). */
    static long next() {
        state = state * 6364136223846793005L + 1442695040888963407L;
        return state >>> 33;
    }

    static final byte[][] WORDS = bytes("the of and to in a is that for it as was with be by on not he this are or his from "
            + "at which but have an had they you were their one all we can her has there been if more when will would who so "
            + "no compression stream window literal sequence offset entropy table state decoder encoder frame block Huffman "
            + "checksum");

    static final byte[][] TAGS = bytes("alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi");

    static byte[][] bytes(String words) {
        return Arrays.stream(words.split(" ")).map(w -> w.getBytes(StandardCharsets.US_ASCII)).toArray(byte[][]::new);
    }

    static byte[] text(int size) {
        byte[] out = new byte[size];
        int p = 0;
        long column = 0, left = 0;
        boolean capital = true;
        byte[] digits = new byte[12];
        while (p < size) {
            if (left == 0) {
                left = 4 + next() % 16;
                capital = true;
            }
            long r = next();
            byte[] w = WORDS[(int) (((r & 63) * ((r >> 6) & 63)) >> 6)];
            int start = 0, n = w.length;
            if ((r >> 12) % 16 == 0) {
                long v = (r >> 16) % 100000;
                start = digits.length;
                do {
                    digits[--start] = (byte) ('0' + v % 10);
                    v /= 10;
                } while (v != 0);
                w = digits;
                n = digits.length - start;
            }
            for (int i = 0; i < n && p < size; i++) {
                byte c = w[start + i];
                if (i == 0 && capital && c >= 97) c -= 32;
                out[p++] = c;
            }
            capital = false;
            column += n;
            left--;
            if (left == 0 && p < size) {
                out[p++] = '.';
                column++;
            }
            if (p < size) {
                if (column >= 72) {
                    out[p] = '\n';
                    column = 0;
                } else {
                    out[p] = ' ';
                    column++;
                }
                p++;
            }
        }
        return out;
    }

    /** Writes the n low bytes of v at b[p..], little-endian. */
    static void put(byte[] b, int p, long v, int n) {
        for (int i = 0; i < n; i++) b[p + i] = (byte) (v >>> (8 * i));
    }

    static byte[] binary(int size) {
        byte[] out = new byte[size];
        long t = 1700000000L, v = 1L << 31;
        for (int i = 0; i < size / 32; i++) {
            int p = i * 32;
            long r = next();
            t += r % 1000;
            v = v + (r >> 10) % 201 - 100;
            put(out, p, i, 4);
            put(out, p + 4, t, 4);
            put(out, p + 8, v, 4);
            put(out, p + 12, ((r >> 18) % 8) * 257, 2);
            put(out, p + 14, 1L << ((r >> 21) % 4), 2);
            byte[] tag = TAGS[(int) ((r >> 23) % 16)];
            System.arraycopy(tag, 0, out, p + 16, Math.min(tag.length, 8));
            if ((r >> 27) % 2 == 0) {
                put(out, p + 24, next(), 4);
                put(out, p + 28, next(), 4);
            }
        }
        return out;
    }

    static long fnv(byte[] b) {
        long h = 0xCBF29CE484222325L;
        for (byte x : b) h = (h ^ (x & 0xFF)) * 0x100000001B3L;
        return h;
    }

    /**
     * The frame descriptor (5th byte, RFC 8878) declares the checksum (bit 2) and the content size
     * (Frame_Content_Size_flag, bits 7-6, or Single_Segment_flag, bit 5).
     */
    static boolean declaresChecksumAndSize(byte[] frame) {
        int d = frame[4] & 0xFF;
        return (d & 0x04) != 0 && ((d >> 6) != 0 || (d & 0x20) != 0);
    }

    static void run(String name, byte[] data, int runs) {
        int size = data.length;
        System.out.printf(Locale.ROOT, "%s: %d bytes, fnv %016x\n", name, size, fnv(data));
        try (ZstdDecompressCtx d = new ZstdDecompressCtx()) {
            byte[] back = new byte[size];
            for (int level : new int[] {1, 3}) {
                try (ZstdCompressCtx c = new ZstdCompressCtx()) {
                    c.setLevel(level);
                    c.setChecksum(true);
                    int bound = (int) Zstd.compressBound(size);
                    byte[][] frames = new byte[runs + 1][bound];
                    int[] lengths = new int[runs + 1];
                    long bestC = Long.MAX_VALUE, bestD = Long.MAX_VALUE;
                    for (int k = 0; k <= runs; k++) {
                        long t0 = System.nanoTime();
                        lengths[k] = c.compressByteArray(frames[k], 0, bound, data, 0, size);
                        long t = System.nanoTime() - t0;
                        if (k > 0) bestC = Math.min(bestC, t);
                    }
                    boolean ok = true;
                    for (int k = 0; k <= runs; k++) {
                        long t0 = System.nanoTime();
                        int n = d.decompressByteArray(back, 0, size, frames[k], 0, lengths[k]);
                        long t = System.nanoTime() - t0;
                        if (k > 0) bestD = Math.min(bestD, t);
                        ok &= n == size && Arrays.equals(back, data) && declaresChecksumAndSize(frames[k]);
                    }
                    System.out.printf(Locale.ROOT, "  level %d: round trip %s\n", level, ok ? "ok" : "FAILED");
                    System.err.printf(Locale.ROOT,
                            "java %s level %d: %d -> %d bytes, ratio %.3f, compress %.1f MB/s, decompress %.1f MB/s\n", name,
                            level, size, lengths[0], (double) size / lengths[0], size * 1e3 / bestC, size * 1e3 / bestD);
                }
            }
        }
    }

    public static void main(String[] args) {
        int mib = args.length > 0 ? Integer.parseInt(args[0]) : 8;
        int runs = args.length > 1 ? Integer.parseInt(args[1]) : 10;
        System.err.println("zstd-jni " + ZstdVersion.VERSION);
        int size = mib * 1048576;
        run("text", text(size), runs);
        run("binary", binary(size), runs);
    }
}
