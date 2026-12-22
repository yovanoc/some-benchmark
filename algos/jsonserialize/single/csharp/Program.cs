// jsonserialize, table single (SPEC.md, annex A.6), C#, no library. 10 times: builds the document
// of n records (generator from state 42) as a tree of nodes allocated one by one (a base class with
// a kind field, a subclass per kind; objects: List of (key, node) pairs in insertion order, arrays:
// List of nodes, every list born empty), writes it with a hand-written recursive serializer into a
// byte buffer born empty and doubled when full (strings escaped by hand and written in UTF-8,
// numbers through the UTF-8 TryFormat of long and double), then drops the tree. Prints the bytes
// of the 10 texts and the CRC-32 (IEEE, hand-written on a 256-entry table) of the last one.
using System.Globalization;
using System.Text;

enum NodeKind { Bool, Int, Float, String, Array, Object }

/// A node, allocated one by one: its kind, and the subclass of that kind.
abstract class Node
{
    public readonly NodeKind Kind;

    protected Node(NodeKind kind) => Kind = kind;
}

sealed class BoolNode : Node
{
    public readonly bool Value;

    public BoolNode(bool value) : base(NodeKind.Bool) => Value = value;
}

sealed class IntNode : Node
{
    public readonly long Value;

    public IntNode(long value) : base(NodeKind.Int) => Value = value;
}

sealed class FloatNode : Node
{
    public readonly double Value;

    public FloatNode(double value) : base(NodeKind.Float) => Value = value;
}

sealed class StringNode : Node
{
    public readonly string Value;

    public StringNode(string value) : base(NodeKind.String) => Value = value;
}

sealed class ArrayNode : Node
{
    public readonly List<Node> Items = new();

    public ArrayNode() : base(NodeKind.Array) { }
}

sealed class ObjectNode : Node
{
    public readonly List<(string Key, Node Value)> Members = new(); // insertion order, no hash table

    public ObjectNode() : base(NodeKind.Object) { }

    public void Put(string key, Node value) => Members.Add((key, value));
}

/// state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
sealed class Gen
{
    ulong state = 42;

    public ulong Next()
    {
        state = unchecked(state * 6364136223846793005UL + 1442695040888963407UL);
        return state >> 33;
    }

    /// Record i, members in alphabetical order, each draw in writing order (the count of tags
    /// before the tags).
    public Node Record(int i)
    {
        var r = new ObjectNode();
        r.Put("active", new BoolNode(Next() % 2 == 0));
        r.Put("big", new IntNode((long)(Next() % 1000000007) * 1000));
        r.Put("id", new IntNode(i));
        r.Put("name", new StringNode($"user-{Next() % 1000000}"));
        var depth = new ObjectNode();
        depth.Put("value", new IntNode(i % 1000));
        var nested = new ObjectNode();
        nested.Put("depth", depth);
        r.Put("nested", nested);
        r.Put("note", new StringNode(i % 16 == 0 ? "line\n\"quoted\"\\end" : $"note {i}"));
        var scores = new ArrayNode();
        for (int k = 0; k < 4; k++) scores.Items.Add(new FloatNode((2 * (Next() % 200000) + 1) / 4.0));
        r.Put("scores", scores);
        ulong count = Next() % 4;
        var tags = new ArrayNode();
        for (ulong k = 0; k < count; k++) tags.Items.Add(new StringNode($"t{Next() % 50}"));
        r.Put("tags", tags);
        return r;
    }
}

/// A byte buffer born empty, its array doubled when full.
sealed class Bytes
{
    public byte[] Data = new byte[64];
    public int Length;

    public void Add(char c)
    {
        if (Length == Data.Length) Array.Resize(ref Data, 2 * Length);
        Data[Length++] = (byte)c;
    }

    public void Add(ReadOnlySpan<byte> bytes)
    {
        Reserve(bytes.Length);
        bytes.CopyTo(Data.AsSpan(Length));
        Length += bytes.Length;
    }

    /// The decimal text of v by the standard formatter, written in place.
    public void AddInt(long v)
    {
        Reserve(20);
        v.TryFormat(Data.AsSpan(Length), out int written, provider: CultureInfo.InvariantCulture);
        Length += written;
    }

    /// The shortest text that reads back the same double (the default format since .NET Core
    /// 3.0, without exponent from 1E-05 to 1E+15), written in place.
    public void AddFloat(double v)
    {
        Reserve(32);
        v.TryFormat(Data.AsSpan(Length), out int written, provider: CultureInfo.InvariantCulture);
        Length += written;
    }

