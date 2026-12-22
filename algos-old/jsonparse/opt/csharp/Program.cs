// jsonparse, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (single/README.md), with
// the 10 parse-and-walk rounds taken one by one from an Interlocked counter by BENCH_CPU Threads (at
// most 10); each round parses its own tree (one object per node), walks it and drops it; the totals
// of round 9 are printed. The generator stays static: the document is written once, before the threads.
// Non vérifié : écrit sans toolchain C#.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;
using System.Threading;

class JsonParse
{
    // ---- Writing the document ----

    static ulong state;

    static ulong Next()
    {
        state = state * 6364136223846793005UL + 1442695040888963407UL;
        return state >> 33;
    }

    static string Num(long v) => v.ToString(CultureInfo.InvariantCulture);
    static string Num(ulong v) => v.ToString(CultureInfo.InvariantCulture);

    // A JSON string: quotes, \" \\ and control characters escaped.
    static void PutStr(StringBuilder b, string s)
    {
        b.Append('"');
        foreach (char c in s)
        {
            switch (c)
            {
                case '"': b.Append("\\\""); break;
                case '\\': b.Append("\\\\"); break;
                case '\n': b.Append("\\n"); break;
                case '\r': b.Append("\\r"); break;
                case '\t': b.Append("\\t"); break;
                default:
                    if (c < 0x20) b.Append("\\u").Append(((int)c).ToString("x4", CultureInfo.InvariantCulture));
                    else b.Append(c);
                    break;
            }
        }
        b.Append('"');
    }

    static void Record(StringBuilder b, ulong i)
    {
        b.Append("{\"active\":").Append(Next() % 2 == 0 ? "true" : "false");
        b.Append(",\"big\":").Append(Num((long)(Next() % 1000000007) * 1000));
        b.Append(",\"id\":").Append(Num(i));
        b.Append(",\"name\":");
        PutStr(b, "user-" + Num(Next() % 1000000));
        b.Append(",\"nested\":{\"depth\":{\"value\":").Append(Num(i % 1000)).Append("}},\"note\":");
        PutStr(b, i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + Num(i));
        b.Append(",\"scores\":[");
        for (int k = 0; k < 4; k++)
        {
            if (k > 0) b.Append(',');
            // "R": the shortest form, here an exact quarter without trailing zeros.
            b.Append(((double)(2 * (Next() % 200000) + 1) / 4.0).ToString("R", CultureInfo.InvariantCulture));
        }
        b.Append("],\"tags\":[");
        ulong count = Next() % 4;
        for (ulong k = 0; k < count; k++)
        {
            if (k > 0) b.Append(',');
            PutStr(b, "t" + Num(Next() % 50));
        }
        b.Append("]}");
    }

    static byte[] Build(ulong n)
    {
        state = 42;
        var b = new StringBuilder();
        b.Append("{\"count\":").Append(Num(n)).Append(",\"records\":[");
        for (ulong i = 0; i < n; i++)
        {
            if (i > 0) b.Append(',');
            Record(b, i);
        }
        b.Append("]}");
        return Encoding.UTF8.GetBytes(b.ToString());
    }

    // ---- The tree and its parser ----

    enum Kind : byte { Object, Array, String, Integer, Real, True, False, Null }

    class Node
    {
        public readonly Kind Kind;
        public Node(Kind kind) { Kind = kind; }
    }

    readonly struct Member
    {
        public readonly byte[] Key;
        public readonly Node Value;
        public Member(byte[] key, Node value) { Key = key; Value = value; }
    }

    sealed class ObjectNode : Node
    {
        public readonly List<Member> Members = new List<Member>(); // in text order
        public ObjectNode() : base(Kind.Object) { }
    }

    sealed class ArrayNode : Node
    {
        public readonly List<Node> Items = new List<Node>();
        public ArrayNode() : base(Kind.Array) { }
    }

    sealed class StringNode : Node
    {
        public readonly byte[] Bytes; // decoded UTF-8
        public StringNode(byte[] bytes) : base(Kind.String) { Bytes = bytes; }
    }

    sealed class IntegerNode : Node
    {
        public readonly long Value;
        public IntegerNode(long value) : base(Kind.Integer) { Value = value; }
    }

