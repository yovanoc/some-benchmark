// jsonparse, opt table (SPEC.md §5.4, annex A.5): a copy of the single program, as §5.4
// allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. The
// walk of the records split into BENCH_CPU blocks, each on its own thread of a fixed pool
// (family 1), took 0.990 × the single's time on the bench machine: the parse, sequential,
// takes most of the time, and the rounds may not run in parallel (§5.4). Splitting the parse
// itself would need an extra pass over the text to find where the records start, which is
// more work. Java has no standard arena (family 7), and the -XX options are runtime tuning,
// which §5.4 forbids. The single's description follows.
//
// jsonparse, table single (SPEC.md, annex A.5), Java, no library. The program writes the document of
// n records itself as compact JSON (members in alphabetical order, every string through an escaping
// function, numbers in the standard library's shortest form) and encodes it once in UTF-8, then 10
// times: parses the bytes with a hand-written recursive-descent parser (one method per kind of
// value) into a tree of nodes allocated one by one (one object per node, a base class with a kind
// field; objects: ArrayList of (key, node) pairs in text order, arrays: ArrayList of nodes, strings
// decoded into their own buffer), walks the tree recursively and leaves it to the garbage
// collector. Prints the length of the text and the counters summed over the 10 walks.

import java.nio.charset.StandardCharsets;
import java.util.ArrayList;

public final class JsonParse {
    // ---- Writing the document ----

    /** state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33. */
    static final class Gen {
        long state = 42;

        long next() {
            state = state * 6364136223846793005L + 1442695040888963407L;
            return state >>> 33;
        }
    }

