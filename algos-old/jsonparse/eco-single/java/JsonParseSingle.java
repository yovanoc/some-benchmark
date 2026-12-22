// jsonparse, single-threaded, table eco-single (see eco-single/README.md), Java version: Jackson
// databind, used as its users use it: the text is read into the classes of the document
// (ObjectMapper.readValue), then walked.
// Builds the document of n records, writes it once, then parses the text 10 times and walks each
// document; prints the size of the text and the totals of the last walk.
import com.fasterxml.jackson.databind.ObjectMapper;

import java.nio.charset.StandardCharsets;

public class JsonParseSingle {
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

    // Bytes of the member names of each object.
    static final long DOCUMENT_KEYS = "count".length() + "records".length();
    static final long RECORD_KEYS = "active".length() + "big".length() + "id".length() + "name".length() + "nested".length()
            + "note".length() + "scores".length() + "tags".length();
    static final long NESTED_KEYS = "depth".length();
    static final long DEPTH_KEYS = "value".length();

    long objects, arrays, strings, stringBytes, trues, integers, quarters;

    void walk(Document d) {
        objects++;
        arrays++;
        stringBytes += DOCUMENT_KEYS;
        integers += d.count;
        for (Record r : d.records) {
            objects += 3; // the record, nested and depth
            arrays += 2; // scores and tags
            stringBytes += RECORD_KEYS + NESTED_KEYS + DEPTH_KEYS;
            if (r.active) trues++;
            integers += r.big + r.id + r.nested.depth.value;
            strings += 2 + r.tags.length;
            stringBytes += r.name.getBytes(StandardCharsets.UTF_8).length + r.note.getBytes(StandardCharsets.UTF_8).length;
            for (double s : r.scores) quarters += (long) (s * 4.0);
            for (String t : r.tags) stringBytes += t.getBytes(StandardCharsets.UTF_8).length;
        }
    }

    public static void main(String[] args) throws Exception {
        long n = args.length > 0 ? Long.parseLong(args[0]) : 1000;
        byte[] text = MAPPER.writeValueAsBytes(build(n));
        JsonParseSingle last = new JsonParseSingle();
        for (int round = 0; round < 10; round++) {
            JsonParseSingle w = new JsonParseSingle();
            w.walk(MAPPER.readValue(text, Document.class));
            last = w;
        }
        System.out.println("bytes=" + text.length + " objects=" + last.objects + " arrays=" + last.arrays + " strings=" + last.strings
                + " stringBytes=" + last.stringBytes + " trues=" + last.trues + " integers=" + last.integers + " quarters=" + last.quarters);
    }
}
