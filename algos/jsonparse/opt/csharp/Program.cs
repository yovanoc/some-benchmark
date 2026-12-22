// jsonparse, opt table (SPEC.md §5.4, annex A.5): a copy of the single program, as §5.4
// allows when no family gains 3 %; the trials and their measurements are in JOURNAL.md. The
// walk of the records split into BENCH_CPU blocks, each on its own thread of Parallel.For
// (family 1), took 1.000 × the single's time on the bench machine: the parse, sequential,
// takes most of the time, and the rounds may not run in parallel (§5.4). Splitting the parse
// itself would need an extra pass over the text to find where the records start, which is more
// work. The pairs of an object are already values (family 3), and C# has no standard arena
// (family 7). The single's description follows.
//
// jsonparse, table single (SPEC.md, annex A.5), C#, no library. The program writes the document of
// n records itself as compact JSON (members in alphabetical order, every string through an escaping
// function, numbers in the standard library's shortest form) and encodes it once in UTF-8, then 10
// times: parses the bytes with a hand-written recursive-descent parser (one method per kind of
// value) into a tree of nodes allocated one by one (one object per node, a base class with a kind
// field; objects: List of (key, node) pairs in text order, arrays: List of nodes, strings decoded
// into their own buffer), walks the tree recursively and leaves it to the garbage collector. Prints
// the length of the text and the counters summed over the 10 walks.
// Not verified: written without a .NET SDK at hand, never compiled nor run.

using System.Globalization;
using System.Text;

// ---- Writing the document ----

// state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
sealed class Gen
{
    ulong state = 42;

    public ulong Next()
    {
        state = unchecked(state * 6364136223846793005UL + 1442695040888963407UL);
        return state >> 33;
    }
}

// ---- The tree ----

enum NodeKind : byte { Object, Array, String, Integer, Real, True, False, Null }

// A node, allocated one by one: its kind, and the fields of its subclass (none for true, false, null).
class Node
{
    public readonly NodeKind Kind;

    public Node(NodeKind kind) { Kind = kind; }
}

// A member: its key decoded into a buffer of the raw length, of which KeyLength bytes are used.
readonly record struct Member(byte[] Key, int KeyLength, Node Value);

sealed class ObjectNode : Node
{
    public readonly List<Member> Members; // in text order, no hash table

    public ObjectNode(List<Member> members) : base(NodeKind.Object) { Members = members; }
}

sealed class ArrayNode : Node
{
    public readonly List<Node> Items;

    public ArrayNode(List<Node> items) : base(NodeKind.Array) { Items = items; }
}

sealed class StringNode : Node
{
    public readonly byte[] Bytes; // decoded UTF-8: the first Length bytes of a buffer of the raw length
    public readonly int Length;

    public StringNode(byte[] bytes, int length) : base(NodeKind.String)
    {
        Bytes = bytes;
        Length = length;
    }
}

sealed class IntegerNode : Node
{
    public readonly long Value;

    public IntegerNode(long value) : base(NodeKind.Integer) { Value = value; }
}

sealed class RealNode : Node
{
    public readonly double Value;

    public RealNode(double value) : base(NodeKind.Real) { Value = value; }
}

// ---- The parser ----

sealed class Parser
{
    readonly byte[] s;
    public int i;
    int length; // the decoded length of the last ParseString()

    public Parser(byte[] s) { this.s = s; }

    // Thrown, it stops the program: its message on standard error, a non-zero exit status.
    public Exception Error() => new FormatException("invalid JSON at byte " + i);

    // The current byte, 0 past the end.
    int Peek() => i < s.Length ? s[i] : 0;

    public void Ws()
    {
        for (int c = Peek(); c == ' ' || c == '\t' || c == '\n' || c == '\r'; c = Peek()) i++;
    }

    void Expect(int c)
    {
        if (Peek() != c) throw Error();
        i++;
    }

    public Node Value()
    {
        Ws();
        switch (Peek())
        {
            case '{':
                return ParseObject();
            case '[':
                return ParseArray();
            case '"':
                {
                    byte[] bytes = ParseString();
                    return new StringNode(bytes, length);
                }
            case 't':
                return ParseLiteral("true", NodeKind.True);
            case 'f':
                return ParseLiteral("false", NodeKind.False);
            case 'n':
                return ParseLiteral("null", NodeKind.Null);
            case '-': case '0': case '1': case '2': case '3': case '4':
            case '5': case '6': case '7': case '8': case '9':
                return ParseNumber();
            default:
                throw Error();
        }
    }

