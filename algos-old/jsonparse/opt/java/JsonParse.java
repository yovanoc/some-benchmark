// jsonparse, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (single/README.md), with
// the 10 parse-and-walk rounds taken one by one from an AtomicInteger by BENCH_CPU Threads (at most
// 10); each round parses its own tree (one Java object per node), walks it and drops it; the totals
// of round 9 are printed. The generator stays static: the document is written once, before the threads.
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.concurrent.atomic.AtomicInteger;

public class JsonParse {
    // ---- Writing the document ----

    static long state;

    static long next() {
        state = state * 6364136223846793005L + 1442695040888963407L;
        return state >>> 33;
    }

    /** A JSON string: quotes, \" \\ and control characters escaped. */
    static void putStr(StringBuilder b, String s) {
        b.append('"');
        for (int i = 0; i < s.length(); i++) {
            char c = s.charAt(i);
            switch (c) {
                case '"' -> b.append("\\\"");
                case '\\' -> b.append("\\\\");
                case '\n' -> b.append("\\n");
                case '\r' -> b.append("\\r");
                case '\t' -> b.append("\\t");
                default -> {
                    if (c < 0x20) b.append(String.format("\\u%04x", (int) c));
                    else b.append(c);
                }
            }
        }
        b.append('"');
    }

    static void record(StringBuilder b, long i) {
        b.append("{\"active\":").append(next() % 2 == 0);
        b.append(",\"big\":").append(next() % 1000000007 * 1000);
        b.append(",\"id\":").append(i);
        b.append(",\"name\":");
        putStr(b, "user-" + next() % 1000000);
        b.append(",\"nested\":{\"depth\":{\"value\":").append(i % 1000).append("}},\"note\":");
        putStr(b, i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i);
        b.append(",\"scores\":[");
        for (int k = 0; k < 4; k++) {
            if (k > 0) b.append(',');
            // Double.toString: the shortest form, here an exact quarter below 10^7 (no exponent).
            b.append((double) (2 * (next() % 200000) + 1) / 4.0);
        }
        b.append("],\"tags\":[");
        long count = next() % 4;
        for (long k = 0; k < count; k++) {
            if (k > 0) b.append(',');
            putStr(b, "t" + next() % 50);
        }
        b.append("]}");
    }

    static byte[] build(long n) {
        state = 42;
        StringBuilder b = new StringBuilder();
        b.append("{\"count\":").append(n).append(",\"records\":[");
        for (long i = 0; i < n; i++) {
            if (i > 0) b.append(',');
            record(b, i);
        }
        b.append("]}");
        return b.toString().getBytes(StandardCharsets.UTF_8);
    }

    // ---- The tree and its parser ----

    static final int OBJECT = 0, ARRAY = 1, STRING = 2, INTEGER = 3, REAL = 4, TRUE = 5, FALSE = 6, NULL = 7;

    static class Node {
        final int kind;

        Node(int kind) {
            this.kind = kind;
        }
    }

    record Member(byte[] key, Node value) {
    }

    static final class ObjectNode extends Node {
        final ArrayList<Member> members = new ArrayList<>(); // in text order

        ObjectNode() {
            super(OBJECT);
        }
    }

    static final class ArrayNode extends Node {
        final ArrayList<Node> items = new ArrayList<>();

        ArrayNode() {
            super(ARRAY);
        }
    }

    static final class StringNode extends Node {
        final byte[] bytes; // decoded UTF-8

        StringNode(byte[] bytes) {
            super(STRING);
            this.bytes = bytes;
        }
    }

    static final class IntegerNode extends Node {
        final long value;

        IntegerNode(long value) {
            super(INTEGER);
            this.value = value;
        }
    }

    static final class RealNode extends Node {
        final double value;

        RealNode(double value) {
            super(REAL);
            this.value = value;
        }
    }

    static final class Parser {
        final byte[] s;
        int i;

        Parser(byte[] s) {
            this.s = s;
        }

        RuntimeException fail() {
            return new IllegalArgumentException("invalid JSON at byte " + i);
        }

        int peek() {
            return i < s.length ? s[i] : 0;
        }

        void ws() {
            for (int c = peek(); c == ' ' || c == '\t' || c == '\n' || c == '\r'; c = peek()) i++;
        }

        void expect(int c) {
            if (peek() != c) throw fail();
            i++;
        }

        int hex4() {
            if (i + 4 > s.length) throw fail();
            int v = 0;
            for (int k = 0; k < 4; k++) {
                int d = Character.digit(s[i++], 16);
                if (d < 0) throw fail();
                v = v << 4 | d;
            }
            return v;
        }

