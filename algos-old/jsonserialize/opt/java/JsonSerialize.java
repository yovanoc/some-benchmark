// jsonserialize, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (see single/README.md),
// with the 10 rounds taken one by one from an atomic counter by BENCH_CPU threads (at most 10),
// each round with its own generator object; the text of the last round is kept.
// Java version: a tree of Node objects (objects: ArrayList of (key, node) pairs; arrays: ArrayList
// of nodes), written by a hand-written recursive serializer into a growing byte[], then a
// hand-written CRC-32 on a 256-entry table.
// 10 times, builds the document of n records and writes it in compact form; prints the size
// and the CRC-32 (IEEE) of the last text.
import java.util.ArrayList;

public class JsonSerialize {
    static final int ROUNDS = 10;

    static final int BOOL = 0, INT = 1, FLOAT = 2, STRING = 3, ARRAY = 4, OBJECT = 5;

    record Pair(String key, Node value) {}

    static final class Node {
        final int kind;
        boolean b;
        long i;
        double f;
        String s;
        ArrayList<Node> items;
        ArrayList<Pair> members;

        Node(int kind) {
            this.kind = kind;
            if (kind == ARRAY) items = new ArrayList<>();
            if (kind == OBJECT) members = new ArrayList<>();
        }

        static Node bool(boolean b) { Node n = new Node(BOOL); n.b = b; return n; }
        static Node integer(long i) { Node n = new Node(INT); n.i = i; return n; }
        static Node real(double f) { Node n = new Node(FLOAT); n.f = f; return n; }
        static Node string(String s) { Node n = new Node(STRING); n.s = s; return n; }

        Node put(String key, Node v) { members.add(new Pair(key, v)); return this; }
    }

    /** Generator of one document. */
    static final class Gen {
        long state = 42;

        long next() {
            state = state * 6364136223846793005L + 1442695040888963407L;
            return state >>> 33;
        }
    }

    static Node record(Gen g, long i) {
        Node r = new Node(OBJECT);
        r.put("active", Node.bool(g.next() % 2 == 0));
        r.put("big", Node.integer((g.next() % 1000000007L) * 1000));
        r.put("id", Node.integer(i));
        r.put("name", Node.string("user-" + g.next() % 1000000));
        r.put("nested", new Node(OBJECT).put("depth", new Node(OBJECT).put("value", Node.integer(i % 1000))));
        r.put("note", Node.string(i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i));
        Node scores = new Node(ARRAY);
        for (int k = 0; k < 4; k++) scores.items.add(Node.real((double) (2 * (g.next() % 200000) + 1) / 4.0));
        r.put("scores", scores);
        long count = g.next() % 4;
        Node tags = new Node(ARRAY);
        for (long k = 0; k < count; k++) tags.items.add(Node.string("t" + g.next() % 50));
        r.put("tags", tags);
        return r;
    }

    static Node build(long n) {
        Gen g = new Gen();
        Node root = new Node(OBJECT);
        root.put("count", Node.integer(n));
        Node records = new Node(ARRAY);
        for (long i = 0; i < n; i++) records.items.add(record(g, i));
        root.put("records", records);
        return root;
    }

    /** Growing byte buffer, created empty for each text. */
    static final class Buffer {
        byte[] bytes = new byte[64];
        int length;

        void add(int c) {
            if (length == bytes.length) bytes = java.util.Arrays.copyOf(bytes, 2 * length);
            bytes[length++] = (byte) c;
        }

        // shortcut: one byte per char, right for the ASCII strings of the document; other text would need UTF-8 encoding.
        void ascii(String s) {
            for (int k = 0; k < s.length(); k++) add(s.charAt(k));
        }
    }

    static final String HEX = "0123456789abcdef";

    static void string(Buffer out, String s) {
        out.add('"');
        for (int k = 0; k < s.length(); k++) {
            char c = s.charAt(k);
            switch (c) {
                case '"' -> { out.add('\\'); out.add('"'); }
                case '\\' -> { out.add('\\'); out.add('\\'); }
                case '\n' -> { out.add('\\'); out.add('n'); }
                case '\r' -> { out.add('\\'); out.add('r'); }
                case '\t' -> { out.add('\\'); out.add('t'); }
                default -> {
                    if (c < 0x20) {
                        out.ascii("\\u00");
                        out.add(HEX.charAt(c >> 4));
                        out.add(HEX.charAt(c & 15));
                    } else {
                        out.add(c);
                    }
                }
            }
        }
        out.add('"');
    }

    static void serialize(Buffer out, Node n) {
        switch (n.kind) {
            case BOOL -> out.ascii(n.b ? "true" : "false");
            case INT -> out.ascii(Long.toString(n.i));
            // Double.toString: the shortest text that reads back the same double, no exponent between 1e-3 and 1e7.
            case FLOAT -> out.ascii(Double.toString(n.f));
            case STRING -> string(out, n.s);
            case ARRAY -> {
                out.add('[');
                for (int k = 0; k < n.items.size(); k++) {
                    if (k > 0) out.add(',');
                    serialize(out, n.items.get(k));
                }
                out.add(']');
            }
            default -> {
                out.add('{');
                for (int k = 0; k < n.members.size(); k++) {
                    if (k > 0) out.add(',');
                    Pair m = n.members.get(k);
                    string(out, m.key());
                    out.add(':');
                    serialize(out, m.value());
                }
                out.add('}');
            }
        }
    }

    static int threads() {
        int t = 0;
        try {
            t = Integer.parseInt(System.getenv("BENCH_CPU"));
        } catch (NumberFormatException e) {
            // unset or not a number: the processors available
        }
        if (t <= 0) t = Runtime.getRuntime().availableProcessors();
        return Math.min(t, ROUNDS);
    }

    static volatile Buffer last;

    public static void main(String[] args) throws InterruptedException {
        long n = args.length > 0 ? Long.parseLong(args[0]) : 1000;
        java.util.concurrent.atomic.AtomicInteger next = new java.util.concurrent.atomic.AtomicInteger();
        Thread[] running = new Thread[threads()];
        for (int t = 0; t < running.length; t++) {
            running[t] = new Thread(() -> {
                for (int round; (round = next.getAndIncrement()) < ROUNDS; ) {
                    Buffer text = new Buffer();
                    serialize(text, build(n));
                    if (round == ROUNDS - 1) last = text;
                }
            });
            running[t].start();
        }
        for (Thread t : running) t.join();
        Buffer text = last;
        int[] table = new int[256];
        for (int k = 0; k < 256; k++) {
            int c = k;
            for (int j = 0; j < 8; j++) c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
            table[k] = c;
        }
        int crc = 0xFFFFFFFF;
        for (int i = 0; i < text.length; i++) crc = table[(crc ^ text.bytes[i]) & 0xFF] ^ (crc >>> 8);
        System.out.println("bytes=" + text.length + " crc32=" + Integer.toUnsignedString(crc ^ 0xFFFFFFFF));
    }
}
