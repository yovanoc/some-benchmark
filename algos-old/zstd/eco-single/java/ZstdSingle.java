import com.github.luben.zstd.Zstd;
import com.github.luben.zstd.ZstdCompressCtx;
import com.github.luben.zstd.ZstdDecompressCtx;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.Locale;

/**
 * zstd, single-threaded, table eco-single (see eco-single/README.md): the same corpora and work as
 * eco-single/c/main.c, with zstd-jni (com.github.luben), the Zstandard library of the Java
 * ecosystem (JNI binding of libzstd, native library bundled in its jar). One ZstdCompressCtx per
 * level (checksum on, content size by default), one ZstdDecompressCtx, both reused, byte arrays.
 * Arguments: corpus size in MiB (default 8), number of timed runs (default 10). Standard output:
 * corpus checksums and round trip checks; standard error: sizes, ratios and best throughputs.
 */
public class ZstdSingle {
    static long state = 0x9E3779B97F4A7C15L;

    /** Next 31 random bits (64-bit LCG of Knuth's MMIX, high bits). */
    static long next() {
        state = state * 6364136223846793005L + 1442695040888963407L;
        return state >>> 33;
    }

    static final String[] WORDS = {"the", "of", "and", "to", "in", "a", "is", "that", "for", "it", "as", "was", "with", "be", "by",
            "on", "not", "he", "this", "are", "or", "his", "from", "at", "which", "but", "have", "an", "had", "they", "you", "were",
            "their", "one", "all", "we", "can", "her", "has", "there", "been", "if", "more", "when", "will", "would", "who", "so", "no",
            "compression", "stream", "window", "literal", "sequence", "offset", "entropy", "table", "state", "decoder", "encoder",
            "frame", "block", "Huffman", "checksum"};

    /** Text-like corpus: sentences of 4 to 19 skewed words, some numbers, lines of at most 72 columns. */
    static byte[] text(int size) {
        byte[] out = new byte[size];
        byte[][] words = new byte[WORDS.length][];
        for (int i = 0; i < WORDS.length; i++) words[i] = WORDS[i].getBytes(StandardCharsets.UTF_8);
        int p = 0;
        long column = 0;
        long left = 0;
        boolean capital = true;
        byte[] digits = new byte[12];
        while (p < size) {
            if (left == 0) {
                left = 4 + next() % 16;
                capital = true;
            }
            long r = next();
            byte[] w = words[(int) (((r & 63) * ((r >> 6) & 63)) >> 6)];
            int n = w.length;
            if ((r >> 12) % 16 == 0) {
                // A number instead of a word.
                long v = (r >> 16) % 100000;
                n = 0;
                while (true) {
                    digits[n++] = (byte) (48 + v % 10);
                    v = v / 10;
                    if (v == 0) break;
                }
                for (int i = 0; i < n / 2; i++) {
                    byte t = digits[i];
                    digits[i] = digits[n - 1 - i];
                    digits[n - 1 - i] = t;
                }
                w = digits;
            }
            for (int i = 0; i < n && p < size; i++) {
                int c = w[i] & 0xFF;
                if (i == 0 && capital && c >= 97) c -= 32;
                out[p++] = (byte) c;
            }
            capital = false;
            column += n;
            left--;
            if (left == 0 && p < size) {
                out[p++] = 46;
                column++;
            }
            if (p < size) {
                if (column >= 72) {
                    out[p] = 10;
                    column = 0;
                } else {
                    out[p] = 32;
                    column++;
                }
                p++;
            }
        }
        return out;
    }

    static final String[] TAGS = {"alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda",
            "mu", "nu", "xi", "omicron", "pi"};

    static void put(byte[] b, int p, long v, int n) {
        for (int i = 0; i < n; i++) b[p + i] = (byte) (v >>> (8 * i));
    }

    /** Binary-like corpus: 32-byte little-endian records (size rounded down to whole records, then zero bytes). */
    static byte[] binary(int size) {
        byte[] out = new byte[size];
        long time = 1700000000L;
        long value = 1L << 31;
        int records = size / 32;
        for (int i = 0; i < records; i++) {
            int p = i * 32;
            long r = next();
            time += r % 1000;
            value += (r >> 10) % 201 - 100;
            put(out, p, i, 4);
            put(out, p + 4, time, 4);
            put(out, p + 8, value, 4);
            put(out, p + 12, ((r >> 18) % 8) * 257, 2);
            put(out, p + 14, 1L << ((r >> 21) % 4), 2);
            byte[] tag = TAGS[(int) ((r >> 23) % 16)].getBytes(StandardCharsets.UTF_8);
            for (int k = 0; k < tag.length && k < 8; k++) out[p + 16 + k] = tag[k];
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

    static void run(String name, byte[] data, int runs) {
        System.out.printf("%s: %d bytes, fnv %016x%n", name, data.length, fnv(data));
        int size = data.length;
        byte[] back = new byte[size];
        byte[] z = new byte[(int) Zstd.compressBound(size)];
        try (ZstdDecompressCtx d = new ZstdDecompressCtx()) {
            for (int level = 1; level <= 3; level += 2) {
                try (ZstdCompressCtx c = new ZstdCompressCtx()) {
                    c.setLevel(level);
                    c.setChecksum(true);
                    int zn = c.compressByteArray(z, 0, z.length, data, 0, size);
                    long bestC = Long.MAX_VALUE, bestD = Long.MAX_VALUE;
                    for (int k = 0; k < runs; k++) {
                        long t0 = System.nanoTime();
                        zn = c.compressByteArray(z, 0, z.length, data, 0, size);
                        bestC = Math.min(bestC, System.nanoTime() - t0);
                    }
                    int n = d.decompressByteArray(back, 0, size, z, 0, zn);
                    for (int k = 0; k < runs; k++) {
                        long t0 = System.nanoTime();
                        n = d.decompressByteArray(back, 0, size, z, 0, zn);
                        bestD = Math.min(bestD, System.nanoTime() - t0);
                    }
                    boolean ok = n == size && Arrays.equals(back, data);
                    System.out.printf("  level %d: round trip %s%n", level, ok ? "ok" : "FAILED");
                    System.err.printf(Locale.ROOT, "java %s level %d: %d -> %d bytes, ratio %.3f, compress %.1f MB/s, decompress %.1f MB/s%n",
                            name, level, size, zn, (double) size / zn, size * 1000.0 / bestC, size * 1000.0 / bestD);
                }
            }
        }
    }

    public static void main(String[] args) {
        int mib = args.length > 0 ? Integer.parseInt(args[0]) : 8;
        int runs = args.length > 1 ? Integer.parseInt(args[1]) : 10;
        int size = mib * 1048576;
        run("text", text(size), runs);
        run("binary", binary(size), runs);
    }
}
