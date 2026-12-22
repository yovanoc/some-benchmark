// jsonserialize, table eco-single (SPEC.md, annex A.6), C#: System.Text.Json (§6.4, level 1), used
// as its users use it: the document is built in its own classes (properties declared in
// alphabetical order, named by [JsonPropertyName]), then written by JsonSerializer with the default
// options but for the encoder JavaScriptEncoder.UnsafeRelaxedJsonEscaping, the one option the annex
// allows (by default a quote is written "). 10 times: builds the document of n records
// (generator from state 42) and writes it in compact UTF-8 (SerializeToUtf8Bytes). Prints the bytes
// of the 10 texts and the CRC-32 (IEEE, the single's: hand-written on a 256-entry table) of the
// last one.
using System.Globalization;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Serialization;

// The document; System.Text.Json writes the properties in this order, the alphabetical one.
public sealed class Document
{
    [JsonPropertyName("count")] public long Count { get; init; }
    [JsonPropertyName("records")] public Entry[] Records { get; init; }
}

public sealed class Entry
{
    [JsonPropertyName("active")] public bool Active { get; init; }
    [JsonPropertyName("big")] public long Big { get; init; }
    [JsonPropertyName("id")] public long Id { get; init; }
    [JsonPropertyName("name")] public string Name { get; init; }
    [JsonPropertyName("nested")] public Nested Nested { get; init; }
    [JsonPropertyName("note")] public string Note { get; init; }
    [JsonPropertyName("scores")] public double[] Scores { get; init; }
    [JsonPropertyName("tags")] public string[] Tags { get; init; }
}

public sealed class Nested
{
    [JsonPropertyName("depth")] public Depth Depth { get; init; }
}

public sealed class Depth
{
    [JsonPropertyName("value")] public long Value { get; init; }
}

/// state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33.
sealed class Gen
{
    ulong state = 42;

    ulong Next()
    {
        state = unchecked(state * 6364136223846793005UL + 1442695040888963407UL);
        return state >> 33;
    }

    /// Record i, each draw in writing order (the count of tags before the tags).
    public Entry Record(int i)
    {
        bool active = Next() % 2 == 0;
        long big = (long)(Next() % 1000000007) * 1000;
        string name = $"user-{Next() % 1000000}";
        string note = i % 16 == 0 ? "line\n\"quoted\"\\end" : $"note {i}";
        var scores = new double[4];
        for (int k = 0; k < 4; k++) scores[k] = (2 * (Next() % 200000) + 1) / 4.0;
        var tags = new string[Next() % 4];
        for (int k = 0; k < tags.Length; k++) tags[k] = $"t{Next() % 50}";
        return new Entry
        {
            Active = active, Big = big, Id = i, Name = name,
            Nested = new Nested { Depth = new Depth { Value = i % 1000 } },
            Note = note, Scores = scores, Tags = tags,
        };
    }
}

static class Program
{
    // The one option besides the defaults (SPEC.md, annex A.6): a quote is written \" rather than ".
    static readonly JsonSerializerOptions Options = new() { Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping };

    static Document Build(int n)
    {
        var g = new Gen();
        var records = new Entry[n];
        for (int i = 0; i < n; i++) records[i] = g.Record(i);
        return new Document { Count = n, Records = records };
    }

    /// CRC-32 (IEEE): the table of the reflected polynomial 0xEDB88320, then one step per byte.
    static uint Crc32(byte[] text)
    {
        var table = new uint[256];
        for (uint k = 0; k < 256; k++)
        {
            uint c = k;
            for (int j = 0; j < 8; j++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
            table[k] = c;
        }
        uint crc = 0xFFFFFFFFu;
        foreach (byte o in text) crc = table[(crc ^ o) & 0xFF] ^ (crc >> 8);
        return crc ^ 0xFFFFFFFFu;
    }

    static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0], CultureInfo.InvariantCulture) : 1000;
        long bytes = 0;
        byte[] last = null;
        for (int round = 0; round < 10; round++)
        {
            byte[] text = JsonSerializer.SerializeToUtf8Bytes(Build(n), Options);
            bytes += text.Length;
            last = text;
        }
        Console.WriteLine($"bytes={bytes} crc32={Crc32(last)}");
    }
}