    Node ParseObject()
    {
        Expect('{');
        var members = new List<Member>();
        Ws();
        if (Peek() == '}')
        {
            i++;
            return new ObjectNode(members);
        }
        while (true)
        {
            Ws();
            byte[] key = ParseString();
            int keyLength = length;
            Ws();
            Expect(':');
            members.Add(new Member(key, keyLength, Value()));
            Ws();
            switch (Peek())
            {
                case ',':
                    i++;
                    break;
                case '}':
                    i++;
                    return new ObjectNode(members);
                default:
                    throw Error();
            }
        }
    }

    Node ParseArray()
    {
        Expect('[');
        var items = new List<Node>();
        Ws();
        if (Peek() == ']')
        {
            i++;
            return new ArrayNode(items);
        }
        while (true)
        {
            items.Add(Value());
            Ws();
            switch (Peek())
            {
                case ',':
                    i++;
                    break;
                case ']':
                    i++;
                    return new ArrayNode(items);
                default:
                    throw Error();
            }
        }
    }

    // The string at the current quote, decoded into a new buffer of its raw length (the decoded text
    // is never longer), its decoded length left in length; ends after the closing quote.
    byte[] ParseString()
    {
        Expect('"');
        int end = i;
        while (true)
        {
            if (end >= s.Length)
            {
                i = end;
                throw Error(); // the end of the text
            }
            int c = s[end];
            if (c == '"') break;
            if (c == '\\')
            {
                end += 2;
            }
            else if (c >= 0x20)
            {
                end++;
            }
            else
            {
                i = end;
                throw Error(); // a control character
            }
        }
        var output = new byte[end - i];
        int o = 0;
        while (i < end)
        {
            byte b = s[i++];
            if (b != '\\')
            {
                output[o++] = b;
                continue;
            }
            int e = s[i++];
            switch (e)
            {
                case '"': case '\\': case '/': output[o++] = (byte)e; break;
                case 'b': output[o++] = 8; break;
                case 'f': output[o++] = 12; break;
                case 'n': output[o++] = 10; break;
                case 'r': output[o++] = 13; break;
                case 't': output[o++] = 9; break;
                case 'u': o = Unicode(output, o); break;
                default:
                    i--;
                    throw Error();
            }
        }
        i++;
        length = o;
        return output;
    }

    // The four hexadecimal digits of a u escape, a surrogate pair joined, written in UTF-8 at
    // output[o]; returns the new end of output.
    int Unicode(byte[] output, int o)
    {
        int c = Hex4();
        if (c >= 0xD800 && c < 0xDC00 && i + 1 < s.Length && s[i] == '\\' && s[i + 1] == 'u')
        {
            int at = i;
            i += 2;
            int low = Hex4();
            if (low >= 0xDC00 && low < 0xE000) c = 0x10000 + ((c - 0xD800) << 10) + (low - 0xDC00);
            else i = at; // not a pair: that escape is read on its own
        }
        if (!Rune.IsValid(c)) throw Error(); // a lone surrogate
        return o + new Rune(c).EncodeToUtf8(output.AsSpan(o));
    }

    int Hex4()
    {
        int v = 0;
        for (int k = 0; k < 4; k++)
        {
            int c = Peek(), d;
            if (c >= '0' && c <= '9') d = c - '0';
            else if (c >= 'a' && c <= 'f') d = c - 'a' + 10;
            else if (c >= 'A' && c <= 'F') d = c - 'A' + 10;
            else throw Error();
            v = v << 4 | d;
            i++;
        }
        return v;
    }

    // -?(0|[1-9][0-9]*)(.[0-9]+)?([eE][+-]?[0-9]+)? : without '.', 'e' or 'E', an int64 accumulated
    // digit by digit; else a double, converted by the standard library.
    Node ParseNumber()
    {
        int start = i;
        bool negative = Peek() == '-';
        if (negative) i++;
        long v = 0; // built negative, so that long.MinValue fits
        bool overflow = false;
        int c = Peek();
        if (c == '0')
        {
            i++;
        }
        else if (c >= '1' && c <= '9')
        {
            for (; c >= '0' && c <= '9'; c = Peek())
            {
                int d = c - '0';
                if (v < long.MinValue / 10 || v * 10 < long.MinValue + d) overflow = true; // an error only if the number is an integer
                else v = v * 10 - d;
                i++;
            }
        }
        else
        {
            throw Error();
        }
        bool real = false;
        if (Peek() == '.')
        {
            real = true;
            i++;
            Digits();
        }
        c = Peek();
        if (c == 'e' || c == 'E')
        {
            real = true;
            i++;
            c = Peek();
            if (c == '+' || c == '-') i++;
            Digits();
        }
        if (real)
        {
            // The UTF-8 overload of double.Parse (.NET 8); a value beyond double reads as ±Infinity.
            return new RealNode(double.Parse(new ReadOnlySpan<byte>(s, start, i - start), NumberStyles.Float, CultureInfo.InvariantCulture));
        }
        if (overflow || !negative && v == long.MinValue) throw Error(); // beyond int64
        return new IntegerNode(negative ? v : -v);
    }

