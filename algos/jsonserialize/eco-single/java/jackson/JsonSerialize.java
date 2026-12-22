// jsonserialize, table eco-single (SPEC.md, annex A.6), Java: Jackson (jackson-databind, §6.4,
// level 3 with Gson), used as its users use it: the document is built in its own types (records,
// components declared in alphabetical order), then written by an ObjectMapper with its default
// settings (writeValueAsBytes). 10 times: builds the document of n records (generator from state
// 42) and writes it in compact UTF-8. Prints the bytes of the 10 texts and the CRC-32 (IEEE, the
// single's: hand-written on a 256-entry table) of the last one.

import com.fasterxml.jackson.databind.ObjectMapper;

public final class JsonSerialize {
    static final ObjectMapper MAPPER = new ObjectMapper();

    // The document; Jackson writes the components in this order, the alphabetical one.
    public record Document(long count, Entry[] records) {}

    public record Entry(boolean active, long big, long id, String name, Nested nested, String note, double[] scores, String[] tags) {}

    public record Nested(Depth depth) {}

    public record Depth(long value) {}

    /** state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33. */
    static final class Gen {
        long state = 42;

        long next() {
            state = state * 6364136223846793005L + 1442695040888963407L;
            return state >>> 33;
        }

        /** Record i, each draw in writing order (the count of tags before the tags). */
        Entry record(int i) {
            boolean active = next() % 2 == 0;
            long big = (next() % 1000000007) * 1000;
            String name = "user-" + (next() % 1000000);
            String note = i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i;
            double[] scores = new double[4];
            for (int k = 0; k < 4; k++) scores[k] = (2 * (next() % 200000) + 1) / 4.0;
            String[] tags = new String[(int) (next() % 4)];
            for (int k = 0; k < tags.length; k++) tags[k] = "t" + (next() % 50);
            return new Entry(active, big, i, name, new Nested(new Depth(i % 1000)), note, scores, tags);
        }
    }

    static Document build(int n) {
        Gen g = new Gen();
        Entry[] records = new Entry[n];
        for (int i = 0; i < n; i++) records[i] = g.record(i);
        return new Document(n, records);
    }

    /** CRC-32 (IEEE): the table of the reflected polynomial 0xEDB88320, then one step per byte. */
    static long crc32(byte[] text) {
        int[] table = new int[256];
        for (int k = 0; k < 256; k++) {
            int c = k;
            for (int j = 0; j < 8; j++) c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
            table[k] = c;
        }
        int crc = 0xFFFFFFFF;
        for (byte o : text) crc = table[(crc ^ o) & 0xFF] ^ (crc >>> 8);
        return Integer.toUnsignedLong(crc ^ 0xFFFFFFFF);
    }

    public static void main(String[] args) throws Exception {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 1000;
        long bytes = 0;
        byte[] last = null;
        for (int round = 0; round < 10; round++) {
            byte[] text = MAPPER.writeValueAsBytes(build(n));
            bytes += text.length;
            last = text;
        }
        System.out.println("bytes=" + bytes + " crc32=" + crc32(last));
    }
}
