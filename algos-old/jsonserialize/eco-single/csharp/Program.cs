// jsonserialize, single-threaded, table eco-single (see eco-single/README.md), C# version:
// System.Text.Json of the standard library, used as its users use it: the document is built in its
// classes, then serialized (JsonSerializer.SerializeToUtf8Bytes).
// 10 times, builds the document of n records and writes it in compact form; prints the size and
// the CRC-32 (IEEE) of the last text.
// Non vérifié : écrit sans toolchain C#.
using System;
using System.Text.Encodings.Web;
using System.Text.Json;

class JsonSerialize
{
    // camelCase: the member names of the document; relaxed escaping: quotes written as \", like the other versions.
    static readonly JsonSerializerOptions Options = new JsonSerializerOptions
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase,
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
    };

    // The document of n records (eco-single/README.md); System.Text.Json writes the properties in this order.
    public sealed class Depth { public long Value { get; set; } }
    public sealed class Nested { public Depth Depth { get; set; } }
    public sealed class Record
    {
        public bool Active { get; set; }
        public long Big { get; set; }
        public long Id { get; set; }
        public string Name { get; set; }
        public Nested Nested { get; set; }
        public string Note { get; set; }
        public double[] Scores { get; set; }
        public string[] Tags { get; set; }
    }
    public sealed class Document
    {
        public long Count { get; set; }
        public Record[] Records { get; set; }
    }

    static ulong state;

    static ulong Next()
    {
        unchecked { state = state * 6364136223846793005UL + 1442695040888963407UL; }
        return state >> 33;
    }

    static Record MakeRecord(ulong i)
    {
        var r = new Record();
        r.Active = Next() % 2 == 0;
        r.Big = (long)(Next() % 1000000007) * 1000;
        r.Id = (long)i;
        r.Name = "user-" + Next() % 1000000;
        r.Nested = new Nested { Depth = new Depth { Value = (long)(i % 1000) } };
        r.Note = i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i;
        r.Scores = new double[4];
        for (int k = 0; k < 4; k++) r.Scores[k] = (double)(2 * (Next() % 200000) + 1) / 4.0;
        r.Tags = new string[Next() % 4];
        for (int k = 0; k < r.Tags.Length; k++) r.Tags[k] = "t" + Next() % 50;
        return r;
    }

    static Document Build(ulong n)
    {
        state = 42;
        var records = new Record[n];
        for (ulong i = 0; i < n; i++) records[i] = MakeRecord(i);
        return new Document { Count = (long)n, Records = records };
    }

    static void Main(string[] args)
    {
        ulong n = args.Length > 0 ? ulong.Parse(args[0]) : 1000;
        byte[] text = new byte[0];
        for (int round = 0; round < 10; round++) text = JsonSerializer.SerializeToUtf8Bytes(Build(n), Options);
        var table = new uint[256];
        for (uint k = 0; k < 256; k++)
        {
            uint c = k;
            for (int j = 0; j < 8; j++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            table[k] = c;
        }
        uint crc = 0xFFFFFFFFu;
        foreach (byte b in text) crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8);
        Console.WriteLine("bytes=" + text.Length + " crc32=" + (crc ^ 0xFFFFFFFFu));
    }
}