    // One digit or more.
    void Digits()
    {
        int c = Peek();
        if (c < '0' || c > '9') throw Error();
        for (; c >= '0' && c <= '9'; c = Peek()) i++;
    }

    Node ParseLiteral(string word, NodeKind kind)
    {
        if (i + word.Length > s.Length) throw Error();
        for (int k = 0; k < word.Length; k++)
        {
            if (s[i + k] != word[k]) throw Error();
        }
        i += word.Length;
        return new Node(kind);
    }
}

// ---- The walk ----

sealed class Counters
{
    public long Objects, Arrays, Strings, StringBytes, Trues, Integers, Quarters;

    public void Visit(Node n)
    {
        switch (n.Kind)
        {
            case NodeKind.Object:
                Objects++;
                foreach (Member m in ((ObjectNode)n).Members)
                {
                    StringBytes += m.KeyLength;
                    Visit(m.Value);
                }
                break;
            case NodeKind.Array:
                Arrays++;
                foreach (Node v in ((ArrayNode)n).Items) Visit(v);
                break;
            case NodeKind.String:
                Strings++;
                StringBytes += ((StringNode)n).Length;
                break;
            case NodeKind.Integer:
                Integers += ((IntegerNode)n).Value;
                break;
            case NodeKind.Real:
                Quarters += (long)(((RealNode)n).Value * 4); // the cast truncates toward zero
                break;
            case NodeKind.True:
                Trues++;
                break;
        }
    }
}

static class Program
{
    static string Num(long v) => v.ToString(CultureInfo.InvariantCulture);

    // "R": the shortest text that reads back the same double, without exponent from 1e-5 to 1e15.
    static string Real(double v) => v.ToString("R", CultureInfo.InvariantCulture);

    // A JSON string: the escapes \" \\ \n \r \t, and a six-character escape for the other control characters.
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

    // The byte before a member ('{' or ','), its name and the colon.
    static void Key(StringBuilder b, char before, string name)
    {
        b.Append(before);
        PutStr(b, name);
        b.Append(':');
    }

    // Record i, each draw of the generator in writing order (the count of tags before the tags).
    static void Record(StringBuilder b, Gen g, long i)
    {
        Key(b, '{', "active");
        b.Append(g.Next() % 2 == 0 ? "true" : "false");
        Key(b, ',', "big");
        b.Append(Num((long)(g.Next() % 1000000007) * 1000));
        Key(b, ',', "id");
        b.Append(Num(i));
        Key(b, ',', "name");
        PutStr(b, "user-" + Num((long)(g.Next() % 1000000)));
        Key(b, ',', "nested");
        Key(b, '{', "depth");
        Key(b, '{', "value");
        b.Append(Num(i % 1000));
        b.Append("}}");
        Key(b, ',', "note");
        PutStr(b, i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + Num(i));
        Key(b, ',', "scores");
        b.Append('[');
        for (int k = 0; k < 4; k++)
        {
            if (k > 0) b.Append(',');
            b.Append(Real((double)(2 * (g.Next() % 200000) + 1) / 4.0));
        }
        b.Append(']');
        Key(b, ',', "tags");
        b.Append('[');
        ulong count = g.Next() % 4;
        for (ulong k = 0; k < count; k++)
        {
            if (k > 0) b.Append(',');
            PutStr(b, "t" + Num((long)(g.Next() % 50)));
        }
        b.Append("]}");
    }

    static byte[] Document(long n)
    {
        var g = new Gen();
        var b = new StringBuilder();
        Key(b, '{', "count");
        b.Append(Num(n));
        Key(b, ',', "records");
        b.Append('[');
        for (long i = 0; i < n; i++)
        {
            if (i > 0) b.Append(',');
            Record(b, g, i);
        }
        b.Append("]}");
        return Encoding.UTF8.GetBytes(b.ToString());
    }

    static Node Parse(byte[] text)
    {
        var p = new Parser(text);
        Node root = p.Value();
        p.Ws();
        if (p.i != text.Length) throw p.Error();
        return root;
    }

    static void Main(string[] args)
    {
        long n = args.Length > 0 ? long.Parse(args[0], CultureInfo.InvariantCulture) : 1000;
        byte[] text = Document(n);
        var c = new Counters();
        for (int round = 0; round < 10; round++)
        {
            Node tree = Parse(text);
            c.Visit(tree);
        }
        Console.WriteLine(string.Create(CultureInfo.InvariantCulture,
            $"bytes={10L * text.Length} objects={c.Objects} arrays={c.Arrays} strings={c.Strings} stringBytes={c.StringBytes} trues={c.Trues} integers={c.Integers} quarters={c.Quarters}"));
    }
}
