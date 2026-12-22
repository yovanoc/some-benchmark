// jsonserialize, single-threaded, table eco-single (see eco-single/README.md), Java version: Jackson
// databind, used as its users use it: the document is built in its classes, then written
// (ObjectMapper.writeValueAsBytes).
// 10 times, builds the document of n records and writes it in compact form; prints the size and
// the CRC-32 (IEEE) of the last text.
import com.fasterxml.jackson.databind.ObjectMapper;

public class JsonSerializeSingle {
    static final ObjectMapper MAPPER = new ObjectMapper();

    // The document of n records (eco-single/README.md); Jackson writes the fields in this order.
    public static class Depth {
        public long value;
    }

    public static class Nested {
        public Depth depth = new Depth();
    }

    public static class Record {
        public boolean active;
        public long big;
        public long id;
        public String name;
        public Nested nested = new Nested();
        public String note;
        public double[] scores;
        public String[] tags;
    }

    public static class Document {
        public long count;
        public Record[] records;
    }

    static long state;

    static long next() {
        state = state * 6364136223846793005L + 1442695040888963407L;
        return state >>> 33;
    }

    static Record record(long i) {
        Record r = new Record();
        r.active = next() % 2 == 0;
        r.big = (next() % 1000000007L) * 1000;
        r.id = i;
        r.name = "user-" + next() % 1000000;
        r.nested.depth.value = i % 1000;
        r.note = i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i;
        r.scores = new double[4];
        for (int k = 0; k < 4; k++) {
            r.scores[k] = (double) (2 * (next() % 200000) + 1) / 4.0;
        }
        r.tags = new String[(int) (next() % 4)];
        for (int k = 0; k < r.tags.length; k++) {
            r.tags[k] = "t" + next() % 50;
        }
        return r;
    }

    static Document build(long n) {
        state = 42;
        Document d = new Document();
        d.count = n;
        d.records = new Record[(int) n];
        for (int i = 0; i < n; i++) {
            d.records[i] = record(i);
        }
        return d;
    }

    public static void main(String[] args) throws Exception {
        long n = args.length > 0 ? Long.parseLong(args[0]) : 1000;
        byte[] text = new byte[0];
        for (int round = 0; round < 10; round++) {
            text = MAPPER.writeValueAsBytes(build(n));
        }
        java.util.zip.CRC32 crc = new java.util.zip.CRC32();
        crc.update(text);
        System.out.println("bytes=" + text.length + " crc32=" + crc.getValue());
    }
}
