// k-nucleotide, eco-single table (SPEC.md, annex A.7), one thread: the sequence THREE is read from
// standard input, each letter converted once to a code 0-3. For each length k, the key of every
// k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits) and counted in the
// standard hash table of the language, a Dictionary<long, int> with its default comparer. Prints
// the frequencies of the 1-mers and 2-mers, then for each of 5 motifs its count and the number of
// keys of its table.

using System.Globalization;
using System.Text;

public static class Program
{
    static byte Code(byte c)
    {
        switch (c)
        {
            case (byte)'A': case (byte)'a': return 0;
            case (byte)'C': case (byte)'c': return 1;
            case (byte)'G': case (byte)'g': return 2;
            case (byte)'T': case (byte)'t': return 3;
            default: throw new InvalidDataException("not a nucleotide: " + (char)c);
        }
    }

    static void Count(byte[] seq, int k, int first, int last, Dictionary<long, int> table)
    {
        for (int i = first; i < last; i++)
        {
            long key = 0;
            for (int j = i; j < i + k; j++) key = key * 4 + seq[j];
            table.TryGetValue(key, out int n);
            table[key] = n + 1;
        }
    }

    static Dictionary<long, int> TableOf(byte[] seq, int k)
    {
        var table = new Dictionary<long, int>();
        Count(seq, k, 0, Math.Max(seq.Length - k + 1, 0), table);
        return table;
    }

    static void Frequencies(StringBuilder output, byte[] seq, int k)
    {
        var entries = new List<KeyValuePair<long, int>>(TableOf(seq, k));
        entries.Sort((a, b) => a.Value != b.Value ? b.Value.CompareTo(a.Value) : a.Key.CompareTo(b.Key));
        double total = Math.Max(seq.Length - k + 1, 0);
        foreach (var e in entries)
        {
            for (int j = 0; j < k; j++) output.Append("ACGT"[(int)((e.Key >> (2 * (k - 1 - j))) & 3)]);
            // Since .NET Core 3.0, "F3" rounds from the exact binary value, as SPEC.md §4.7 asks.
            output.Append(' ').Append((100.0 * e.Value / total).ToString("F3", CultureInfo.InvariantCulture)).Append('\n');
        }
        output.Append('\n');
    }

    static void Occurrences(StringBuilder output, byte[] seq, string motif)
    {
        var table = TableOf(seq, motif.Length);
        long key = 0;
        foreach (char c in motif) key = key * 4 + Code((byte)c);
        table.TryGetValue(key, out int n);
        output.Append(n).Append('\t').Append(motif).Append('\t').Append(table.Count).Append('\n');
    }

    /// The lines after the one that starts with ">THREE", up to the next '>' line, as codes 0-3.
    static byte[] ReadSequence()
    {
        var memory = new MemoryStream();
        using (var stdin = Console.OpenStandardInput()) stdin.CopyTo(memory);
        byte[] input = memory.GetBuffer();
        int size = (int)memory.Length;
        byte[] seq = new byte[size];
        int len = 0;
        bool inside = false;
        int start = 0;
        while (start < size)
        {
            int end = Array.IndexOf(input, (byte)'\n', start, size - start);
            if (end < 0) end = size;
            if (input[start] == (byte)'>')
            {
                if (inside) break;
                inside = Encoding.ASCII.GetString(input, start, end - start).StartsWith(">THREE", StringComparison.Ordinal);
            }
            else if (inside)
            {
                for (int i = start; i < end; i++) seq[len++] = Code(input[i]);
            }
            start = end + 1;
        }
        Array.Resize(ref seq, len);
        return seq;
    }

    public static void Main()
    {
        byte[] seq = ReadSequence();
        var output = new StringBuilder();
        Frequencies(output, seq, 1);
        Frequencies(output, seq, 2);
        foreach (string motif in new[] { "GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT" })
            Occurrences(output, seq, motif);
        byte[] bytes = Encoding.ASCII.GetBytes(output.ToString());
        using var stdout = Console.OpenStandardOutput();
        stdout.Write(bytes, 0, bytes.Length);
    }
}