    /** A JSON string: the escapes \" \\ \n \r \t, and a six-character escape for the other control characters. */
    static void putStr(StringBuilder b, String s) {
        b.append('"');
        for (int k = 0; k < s.length(); k++) {
            char c = s.charAt(k);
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

    /** The byte before a member ('{' or ','), its name and the colon. */
    static void key(StringBuilder b, char before, String name) {
        b.append(before);
        putStr(b, name);
        b.append(':');
    }

    /** Record i, each draw of the generator in writing order (the count of tags before the tags). */
    static void record(StringBuilder b, Gen g, long i) {
        key(b, '{', "active");
        b.append(g.next() % 2 == 0);
        key(b, ',', "big");
        b.append(g.next() % 1000000007 * 1000);
        key(b, ',', "id");
        b.append(i);
        key(b, ',', "name");
        putStr(b, "user-" + g.next() % 1000000);
        key(b, ',', "nested");
        key(b, '{', "depth");
        key(b, '{', "value");
        b.append(i % 1000);
        b.append("}}");
        key(b, ',', "note");
        putStr(b, i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i);
        key(b, ',', "scores");
        b.append('[');
        for (int k = 0; k < 4; k++) {
            if (k > 0) b.append(',');
            // append(double) writes Double.toString: the shortest text that reads back the same
            // double, without exponent from 10^-3 to 10^7.
            b.append((double) (2 * (g.next() % 200000) + 1) / 4.0);
        }
        b.append(']');
        key(b, ',', "tags");
        b.append('[');
        long count = g.next() % 4;
        for (long k = 0; k < count; k++) {
            if (k > 0) b.append(',');
            putStr(b, "t" + g.next() % 50);
        }
        b.append("]}");
    }

    static byte[] document(long n) {
        Gen g = new Gen();
        StringBuilder b = new StringBuilder();
        key(b, '{', "count");
        b.append(n);
        key(b, ',', "records");
        b.append('[');
        for (long i = 0; i < n; i++) {
            if (i > 0) b.append(',');
            record(b, g, i);
        }
        b.append("]}");
        return b.toString().getBytes(StandardCharsets.UTF_8);
    }

    // ---- The tree and its parser ----

    static final int OBJECT = 0, ARRAY = 1, STRING = 2, INTEGER = 3, REAL = 4, TRUE = 5, FALSE = 6, NULL = 7;

    /** A node, allocated one by one: its kind, and the fields of its subclass (none for true, false, null). */
    static class Node {
        final int kind;

        Node(int kind) {
            this.kind = kind;
        }
    }

    /** A member: its key decoded into a buffer of the raw length, of which keyLength bytes are used. */
    record Member(byte[] key, int keyLength, Node value) {
    }

    static final class ObjectNode extends Node {
        final ArrayList<Member> members; // in text order, no hash table

        ObjectNode(ArrayList<Member> members) {
            super(OBJECT);
            this.members = members;
        }
    }

    static final class ArrayNode extends Node {
        final ArrayList<Node> items;

        ArrayNode(ArrayList<Node> items) {
            super(ARRAY);
            this.items = items;
        }
    }

    static final class StringNode extends Node {
        final byte[] bytes; // decoded UTF-8: the first length bytes of a buffer of the raw length
        final int length;

        StringNode(byte[] bytes, int length) {
            super(STRING);
            this.bytes = bytes;
            this.length = length;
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
        int length; // the decoded length of the last string()

        Parser(byte[] s) {
            this.s = s;
        }

        /** Thrown, it stops the program: its message on standard error, exit status 1. */
        IllegalStateException error() {
            return new IllegalStateException("invalid JSON at byte " + i);
        }

        /** The current byte, 0 past the end. */
        int peek() {
            return i < s.length ? s[i] : 0;
        }

        void ws() {
            for (int c = peek(); c == ' ' || c == '\t' || c == '\n' || c == '\r'; c = peek()) i++;
        }

        void expect(int c) {
            if (peek() != c) throw error();
            i++;
        }

        Node value() {
            ws();
            switch (peek()) {
                case '{':
                    return object();
                case '[':
                    return array();
                case '"': {
                    byte[] bytes = string();
                    return new StringNode(bytes, length);
                }
                case 't':
                    return literal("true", TRUE);
                case 'f':
                    return literal("false", FALSE);
                case 'n':
                    return literal("null", NULL);
                case '-', '0', '1', '2', '3', '4', '5', '6', '7', '8', '9':
                    return number();
                default:
                    throw error();
            }
        }

        Node object() {
            expect('{');
            ArrayList<Member> members = new ArrayList<>();
            ws();
            if (peek() == '}') {
                i++;
                return new ObjectNode(members);
            }
            while (true) {
                ws();
                byte[] key = string();
                int keyLength = length;
                ws();
                expect(':');
                members.add(new Member(key, keyLength, value()));
                ws();
                switch (peek()) {
                    case ',' -> i++;
                    case '}' -> {
                        i++;
                        return new ObjectNode(members);
                    }
                    default -> throw error();
                }
            }
        }

        Node array() {
            expect('[');
            ArrayList<Node> items = new ArrayList<>();
            ws();
            if (peek() == ']') {
                i++;
                return new ArrayNode(items);
            }
            while (true) {
                items.add(value());
                ws();
                switch (peek()) {
                    case ',' -> i++;
                    case ']' -> {
                        i++;
                        return new ArrayNode(items);
                    }
                    default -> throw error();
                }
            }
        }

        /**
         * The string at the current quote, decoded into a new buffer of its raw length (the decoded
         * text is never longer), its decoded length left in length; ends after the closing quote.
         */
        byte[] string() {
            expect('"');
            int end = i;
            while (true) {
                if (end >= s.length) {
                    i = end;
                    throw error(); // the end of the text
                }
                int c = s[end] & 0xFF;
                if (c == '"') break;
                if (c == '\\') {
                    end += 2;
                } else if (c >= 0x20) {
                    end++;
                } else {
                    i = end;
                    throw error(); // a control character
                }
            }
            byte[] out = new byte[end - i];
            int o = 0;
            while (i < end) {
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
                    case 'u' -> o = unicode(out, o);
                    default -> {
                        i--;
                        throw error();
                    }
                }
            }
            i++;
            length = o;
            return out;
        }

        /**
         * The four hexadecimal digits of a u escape, a surrogate pair joined, written in UTF-8 at
         * out[o]; returns the new end of out.
         */
        int unicode(byte[] out, int o) {
            int c = hex4();
            if (c >= 0xD800 && c < 0xDC00 && i + 1 < s.length && s[i] == '\\' && s[i + 1] == 'u') {
                int at = i;
                i += 2;
                int low = hex4();
                if (low >= 0xDC00 && low < 0xE000) {
                    c = 0x10000 + ((c - 0xD800) << 10) + (low - 0xDC00);
                } else {
                    i = at; // not a pair: that escape is read on its own
                }
            }
            if (c >= 0xD800 && c < 0xE000) throw error(); // a lone surrogate
            if (c < 0x80) {
                out[o++] = (byte) c;
            } else if (c < 0x800) {
                out[o++] = (byte) (0xC0 | (c >> 6));
                out[o++] = (byte) (0x80 | (c & 0x3F));
            } else if (c < 0x10000) {
                out[o++] = (byte) (0xE0 | (c >> 12));
                out[o++] = (byte) (0x80 | ((c >> 6) & 0x3F));
                out[o++] = (byte) (0x80 | (c & 0x3F));
            } else {
                out[o++] = (byte) (0xF0 | (c >> 18));
                out[o++] = (byte) (0x80 | ((c >> 12) & 0x3F));
                out[o++] = (byte) (0x80 | ((c >> 6) & 0x3F));
                out[o++] = (byte) (0x80 | (c & 0x3F));
            }
            return o;
        }

        int hex4() {
            int v = 0;
            for (int k = 0; k < 4; k++) {
                int d = Character.digit(peek(), 16);
                if (d < 0) throw error();
                v = v << 4 | d;
                i++;
            }
            return v;
        }

        /**
         * -?(0|[1-9][0-9]*)(.[0-9]+)?([eE][+-]?[0-9]+)? : without '.', 'e' or 'E', an int64
         * accumulated digit by digit; else a double, converted by the standard library.
         */
        Node number() {
            int start = i;
            boolean negative = peek() == '-';
            if (negative) i++;
            long v = 0; // built negative, so that Long.MIN_VALUE fits
            boolean overflow = false;
            int c = peek();
            if (c == '0') {
                i++;
            } else if (c >= '1' && c <= '9') {
                for (; c >= '0' && c <= '9'; c = peek()) {
                    int d = c - '0';
                    if (v < Long.MIN_VALUE / 10 || v * 10 < Long.MIN_VALUE + d) {
                        overflow = true; // an error only if the number is an integer
                    } else {
                        v = v * 10 - d;
                    }
                    i++;
                }
            } else {
                throw error();
            }
            boolean real = false;
            if (peek() == '.') {
                real = true;
                i++;
                digits();
            }
            c = peek();
            if (c == 'e' || c == 'E') {
                real = true;
                i++;
                c = peek();
                if (c == '+' || c == '-') i++;
                digits();
            }
            if (real) {
                return new RealNode(Double.parseDouble(new String(s, start, i - start, StandardCharsets.ISO_8859_1)));
            }
            if (overflow || !negative && v == Long.MIN_VALUE) throw error(); // beyond int64
            return new IntegerNode(negative ? v : -v);
        }

        /** One digit or more. */
        void digits() {
            int c = peek();
            if (c < '0' || c > '9') throw error();
            for (; c >= '0' && c <= '9'; c = peek()) i++;
        }

        Node literal(String word, int kind) {
            if (i + word.length() > s.length) throw error();
            for (int k = 0; k < word.length(); k++) {
                if (s[i + k] != word.charAt(k)) throw error();
            }
            i += word.length();
            return new Node(kind);
        }
    }

    static Node parse(byte[] text) {
        Parser p = new Parser(text);
        Node root = p.value();
        p.ws();
        if (p.i != text.length) throw p.error();
        return root;
    }

    // ---- The walk ----

    static final class Counters {
        long objects, arrays, strings, stringBytes, trues, integers, quarters;

        void visit(Node n) {
            switch (n.kind) {
                case OBJECT -> {
                    objects++;
                    for (Member m : ((ObjectNode) n).members) {
                        stringBytes += m.keyLength();
                        visit(m.value());
                    }
                }
                case ARRAY -> {
                    arrays++;
                    for (Node v : ((ArrayNode) n).items) visit(v);
                }
                case STRING -> {
                    strings++;
                    stringBytes += ((StringNode) n).length;
                }
                case INTEGER -> integers += ((IntegerNode) n).value;
                case REAL -> quarters += (long) (((RealNode) n).value * 4); // the cast truncates toward zero
                case TRUE -> trues++;
                case FALSE, NULL -> {
                }
            }
        }
    }

    public static void main(String[] args) {
        long n = args.length > 0 ? Long.parseLong(args[0]) : 1000;
        byte[] text = document(n);
        Counters c = new Counters();
        for (int round = 0; round < 10; round++) {
            Node tree = parse(text);
            c.visit(tree);
        }
        System.out.println("bytes=" + 10L * text.length // the bytes of the 10 analyses
                + " objects=" + c.objects + " arrays=" + c.arrays + " strings=" + c.strings + " stringBytes=" + c.stringBytes
                + " trues=" + c.trues + " integers=" + c.integers + " quarters=" + c.quarters);
    }
}