    sealed class RealNode : Node
    {
        public readonly double Value;
        public RealNode(double value) : base(Kind.Real) { Value = value; }
    }

    sealed class Parser
    {
        readonly byte[] s;
        public int i;

        public Parser(byte[] s) { this.s = s; }

        public Exception Fail() => new FormatException("invalid JSON at byte " + i);

        int Peek() => i < s.Length ? s[i] : 0;

        public void Ws()
        {
            for (int c = Peek(); c == ' ' || c == '\t' || c == '\n' || c == '\r'; c = Peek()) i++;
        }

        void Expect(int c)
        {
            if (Peek() != c) throw Fail();
            i++;
        }

        int Hex4()
        {
            if (i + 4 > s.Length) throw Fail();
            int v = 0;
            for (int k = 0; k < 4; k++)
            {
                int c = s[i++], d;
                if (c >= '0' && c <= '9') d = c - '0';
                else if (c >= 'a' && c <= 'f') d = c - 'a' + 10;
                else if (c >= 'A' && c <= 'F') d = c - 'A' + 10;
                else throw Fail();
                v = v << 4 | d;
            }
            return v;
        }

        // Decodes the string after its opening quote into a new buffer; ends after the closing quote.
        byte[] Str()
        {
            int end = i;
            while (true)
            {
                if (end >= s.Length) throw Fail();
                if (s[end] == '"') break;
                end += s[end] == '\\' ? 2 : 1;
            }
            var output = new byte[end - i]; // decoded never longer than raw
            int o = 0;
            while (s[i] != '"')
            {
                byte c = s[i++];
                if (c != '\\')
                {
                    output[o++] = c;
                    continue;
                }
                byte e = s[i++];
                switch (e)
                {
                    case (byte)'"': case (byte)'\\': case (byte)'/': output[o++] = e; break;
                    case (byte)'b': output[o++] = (byte)'\b'; break;
                    case (byte)'f': output[o++] = (byte)'\f'; break;
                    case (byte)'n': output[o++] = (byte)'\n'; break;
                    case (byte)'r': output[o++] = (byte)'\r'; break;
                    case (byte)'t': output[o++] = (byte)'\t'; break;
                    case (byte)'u':
                        {
                            int cp = Hex4();
                            if (cp >= 0xD800 && cp < 0xDC00 && i + 1 < s.Length && s[i] == '\\' && s[i + 1] == 'u')
                            {
                                int save = i;
                                i += 2;
                                int lo = Hex4();
                                if (lo >= 0xDC00 && lo < 0xE000) cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                                else i = save;
                            }
                            if (cp >= 0xD800 && cp < 0xE000) cp = 0xFFFD; // lone surrogate
                            if (cp < 0x80)
                            {
                                output[o++] = (byte)cp;
                            }
                            else if (cp < 0x800)
                            {
                                output[o++] = (byte)(0xC0 | cp >> 6);
                                output[o++] = (byte)(0x80 | cp & 0x3F);
                            }
                            else if (cp < 0x10000)
                            {
                                output[o++] = (byte)(0xE0 | cp >> 12);
                                output[o++] = (byte)(0x80 | cp >> 6 & 0x3F);
                                output[o++] = (byte)(0x80 | cp & 0x3F);
                            }
                            else
                            {
                                output[o++] = (byte)(0xF0 | cp >> 18);
                                output[o++] = (byte)(0x80 | cp >> 12 & 0x3F);
                                output[o++] = (byte)(0x80 | cp >> 6 & 0x3F);
                                output[o++] = (byte)(0x80 | cp & 0x3F);
                            }
                            break;
                        }
                    default: throw Fail();
                }
            }
            i++;
            if (o != output.Length) Array.Resize(ref output, o);
            return output;
        }

        Node Literal(string word, Kind kind)
        {
            if (i + word.Length > s.Length) throw Fail();
            for (int k = 0; k < word.Length; k++) if (s[i + k] != word[k]) throw Fail();
            i += word.Length;
            return new Node(kind);
        }

