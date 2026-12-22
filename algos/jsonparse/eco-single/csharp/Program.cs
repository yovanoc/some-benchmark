// jsonparse, table eco-single (SPEC.md, annex A.5), C#: System.Text.Json of the standard library
// (§6.4, level 1), used as its users use it: typed deserialization (JsonSerializer.Deserialize) into
// the classes of the document, with the default options but the encoder JavaScriptEncoder.
// UnsafeRelaxedJsonEscaping, the one option the annex allows (by default a quote would be written as
// a six-character escape, and the text would change). The JSON names come from [JsonPropertyName]
// on the properties, as Go takes them from its struct tags. Builds the document of n records and
// writes it once in UTF-8 (SerializeToUtf8Bytes), then 10 times: reads the bytes into a new
// Document, walks its properties in document order (the name of a member is its JSON name) and
// leaves it to the garbage collector. Prints the length of the text and the counters summed over
// the 10 walks.
// Not verified: written without a .NET SDK at hand, never compiled nor run.

using System.Globalization;
using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;

// The document; System.Text.Json writes the properties in their declaration order, the alphabetical one.
public sealed class Document
{
    [JsonPropertyName("count")] public long Count { get; set; }
    [JsonPropertyName("records")] public List<Record> Records { get; set; }
}

public sealed class Record
{
    [JsonPropertyName("active")] public bool Active { get; set; }
    [JsonPropertyName("big")] public long Big { get; set; }
    [JsonPropertyName("id")] public long Id { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; }
    [JsonPropertyName("nested")] public Nested Nested { get; set; }
    [JsonPropertyName("note")] public string Note { get; set; }
    [JsonPropertyName("scores")] public List<double> Scores { get; set; }
    [JsonPropertyName("tags")] public List<string> Tags { get; set; }
}

public sealed class Nested
{
    [JsonPropertyName("depth")] public Depth Depth { get; set; }
}

public sealed class Depth
{
    [JsonPropertyName("value")] public long Value { get; set; }
}

// state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
sealed class Gen
{
    ulong state = 42;

    public ulong Next()
    {
        state = unchecked(state * 6364136223846793005UL + 1442695040888963407UL);
        return state >> 33;
    }

    // Record i, each draw in writing order (the count of tags before the tags).
    public Record MakeRecord(long i)
    {
        bool active = Next() % 2 == 0;
        long big = (long)(Next() % 1000000007) * 1000;
        string name = "user-" + ((long)(Next() % 1000000)).ToString(CultureInfo.InvariantCulture);
        string note = i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i.ToString(CultureInfo.InvariantCulture);
        var scores = new List<double>(4);
        for (int k = 0; k < 4; k++) scores.Add((double)(2 * (Next() % 200000) + 1) / 4.0);
        ulong count = Next() % 4;
        var tags = new List<string>((int)count);
        for (ulong k = 0; k < count; k++) tags.Add("t" + ((long)(Next() % 50)).ToString(CultureInfo.InvariantCulture));
        return new Record
        {
            Active = active,
            Big = big,
            Id = i,
            Name = name,
            Nested = new Nested { Depth = new Depth { Value = i % 1000 } },
            Note = note,
            Scores = scores,
            Tags = tags,
        };
    }
}

sealed class Counters
{
    public long Objects, Arrays, Strings, StringBytes, Trues, Integers, Quarters;

    // A member: the bytes of its name, an ASCII JSON name (one byte per char).
    void Member(string name) => StringBytes += name.Length;

    void Str(string s)
    {
        Strings++;
        StringBytes += Encoding.UTF8.GetByteCount(s);
    }

    public void VisitDocument(Document d)
    {
        Objects++;
        Member("count");
        Integers += d.Count;
        Member("records");
        Arrays++;
        foreach (Record r in d.Records) VisitRecord(r);
    }

    void VisitRecord(Record r)
    {
        Objects++;
        Member("active");
        if (r.Active) Trues++;
        Member("big");
        Integers += r.Big;
        Member("id");
        Integers += r.Id;
        Member("name");
        Str(r.Name);
        Member("nested");
        VisitNested(r.Nested);
        Member("note");
        Str(r.Note);
        Member("scores");
        Arrays++;
        foreach (double s in r.Scores) Quarters += (long)(s * 4); // the cast truncates toward zero
        Member("tags");
        Arrays++;
        foreach (string t in r.Tags) Str(t);
    }

    void VisitNested(Nested n)
    {
        Objects++;
        Member("depth");
        VisitDepth(n.Depth);
    }

    void VisitDepth(Depth d)
    {
        Objects++;
        Member("value");
        Integers += d.Value;
    }
}

static class Program
{
    static readonly JsonSerializerOptions Options = new() { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    static Document Build(long n)
    {
        var g = new Gen();
        var records = new List<Record>((int)n);
        for (long i = 0; i < n; i++) records.Add(g.MakeRecord(i));
        return new Document { Count = n, Records = records };
    }

    static void Main(string[] args)
    {
        long n = args.Length > 0 ? long.Parse(args[0], CultureInfo.InvariantCulture) : 1000;
        byte[] text = JsonSerializer.SerializeToUtf8Bytes(Build(n), Options);
        var c = new Counters();
        for (int round = 0; round < 10; round++)
        {
            Document d = JsonSerializer.Deserialize<Document>(text, Options);
            c.VisitDocument(d);
        }
        Console.WriteLine(string.Create(CultureInfo.InvariantCulture,
            $"bytes={10L * text.Length} objects={c.Objects} arrays={c.Arrays} strings={c.Strings} stringBytes={c.StringBytes} trues={c.Trues} integers={c.Integers} quarters={c.Quarters}"));
    }
}
