// jsonparse, single-threaded, table eco-single (see eco-single/README.md), C# version:
// System.Text.Json of the standard library, used as its users use it: the text is deserialized into
// the classes of the document (JsonSerializer.Deserialize), then walked.
// Builds the document of n records, writes it once, then parses the text 10 times and walks each
// document; prints the size of the text and the totals of the last walk.
// Non vérifié : écrit sans toolchain C#.
using System;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;

class JsonParse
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

    // Bytes of the member names of each object (ASCII).
    static readonly ulong DocumentKeys = (ulong)("count".Length + "records".Length);
    static readonly ulong RecordKeys = (ulong)("active".Length + "big".Length + "id".Length + "name".Length + "nested".Length + "note".Length + "scores".Length + "tags".Length);
    static readonly ulong NestedKeys = (ulong)"depth".Length;
    static readonly ulong DepthKeys = (ulong)"value".Length;

    ulong objects, arrays, strings, stringBytes, trues;
    long integers, quarters;

    void Walk(Document d)
    {
        objects++;
        arrays++;
        stringBytes += DocumentKeys;
        unchecked { integers += d.Count; }
        foreach (var r in d.Records)
        {
            objects += 3; // the record, nested and depth
            arrays += 2; // scores and tags
            stringBytes += RecordKeys + NestedKeys + DepthKeys;
            if (r.Active) trues++;
            unchecked { integers += r.Big + r.Id + r.Nested.Depth.Value; }
            strings += 2 + (ulong)r.Tags.Length;
            stringBytes += (ulong)(Encoding.UTF8.GetByteCount(r.Name) + Encoding.UTF8.GetByteCount(r.Note));
            foreach (double s in r.Scores) quarters += (long)(s * 4.0);
            foreach (string t in r.Tags) stringBytes += (ulong)Encoding.UTF8.GetByteCount(t);
        }
    }

    static void Main(string[] args)
    {
        ulong n = args.Length > 0 ? ulong.Parse(args[0]) : 1000;
        byte[] text = JsonSerializer.SerializeToUtf8Bytes(Build(n), Options);
        var last = new JsonParse();
        for (int round = 0; round < 10; round++)
        {
            var w = new JsonParse();
            w.Walk(JsonSerializer.Deserialize<Document>(text, Options));
            last = w;
        }
        Console.WriteLine("bytes=" + text.Length + " objects=" + last.objects + " arrays=" + last.arrays + " strings=" + last.strings
            + " stringBytes=" + last.stringBytes + " trues=" + last.trues + " integers=" + last.integers + " quarters=" + last.quarters);
    }
}
