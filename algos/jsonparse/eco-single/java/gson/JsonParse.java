// jsonparse, table eco-single (SPEC.md, annex A.5), Java: Gson (§6.4, level 3: one program per
// library, Jackson and Gson), used as its users use it: a Gson with its default options, typed
// reading (fromJson) into the classes of the document. Builds the document of n records, writes it
// once (toJson) and encodes it in UTF-8, then 10 times: decodes the bytes into a String, Gson's
// text, reads it into a new Document, walks its fields in document order (the name of a member is
// that of its field) and leaves it to the garbage collector. Prints the length of the text and the
// counters summed over the 10 walks.

import com.google.gson.Gson;
import java.nio.charset.StandardCharsets;

public final class JsonParse {
    // The document; Gson writes the fields in their declaration order, the alphabetical one.
    public static final class Document {
        public long count;
        public Record[] records;
    }

    public static final class Record {
        public boolean active;
        public long big;
        public long id;
        public String name;
        public Nested nested;
        public String note;
        public double[] scores;
        public String[] tags;
    }

    public static final class Nested {
        public Depth depth;
    }

    public static final class Depth {
        public long value;
    }

    /** state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33. */
    static final class Gen {
        long state = 42;

        long next() {
            state = state * 6364136223846793005L + 1442695040888963407L;
            return state >>> 33;
        }

        /** Record i, each draw in writing order (the count of tags before the tags). */
        Record record(long i) {
            Record r = new Record();
            r.active = next() % 2 == 0;
            r.big = next() % 1000000007 * 1000;
            r.id = i;
            r.name = "user-" + next() % 1000000;
            r.nested = new Nested();
            r.nested.depth = new Depth();
            r.nested.depth.value = i % 1000;
            r.note = i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i;
            r.scores = new double[4];
            for (int k = 0; k < 4; k++) r.scores[k] = (double) (2 * (next() % 200000) + 1) / 4.0;
            r.tags = new String[(int) (next() % 4)];
            for (int k = 0; k < r.tags.length; k++) r.tags[k] = "t" + next() % 50;
            return r;
        }
    }

    static Document build(int n) {
        Gen g = new Gen();
        Document d = new Document();
        d.count = n;
        d.records = new Record[n];
        for (int i = 0; i < n; i++) d.records[i] = g.record(i);
        return d;
    }

    /** The length of s in UTF-8, without encoding it. */
    static long utf8Length(String s) {
        long n = s.length();
        for (int k = 0; k < s.length(); k++) {
            char c = s.charAt(k);
            if (c >= 0x80) n += c >= 0x800 && !Character.isSurrogate(c) ? 2 : 1; // a surrogate pair: 2 + 2
        }
        return n;
    }

    static final class Counters {
        long objects, arrays, strings, stringBytes, trues, integers, quarters;

        /** A member: the bytes of its name, an ASCII field name (one byte per char). */
        void member(String name) {
            stringBytes += name.length();
        }

        void string(String s) {
            strings++;
            stringBytes += utf8Length(s);
        }

        void document(Document d) {
            objects++;
            member("count");
            integers += d.count;
            member("records");
            arrays++;
            for (Record r : d.records) record(r);
        }

        void record(Record r) {
            objects++;
            member("active");
            if (r.active) trues++;
            member("big");
            integers += r.big;
            member("id");
            integers += r.id;
            member("name");
            string(r.name);
            member("nested");
            nested(r.nested);
            member("note");
            string(r.note);
            member("scores");
            arrays++;
            for (double s : r.scores) quarters += (long) (s * 4); // the cast truncates toward zero
            member("tags");
            arrays++;
            for (String t : r.tags) string(t);
        }

        void nested(Nested n) {
            objects++;
            member("depth");
            depth(n.depth);
        }

        void depth(Depth d) {
            objects++;
            member("value");
            integers += d.value;
        }
    }

    public static void main(String[] args) {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 1000;
        Gson gson = new Gson();
        byte[] text = gson.toJson(build(n)).getBytes(StandardCharsets.UTF_8);
        Counters c = new Counters();
        for (int round = 0; round < 10; round++) {
            Document d = gson.fromJson(new String(text, StandardCharsets.UTF_8), Document.class);
            c.document(d);
        }
        System.out.println("bytes=" + 10L * text.length // the bytes of the 10 analyses
                + " objects=" + c.objects + " arrays=" + c.arrays + " strings=" + c.strings + " stringBytes=" + c.stringBytes
                + " trues=" + c.trues + " integers=" + c.integers + " quarters=" + c.quarters);
    }
}
