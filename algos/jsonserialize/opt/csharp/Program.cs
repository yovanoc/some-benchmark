// jsonserialize, table opt (SPEC.md §5.4 and annex A.6), C#, no library. The single's algorithm,
// one round after the other: 10 times, builds the document of n records (generator from state 42)
// as a tree of nodes allocated one by one (a base class with a kind field, a subclass per kind;
// objects: List of (key, node) pairs in insertion order, arrays: List of nodes, every list born
// empty), writes it with the hand-written recursive serializer into a byte buffer born empty and
// doubled when full (strings escaped by hand and written in UTF-8, numbers through the UTF-8
// TryFormat of long and double), then drops the tree. Prints the bytes of the 10 texts and the
// CRC-32 (IEEE, hand-written on a 256-entry table) of the last one.
// One feature of §5.4, family 1, inside each round, with BENCH_CPU tasks (Task.Run) and contiguous
// blocks of records: the generator runs on the main thread, in order, and keeps its draws (as
// fasta's multi does); each task builds one block of records from them, appended in order to the
// records array. The serializer splits an array of at least ParMin elements into blocks, each
// written by its own task into its own buffer, appended in order to the text.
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
    public uint[] Kept = new uint[64]; // born empty, doubled when full
    public int Length;

    ulong Next()
    {
        state = unchecked(state * 6364136223846793005UL + 1442695040888963407UL);
        return state >> 33;
    }

    void Keep(ulong r)
    {
        if (Length == Kept.Length) Array.Resize(ref Kept, 2 * Length);
        Kept[Length++] = (uint)r;
    }

    /// Keeps the draws of one record, in writing order: active, big, name and the 4 scores, the
    /// count of tags, then the tags. r < 2^31 fits in a uint.
    public void Record()
    {
        for (int k = 0; k < 7; k++) Keep(Next());
        ulong count = Next();
        Keep(count);
        for (ulong k = 0; k < count % 4; k++) Keep(Next());
    }
}

/// The draws of a block of records, taken in order.
sealed class Draws
{
    readonly uint[] kept;
    int at;

    public Draws(uint[] kept, int at)
    {
        this.kept = kept;
        this.at = at;
    }

    ulong Next() => kept[at++];

    /// Record i, members in alphabetical order, as in the single.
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

    public void Add(Bytes other) => Add(other.Data.AsSpan(0, other.Length));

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
    /// The smallest array whose elements are written by several tasks.
    const int ParMin = 256;

    /// The start of block j of the t contiguous blocks of 0..size; block j ends where j + 1 starts.
    static int Start(int j, int t, int size) => (int)((long)j * size / t);

    static Node Build(int n, int t)
    {
        var g = new Gen();
        var starts = new int[t + 1]; // the first draw of each block, then the end
        for (int j = 0; j < t; j++)
        {
            starts[j] = g.Length;
            for (int i = Start(j, t, n); i < Start(j + 1, t, n); i++) g.Record();
        }
        starts[t] = g.Length;
        var blocks = new Task<List<Node>>[t];
        for (int j = 0; j < t; j++)
        {
            var d = new Draws(g.Kept, starts[j]);
            int from = Start(j, t, n), to = Start(j + 1, t, n);
            blocks[j] = Task.Run(() =>
            {
                var part = new List<Node>();
                for (int i = from; i < to; i++) part.Add(d.Record(i));
                return part;
            });
        }
        var records = new ArrayNode();
        foreach (Task<List<Node>> b in blocks) records.Items.AddRange(b.Result);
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

    /// The serializer of the single; with t > 1, the elements of a large array are split into t
    /// contiguous blocks, each written by its own task into its own buffer, appended in order.
    static void Write(Bytes output, Node n, int t)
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
                if (t > 1 && items.Count >= ParMin)
                {
                    var blocks = new Task<Bytes>[t];
                    for (int j = 0; j < t; j++)
                    {
                        int from = Start(j, t, items.Count), to = Start(j + 1, t, items.Count);
                        blocks[j] = Task.Run(() =>
                        {
                            var part = new Bytes();
                            for (int k = from; k < to; k++)
                            {
                                if (k > 0) part.Add(',');
                                Write(part, items[k], 1);
                            }
                            return part;
                        });
                    }
                    foreach (Task<Bytes> b in blocks) output.Add(b.Result);
                }
                else
                {
                    for (int k = 0; k < items.Count; k++)
                    {
                        if (k > 0) output.Add(',');
                        Write(output, items[k], t);
                    }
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
                    Write(output, members[k].Value, t);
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

    /// BENCH_CPU when it holds a positive number, else the processors available.
    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0], CultureInfo.InvariantCulture) : 1000;
        int t = Threads();
        long bytes = 0;
        Bytes last = null;
        for (int round = 0; round < 10; round++)
        {
            Node tree = Build(n, t);
            var text = new Bytes();
            Write(text, tree, t);
            bytes += text.Length;
            last = text;
        }
        Console.WriteLine($"bytes={bytes} crc32={Crc32(last)}");
    }
}