        public Node Value()
        {
            Ws();
            switch (Peek())
            {
                case '{':
                    {
                        i++;
                        var obj = new ObjectNode();
                        Ws();
                        if (Peek() == '}')
                        {
                            i++;
                            return obj;
                        }
                        while (true)
                        {
                            Ws();
                            Expect('"');
                            byte[] key = Str();
                            Ws();
                            Expect(':');
                            obj.Members.Add(new Member(key, Value()));
                            Ws();
                            if (Peek() == ',')
                            {
                                i++;
                                continue;
                            }
                            Expect('}');
                            return obj;
                        }
                    }
                case '[':
                    {
                        i++;
                        var arr = new ArrayNode();
                        Ws();
                        if (Peek() == ']')
                        {
                            i++;
                            return arr;
                        }
                        while (true)
                        {
                            arr.Items.Add(Value());
                            Ws();
                            if (Peek() == ',')
                            {
                                i++;
                                continue;
                            }
                            Expect(']');
                            return arr;
                        }
                    }
                case '"':
                    i++;
                    return new StringNode(Str());
                case 't': return Literal("true", Kind.True);
                case 'f': return Literal("false", Kind.False);
                case 'n': return Literal("null", Kind.Null);
                default:
                    {
                        int start = i;
                        bool neg = Peek() == '-';
                        if (neg) i++;
                        if (Peek() < '0' || Peek() > '9') throw Fail();
                        ulong v = 0; // shortcut: no overflow check, the document stays far below 2^63
                        for (int c = Peek(); c >= '0' && c <= '9'; c = Peek())
                        {
                            v = v * 10 + (ulong)(c - '0');
                            i++;
                        }
                        int d = Peek();
                        if (d == '.' || d == 'e' || d == 'E')
                        {
                            for (d = Peek(); (d >= '0' && d <= '9') || d == '.' || d == 'e' || d == 'E' || d == '+' || d == '-'; d = Peek()) i++;
                            if (!double.TryParse(new ReadOnlySpan<byte>(s, start, i - start), NumberStyles.Float, CultureInfo.InvariantCulture, out double r))
                                throw Fail();
                            return new RealNode(r);
                        }
                        return new IntegerNode(neg ? -(long)v : (long)v);
                    }
            }
        }
    }

    static Node Parse(byte[] text)
    {
        var p = new Parser(text);
        Node root = p.Value();
        p.Ws();
        if (p.i != text.Length) throw p.Fail();
        return root;
    }

    // ---- The walk ----

    long objects, arrays, strings, stringBytes, trues, integers, quarters;

    void Visit(Node n)
    {
        switch (n.Kind)
        {
            case Kind.Object:
                objects++;
                foreach (Member m in ((ObjectNode)n).Members)
                {
                    stringBytes += m.Key.Length;
                    Visit(m.Value);
                }
                break;
            case Kind.Array:
                arrays++;
                foreach (Node e in ((ArrayNode)n).Items) Visit(e);
                break;
            case Kind.String:
                strings++;
                stringBytes += ((StringNode)n).Bytes.Length;
                break;
            case Kind.Integer: integers += ((IntegerNode)n).Value; break;
            case Kind.Real: quarters += (long)(((RealNode)n).Value * 4.0); break;
            case Kind.True: trues++; break;
        }
    }

    static int Threads()
    {
        if (int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0) return t;
        return Environment.ProcessorCount;
    }

    const int Rounds = 10;

    static void Main(string[] args)
    {
        ulong n = args.Length > 0 ? ulong.Parse(args[0], CultureInfo.InvariantCulture) : 1000;
        byte[] text = Build(n);
        var walks = new JsonParse[Rounds];
        int next = -1;
        var running = new Thread[Math.Min(Threads(), Rounds)];
        for (int t = 0; t < running.Length; t++)
        {
            running[t] = new Thread(() =>
            {
                for (int round; (round = Interlocked.Increment(ref next)) < Rounds;)
                {
                    Node tree = Parse(text);
                    var w = new JsonParse();
                    w.Visit(tree);
                    walks[round] = w;
                }
            });
            running[t].Start();
        }
        foreach (Thread t in running) t.Join();
        JsonParse last = walks[Rounds - 1];
        Console.WriteLine("bytes=" + text.Length + " objects=" + last.objects + " arrays=" + last.arrays + " strings=" + last.strings
            + " stringBytes=" + last.stringBytes + " trues=" + last.trues + " integers=" + last.integers + " quarters=" + last.quarters);
    }
}
