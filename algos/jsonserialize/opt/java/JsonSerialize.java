// jsonserialize, table opt (SPEC.md §5.4 and annex A.6), Java, no library. The single's algorithm,
// one round after the other: 10 times, builds the document of n records (generator from state 42)
// as a tree of nodes allocated one by one (a base class with a kind field, a subclass per kind;
// objects: ArrayList of (key, node) pairs in insertion order, arrays: ArrayList of nodes, every
// list born empty), writes it with the hand-written recursive serializer into a byte buffer born
// empty and doubled when full (strings escaped by hand and written in UTF-8, numbers through
// Long.toString and Double.toString), then drops the tree. Prints the bytes of the 10 texts and
// the CRC-32 (IEEE, hand-written on a 256-entry table) of the last one.
// One feature of §5.4, family 1, inside each round, with a fixed pool of BENCH_CPU threads and
// contiguous blocks of records: the generator runs on the main thread, in order, and keeps its
// draws (as fasta's multi does); each task builds one block of records from them, appended in
// order to the records array. The serializer splits an array of at least PAR_MIN elements into
// blocks, each written by its own task into its own buffer, appended in order to the text.

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public final class JsonSerialize {
    /** The smallest array whose elements are written by several threads. */
    static final int PAR_MIN = 256;

    static final int BOOL = 0, INT = 1, FLOAT = 2, STRING = 3, ARRAY = 4, OBJECT = 5;

    /** A node, allocated one by one: its kind, and the subclass of that kind. */
    abstract static class Node {
        final int kind;

        Node(int kind) {
            this.kind = kind;
        }
    }

    static final class BoolNode extends Node {
        final boolean value;

        BoolNode(boolean value) {
            super(BOOL);
            this.value = value;
        }
    }

    static final class IntNode extends Node {
        final long value;

        IntNode(long value) {
            super(INT);
            this.value = value;
        }
    }

    static final class FloatNode extends Node {
        final double value;

        FloatNode(double value) {
            super(FLOAT);
            this.value = value;
        }
    }

    static final class StringNode extends Node {
        final String value;

        StringNode(String value) {
            super(STRING);
            this.value = value;
        }
    }

    static final class ArrayNode extends Node {
        final ArrayList<Node> items = new ArrayList<>();

        ArrayNode() {
            super(ARRAY);
        }
    }

    record Pair(String key, Node value) {}

    static final class ObjectNode extends Node {
        final ArrayList<Pair> members = new ArrayList<>(); // insertion order, no hash table

        ObjectNode() {
            super(OBJECT);
        }

        void put(String key, Node value) {
            members.add(new Pair(key, value));
        }
    }

    /** state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33. */
    static final class Gen {
        long state = 42;
        int[] draws = new int[64]; // born empty, doubled when full
        int length;

        long next() {
            state = state * 6364136223846793005L + 1442695040888963407L;
            return state >>> 33;
        }

        void keep(long r) {
            if (length == draws.length) draws = Arrays.copyOf(draws, 2 * length);
            draws[length++] = (int) r;
        }

        /**
         * Keeps the draws of one record, in writing order: active, big, name and the 4 scores, the
         * count of tags, then the tags. r < 2^31 fits in an int.
         */
        void record() {
            for (int k = 0; k < 7; k++) keep(next());
            long count = next();
            keep(count);
            for (long k = 0; k < count % 4; k++) keep(next());
        }
    }

    /** The draws of a block of records, taken in order. */
    static final class Draws {
        final int[] draws;
        int at;

        Draws(int[] draws, int at) {
            this.draws = draws;
            this.at = at;
        }

        long next() {
            return draws[at++];
        }

        /** Record i, members in alphabetical order, as in the single. */
        Node record(int i) {
            ObjectNode r = new ObjectNode();
            r.put("active", new BoolNode(next() % 2 == 0));
            r.put("big", new IntNode((next() % 1000000007) * 1000));
            r.put("id", new IntNode(i));
            r.put("name", new StringNode("user-" + (next() % 1000000)));
            ObjectNode depth = new ObjectNode();
            depth.put("value", new IntNode(i % 1000));
            ObjectNode nested = new ObjectNode();
            nested.put("depth", depth);
            r.put("nested", nested);
            r.put("note", new StringNode(i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i));
            ArrayNode scores = new ArrayNode();
            for (int k = 0; k < 4; k++) scores.items.add(new FloatNode((2 * (next() % 200000) + 1) / 4.0));
            r.put("scores", scores);
            long count = next() % 4;
            ArrayNode tags = new ArrayNode();
            for (long k = 0; k < count; k++) tags.items.add(new StringNode("t" + (next() % 50)));
            r.put("tags", tags);
            return r;
        }
    }

    static ExecutorService pool;

    /** The start of block j of the t contiguous blocks of 0..size; block j ends where j + 1 starts. */
    static int start(int j, int t, int size) {
        return (int) ((long) j * size / t);
    }

    static Node build(int n, int t) {
        Gen g = new Gen();
        int[] starts = new int[t + 1]; // the first draw of each block, then the end
        for (int j = 0; j < t; j++) {
            starts[j] = g.length;
            for (int i = start(j, t, n); i < start(j + 1, t, n); i++) g.record();
        }
        starts[t] = g.length;
        List<CompletableFuture<ArrayList<Node>>> blocks = new ArrayList<>();
        for (int j = 0; j < t; j++) {
            Draws d = new Draws(g.draws, starts[j]);
            int from = start(j, t, n), to = start(j + 1, t, n);
            blocks.add(CompletableFuture.supplyAsync(() -> {
                ArrayList<Node> part = new ArrayList<>();
                for (int i = from; i < to; i++) part.add(d.record(i));
                return part;
            }, pool));
        }
        ArrayNode records = new ArrayNode();
        for (CompletableFuture<ArrayList<Node>> b : blocks) records.items.addAll(b.join());
        ObjectNode root = new ObjectNode();
        root.put("count", new IntNode(n));
        root.put("records", records);
        return root;
    }

    /** A byte buffer born empty, its array doubled when full. */
    static final class Bytes {
        byte[] bytes = new byte[64];
        int length;

        void add(int b) {
            if (length == bytes.length) bytes = Arrays.copyOf(bytes, 2 * length);
            bytes[length++] = (byte) b;
        }

        void add(byte[] b) {
            for (byte x : b) add(x);
        }

        void add(Bytes b) {
            if (length + b.length > bytes.length) bytes = Arrays.copyOf(bytes, Math.max(2 * bytes.length, length + b.length));
            System.arraycopy(b.bytes, 0, bytes, length, b.length);
            length += b.length;
        }

        /** The characters of s, all under 0x80: one byte each. */
        void ascii(String s) {
            for (int k = 0; k < s.length(); k++) add(s.charAt(k));
        }
    }

    static final String HEX = "0123456789abcdef";

    /**
     * Escapes quote, backslash, newline, carriage return and tab as \" \\ \n \r \t, the other
     * characters under 0x20 as a backslash, u00 and two lowercase hex digits; the rest as is, in UTF-8.
     */
    static void string(Bytes out, String s) {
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
                    } else if (c < 0x80) {
                        out.add(c);
                    } else { // the UTF-8 bytes of the code point (a surrogate pair is one), by the standard encoder
                        int end = k + 1 < s.length() && Character.isSurrogatePair(c, s.charAt(k + 1)) ? k + 2 : k + 1;
                        out.add(s.substring(k, end).getBytes(StandardCharsets.UTF_8));
                        k = end - 1;
                    }
                }
            }
        }
        out.add('"');
    }

    /**
     * The serializer of the single; with t > 1, the elements of a large array are split into t
     * contiguous blocks, each written by its own task into its own buffer, appended in order.
     */
    static void write(Bytes out, Node n, int t) {
        switch (n.kind) {
            case BOOL -> out.ascii(((BoolNode) n).value ? "true" : "false");
            case INT -> out.ascii(Long.toString(((IntNode) n).value));
            // Double.toString: the shortest text that reads back the same double, without exponent from 10^-3 to 10^7.
            case FLOAT -> out.ascii(Double.toString(((FloatNode) n).value));
            case STRING -> string(out, ((StringNode) n).value);
            case ARRAY -> {
                ArrayList<Node> items = ((ArrayNode) n).items;
                out.add('[');
                if (t > 1 && items.size() >= PAR_MIN) {
                    List<CompletableFuture<Bytes>> blocks = new ArrayList<>();
                    for (int j = 0; j < t; j++) {
                        int from = start(j, t, items.size()), to = start(j + 1, t, items.size());
                        blocks.add(CompletableFuture.supplyAsync(() -> {
                            Bytes part = new Bytes();
                            for (int k = from; k < to; k++) {
                                if (k > 0) part.add(',');
                                write(part, items.get(k), 1);
                            }
                            return part;
                        }, pool));
                    }
                    for (CompletableFuture<Bytes> b : blocks) out.add(b.join());
                } else {
                    for (int k = 0; k < items.size(); k++) {
                        if (k > 0) out.add(',');
                        write(out, items.get(k), t);
                    }
                }
                out.add(']');
            }
            default -> {
                ArrayList<Pair> members = ((ObjectNode) n).members;
                out.add('{');
                for (int k = 0; k < members.size(); k++) {
                    if (k > 0) out.add(',');
                    Pair m = members.get(k);
                    string(out, m.key());
                    out.add(':');
                    write(out, m.value(), t);
                }
                out.add('}');
            }
        }
    }

    /** CRC-32 (IEEE): the table of the reflected polynomial 0xEDB88320, then one step per byte. */
    static long crc32(Bytes text) {
        int[] table = new int[256];
        for (int k = 0; k < 256; k++) {
            int c = k;
            for (int j = 0; j < 8; j++) c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
            table[k] = c;
        }
        int crc = 0xFFFFFFFF;
        for (int i = 0; i < text.length; i++) crc = table[(crc ^ text.bytes[i]) & 0xFF] ^ (crc >>> 8);
        return Integer.toUnsignedLong(crc ^ 0xFFFFFFFF);
    }

    /** BENCH_CPU when it holds a positive number, else the processors available. */
    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
            // unset or not a number
        }
        return Runtime.getRuntime().availableProcessors();
    }

    public static void main(String[] args) {
        int n = args.length > 0 ? Integer.parseInt(args[0]) : 1000;
        int t = threads();
        try (ExecutorService p = Executors.newFixedThreadPool(t)) {
            pool = p;
            long bytes = 0;
            Bytes last = null;
            for (int round = 0; round < 10; round++) {
                Node tree = build(n, t);
                Bytes text = new Bytes();
                write(text, tree, t);
                bytes += text.length;
                last = text;
            }
            System.out.println("bytes=" + bytes + " crc32=" + crc32(last));
        }
    }
}