    void Reserve(int count)
    {
        if (Length + count > Data.Length) Array.Resize(ref Data, Math.Max(2 * Data.Length, Length + count));
    }
}

static class Program
{
    static Node Build(int n)
    {
        var g = new Gen();
        var records = new ArrayNode();
        for (int i = 0; i < n; i++) records.Items.Add(g.Record(i));
        var root = new ObjectNode();
        root.Put("count", new IntNode(n));
        root.Put("records", records);
        return root;
    }

    const string Hex = "0123456789abcdef";

    /// Escapes quote, backslash, newline, carriage return and tab as \" \\ \n \r \t, the other
    /// characters under 0x20 as \u00xx (lowercase hex digits); the rest as is, in UTF-8.
    static void WriteString(Bytes output, string s)
    {
        output.Add('"');
        for (int k = 0; k < s.Length; k++)
        {
            char c = s[k];
            switch (c)
            {
                case '"': output.Add('\\'); output.Add('"'); break;
                case '\\': output.Add('\\'); output.Add('\\'); break;
                case '\n': output.Add('\\'); output.Add('n'); break;
                case '\r': output.Add('\\'); output.Add('r'); break;
                case '\t': output.Add('\\'); output.Add('t'); break;
                default:
                    if (c < 0x20)
                    {
                        output.Add("\\u00"u8);
                        output.Add(Hex[c >> 4]);
                        output.Add(Hex[c & 15]);
                    }
                    else if (c < 0x80) output.Add(c);
                    else k = WriteUtf8(output, s, k);
                    break;
            }
        }
        output.Add('"');
    }

    /// The UTF-8 bytes of the code point at s[k] (a surrogate pair is one), by the standard
    /// encoder; returns the index of its last character.
    static int WriteUtf8(Bytes output, string s, int k)
    {
        int length = k + 1 < s.Length && char.IsSurrogatePair(s[k], s[k + 1]) ? 2 : 1;
        Span<byte> utf8 = stackalloc byte[4];
        output.Add(utf8[..Encoding.UTF8.GetBytes(s.AsSpan(k, length), utf8)]);
        return k + length - 1;
    }

    static void Write(Bytes output, Node n)
    {
        switch (n.Kind)
        {
            case NodeKind.Bool:
                output.Add(((BoolNode)n).Value ? "true"u8 : "false"u8);
                break;
            case NodeKind.Int:
                output.AddInt(((IntNode)n).Value);
                break;
            case NodeKind.Float:
                output.AddFloat(((FloatNode)n).Value);
                break;
            case NodeKind.String:
                WriteString(output, ((StringNode)n).Value);
                break;
            case NodeKind.Array:
            {
                List<Node> items = ((ArrayNode)n).Items;
                output.Add('[');
                for (int k = 0; k < items.Count; k++)
                {
                    if (k > 0) output.Add(',');
                    Write(output, items[k]);
                }
                output.Add(']');
                break;
            }
            default:
            {
                List<(string Key, Node Value)> members = ((ObjectNode)n).Members;
                output.Add('{');
                for (int k = 0; k < members.Count; k++)
                {
                    if (k > 0) output.Add(',');
                    WriteString(output, members[k].Key);
                    output.Add(':');
                    Write(output, members[k].Value);
                }
                output.Add('}');
                break;
            }
        }
    }

    /// CRC-32 (IEEE): the table of the reflected polynomial 0xEDB88320, then one step per byte.
    static uint Crc32(Bytes text)
    {
        var table = new uint[256];
        for (uint k = 0; k < 256; k++)
        {
            uint c = k;
            for (int j = 0; j < 8; j++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            table[k] = c;
        }
        uint crc = 0xFFFFFFFFu;
        for (int i = 0; i < text.Length; i++) crc = table[(crc ^ text.Data[i]) & 0xFF] ^ (crc >> 8);
        return crc ^ 0xFFFFFFFFu;
    }

    static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0], CultureInfo.InvariantCulture) : 1000;
        long bytes = 0;
        Bytes last = null;
        for (int round = 0; round < 10; round++)
        {
            Node tree = Build(n);
            var text = new Bytes();
            Write(text, tree);
            bytes += text.Length;
            last = text;
        }
        Console.WriteLine($"bytes={bytes} crc32={Crc32(last)}");
    }
}