        /** Decodes the string after its opening quote into a new buffer; ends after the closing quote. */
        byte[] string() {
            int end = i;
            while (true) {
                if (end >= s.length) throw fail();
                if (s[end] == '"') break;
                end += s[end] == '\\' ? 2 : 1;
            }
            byte[] out = new byte[end - i]; // decoded never longer than raw
            int o = 0;
            while (s[i] != '"') {
                byte c = s[i++];
                if (c != '\\') {
                    out[o++] = c;
                    continue;
                }
                byte e = s[i++];
                switch (e) {
                    case '"', '\\', '/' -> out[o++] = e;
                    case 'b' -> out[o++] = '\b';
                    case 'f' -> out[o++] = '\f';
                    case 'n' -> out[o++] = '\n';
                    case 'r' -> out[o++] = '\r';
                    case 't' -> out[o++] = '\t';
                    case 'u' -> {
                        int cp = hex4();
                        if (cp >= 0xD800 && cp < 0xDC00 && i + 1 < s.length && s[i] == '\\' && s[i + 1] == 'u') {
                            int save = i;
                            i += 2;
                            int lo = hex4();
                            if (lo >= 0xDC00 && lo < 0xE000) cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                            else i = save;
                        }
                        if (cp >= 0xD800 && cp < 0xE000) cp = 0xFFFD; // lone surrogate
                        if (cp < 0x80) {
                            out[o++] = (byte) cp;
                        } else if (cp < 0x800) {
                            out[o++] = (byte) (0xC0 | cp >> 6);
                            out[o++] = (byte) (0x80 | cp & 0x3F);
                        } else if (cp < 0x10000) {
                            out[o++] = (byte) (0xE0 | cp >> 12);
                            out[o++] = (byte) (0x80 | cp >> 6 & 0x3F);
                            out[o++] = (byte) (0x80 | cp & 0x3F);
                        } else {
                            out[o++] = (byte) (0xF0 | cp >> 18);
                            out[o++] = (byte) (0x80 | cp >> 12 & 0x3F);
                            out[o++] = (byte) (0x80 | cp >> 6 & 0x3F);
                            out[o++] = (byte) (0x80 | cp & 0x3F);
                        }
                    }
                    default -> throw fail();
                }
            }
            i++;
            return o == out.length ? out : Arrays.copyOf(out, o);
        }

        Node literal(String word, int kind) {
            if (i + word.length() > s.length) throw fail();
            for (int k = 0; k < word.length(); k++) if (s[i + k] != word.charAt(k)) throw fail();
            i += word.length();
            return new Node(kind);
        }

        Node value() {
            ws();
            switch (peek()) {
                case '{': {
                    i++;
                    ObjectNode o = new ObjectNode();
                    ws();
                    if (peek() == '}') {
                        i++;
                        return o;
                    }
                    while (true) {
                        ws();
                        expect('"');
                        byte[] key = string();
                        ws();
                        expect(':');
                        o.members.add(new Member(key, value()));
                        ws();
                        if (peek() == ',') {
                            i++;
                            continue;
                        }
                        expect('}');
                        return o;
                    }
                }
                case '[': {
                    i++;
                    ArrayNode a = new ArrayNode();
                    ws();
                    if (peek() == ']') {
                        i++;
                        return a;
                    }
                    while (true) {
                        a.items.add(value());
                        ws();
                        if (peek() == ',') {
                            i++;
                            continue;
                        }
                        expect(']');
                        return a;
                    }
                }
                case '"':
                    i++;
                    return new StringNode(string());
                case 't':
                    return literal("true", TRUE);
                case 'f':
                    return literal("false", FALSE);
                case 'n':
                    return literal("null", NULL);
                default: {
                    int start = i;
                    boolean neg = peek() == '-';
                    if (neg) i++;
                    if (peek() < '0' || peek() > '9') throw fail();
                    long v = 0; // shortcut: no overflow check, the document stays far below 2^63
                    for (int c = peek(); c >= '0' && c <= '9'; c = peek()) {
                        v = v * 10 + (c - '0');
                        i++;
                    }
                    int c = peek();
                    if (c == '.' || c == 'e' || c == 'E') {
                        for (c = peek(); c >= '0' && c <= '9' || c == '.' || c == 'e' || c == 'E' || c == '+' || c == '-'; c = peek()) i++;
                        try {
                            return new RealNode(Double.parseDouble(new String(s, start, i - start, StandardCharsets.ISO_8859_1)));
                        } catch (NumberFormatException e) {
                            throw fail();
                        }
                    }
                    return new IntegerNode(neg ? -v : v);
                }
            }
        }
    }

    static Node parse(byte[] text) {
        Parser p = new Parser(text);
        Node root = p.value();
        p.ws();
        if (p.i != text.length) throw p.fail();
        return root;
    }

    // ---- The walk ----

    long objects, arrays, strings, stringBytes, trues, integers, quarters;

    void visit(Node n) {
        switch (n.kind) {
            case OBJECT -> {
                objects++;
                for (Member m : ((ObjectNode) n).members) {
                    stringBytes += m.key().length;
                    visit(m.value());
                }
            }
            case ARRAY -> {
                arrays++;
                for (Node e : ((ArrayNode) n).items) visit(e);
            }
            case STRING -> {
                strings++;
                stringBytes += ((StringNode) n).bytes.length;
            }
            case INTEGER -> integers += ((IntegerNode) n).value;
            case REAL -> quarters += (long) (((RealNode) n).value * 4.0);
            case TRUE -> trues++;
            default -> {
            }
        }
    }

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
        }
        return Runtime.getRuntime().availableProcessors();
    }

    static final int ROUNDS = 10;

    public static void main(String[] args) throws InterruptedException {
        long n = args.length > 0 ? Long.parseLong(args[0]) : 1000;
        byte[] text = build(n);
        JsonParse[] walks = new JsonParse[ROUNDS];
        AtomicInteger next = new AtomicInteger();
        Thread[] running = new Thread[Math.min(threads(), ROUNDS)];
        for (int t = 0; t < running.length; t++) {
            running[t] = new Thread(() -> {
                for (int round; (round = next.getAndIncrement()) < ROUNDS;) {
                    Node tree = parse(text);
                    JsonParse w = new JsonParse();
                    w.visit(tree);
                    walks[round] = w;
                }
            });
            running[t].start();
        }
        for (Thread t : running) t.join();
        JsonParse last = walks[ROUNDS - 1];
        System.out.println("bytes=" + text.length + " objects=" + last.objects + " arrays=" + last.arrays + " strings=" + last.strings
                + " stringBytes=" + last.stringBytes + " trues=" + last.trues + " integers=" + last.integers + " quarters=" + last.quarters);
    }
}
