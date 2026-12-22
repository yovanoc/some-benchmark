// jsonserialize, optimized table (see SPEC.md, section 5.4): the single-thread algorithm (see single/README.md),
// with the 10 rounds taken one by one from an Interlocked counter by BENCH_CPU
// System.Threading.Threads (at most 10), each with its own generator ([ThreadStatic]); the text of
// the last round is kept.
// C# version: a tree of Node objects (objects: List of (key, node) pairs; arrays: List of nodes),
// written by a hand-written recursive serializer into a growing byte[], then a hand-written
// CRC-32 on a 256-entry table.
// 10 times, builds the document of n records and writes it in compact form; prints the size
// and the CRC-32 (IEEE) of the last text.
// Non vérifié : écrit sans toolchain C#.
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Threading;

enum Kind { Bool, Int, Float, String, Array, Object }

sealed class Node
{
    public readonly Kind Kind;
    public bool B;
    public long I;
    public double F;
    public string S;
    public List<Node> Items;
    public List<(string Key, Node Value)> Members;

    public Node(Kind kind)
    {
        Kind = kind;
        if (kind == Kind.Array) Items = new List<Node>();
        if (kind == Kind.Object) Members = new List<(string, Node)>();
    }

    public static Node Boolean(bool b) => new Node(Kind.Bool) { B = b };
    public static Node Integer(long i) => new Node(Kind.Int) { I = i };
    public static Node Real(double f) => new Node(Kind.Float) { F = f };
    public static Node Text(string s) => new Node(Kind.String) { S = s };

    public Node Put(string key, Node v)
    {
        Members.Add((key, v));
        return this;
    }
}

/// Growing byte buffer, created empty for each text.
sealed class ByteBuffer
{
    public byte[] Bytes = new byte[64];
    public int Length;

    public void Add(int c)
    {
        if (Length == Bytes.Length) Array.Resize(ref Bytes, 2 * Length);
        Bytes[Length++] = (byte)c;
    }

    // shortcut: one byte per char, right for the ASCII strings of the document; other text would need UTF-8 encoding.
    public void Ascii(string s)
    {
        foreach (char c in s) Add(c);
    }
}

class JsonSerialize
{
    const int Rounds = 10;

    [ThreadStatic] static ulong state;

    static ulong Next()
    {
        unchecked { state = state * 6364136223846793005UL + 1442695040888963407UL; }
        return state >> 33;
    }

    static Node Record(ulong i)
    {
        var r = new Node(Kind.Object);
        r.Put("active", Node.Boolean(Next() % 2 == 0));
        r.Put("big", Node.Integer((long)(Next() % 1000000007) * 1000));
        r.Put("id", Node.Integer((long)i));
        r.Put("name", Node.Text("user-" + Next() % 1000000));
        r.Put("nested", new Node(Kind.Object).Put("depth", new Node(Kind.Object).Put("value", Node.Integer((long)(i % 1000)))));
        r.Put("note", Node.Text(i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i));
        var scores = new Node(Kind.Array);
        for (int k = 0; k < 4; k++) scores.Items.Add(Node.Real((double)(2 * (Next() % 200000) + 1) / 4.0));
        r.Put("scores", scores);
        ulong count = Next() % 4;
        var tags = new Node(Kind.Array);
        for (ulong k = 0; k < count; k++) tags.Items.Add(Node.Text("t" + Next() % 50));
        r.Put("tags", tags);
        return r;
    }

    static Node Build(ulong n)
    {
        state = 42;
        var root = new Node(Kind.Object);
        root.Put("count", Node.Integer((long)n));
        var records = new Node(Kind.Array);
        for (ulong i = 0; i < n; i++) records.Items.Add(Record(i));
        root.Put("records", records);
        return root;
    }

    const string Hex = "0123456789abcdef";

    static void WriteString(ByteBuffer output, string s)
    {
        output.Add('"');
        foreach (char c in s)
        {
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
                        output.Ascii("\\u00");
                        output.Add(Hex[c >> 4]);
                        output.Add(Hex[c & 15]);
                    }
                    else output.Add(c);
                    break;
            }
        }
        output.Add('"');
    }

    static void Serialize(ByteBuffer output, Node n)
    {
        switch (n.Kind)
        {
            case Kind.Bool: output.Ascii(n.B ? "true" : "false"); break;
            case Kind.Int: output.Ascii(n.I.ToString(CultureInfo.InvariantCulture)); break;
            // ToString(): the shortest text that reads back the same double, no exponent for these values.
            case Kind.Float: output.Ascii(n.F.ToString(CultureInfo.InvariantCulture)); break;
            case Kind.String: WriteString(output, n.S); break;
            case Kind.Array:
                output.Add('[');
                for (int k = 0; k < n.Items.Count; k++)
                {
                    if (k > 0) output.Add(',');
                    Serialize(output, n.Items[k]);
                }
                output.Add(']');
                break;
            default:
                output.Add('{');
                for (int k = 0; k < n.Members.Count; k++)
                {
                    if (k > 0) output.Add(',');
                    WriteString(output, n.Members[k].Key);
                    output.Add(':');
                    Serialize(output, n.Members[k].Value);
                }
                output.Add('}');
                break;
        }
    }

    static int Threads() =>
        Math.Min(int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount, Rounds);

    static void Main(string[] args)
    {
        ulong n = args.Length > 0 ? ulong.Parse(args[0]) : 1000;
        ByteBuffer text = null;
        int next = -1;
        var running = new Thread[Threads()];
        for (int t = 0; t < running.Length; t++)
        {
            running[t] = new Thread(() =>
            {
                for (int round; (round = Interlocked.Increment(ref next)) < Rounds; )
                {
                    var output = new ByteBuffer();
                    Serialize(output, Build(n));
                    if (round == Rounds - 1) text = output;
                }
            });
            running[t].Start();
        }
        foreach (var t in running) t.Join();
        var table = new uint[256];
        for (uint k = 0; k < 256; k++)
        {
            uint c = k;
            for (int j = 0; j < 8; j++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            table[k] = c;
        }
        uint crc = 0xFFFFFFFFu;
        for (int i = 0; i < text.Length; i++) crc = table[(crc ^ text.Bytes[i]) & 0xFF] ^ (crc >> 8);
        Console.WriteLine("bytes=" + text.Length + " crc32=" + (crc ^ 0xFFFFFFFFu));
    }
}
