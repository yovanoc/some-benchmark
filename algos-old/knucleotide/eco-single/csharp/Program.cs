// k-nucleotide, single-threaded, the plain algorithm of the single-thread table (see
// single/README.md): sequence THREE read from standard input; for each length k, every k-mer coded
// on 2 bits per nucleotide in a 64-bit key (a loop of k at every position) and counted in the
// standard hash table of the language
// (Dictionary<long, int>).

using System.Globalization;
using System.Text;

public static class Program
{
    static long Code(byte c) => c switch { (byte)'A' => 0, (byte)'C' => 1, (byte)'G' => 2, _ => 3 };

    static void Count(byte[] seq, int k, int first, int last, Dictionary<long, int> table)
    {
        for (int i = first; i < last; i++)
        {
            long key = 0;
            for (int j = 0; j < k; j++) key = key * 4 + Code(seq[i + j]);
            table.TryGetValue(key, out int n);
            table[key] = n + 1;
        }
    }

    static Dictionary<long, int> TableOf(byte[] seq, int len, int k)
    {
        var table = new Dictionary<long, int>();
        if (len >= k) Count(seq, k, 0, len - k + 1, table);
        return table;
    }

    static void Frequencies(StringBuilder output, byte[] seq, int len, int k)
    {
        var entries = TableOf(seq, len, k).ToList();
        entries.Sort((a, b) => a.Value != b.Value ? b.Value.CompareTo(a.Value) : a.Key.CompareTo(b.Key));
        double total = len - k + 1;
        foreach (var e in entries)
        {
            var text = new StringBuilder();
            for (int j = 0; j < k; j++) text.Append("ACGT"[(int)((e.Key >> (2 * (k - 1 - j))) & 3)]);
            output.Append(text).Append(' ').Append((100.0 * e.Value / total).ToString("F3", CultureInfo.InvariantCulture)).Append('\n');
        }
        output.Append('\n');
    }

    static void Occurrences(StringBuilder output, byte[] seq, int len, string motif)
    {
        var table = TableOf(seq, len, motif.Length);
        long key = 0;
        foreach (char c in motif) key = key * 4 + Code((byte)c);
        output.Append(table.GetValueOrDefault(key)).Append('\t').Append(motif).Append('\n');
    }

    public static void Main()
    {
        var memory = new MemoryStream();
        using (var stdin = Console.OpenStandardInput()) stdin.CopyTo(memory);
        byte[] input = memory.GetBuffer();
        int size = (int)memory.Length;
        byte[] seq = new byte[size];
        int len = 0;
        bool inside = false;
        for (int pos = 0; pos < size;)
        {
            int end = Array.IndexOf(input, (byte)'\n', pos, size - pos);
            if (end < 0) end = size;
            if (input[pos] == '>')
            {
                if (inside) break;
                inside = Encoding.ASCII.GetString(input, pos, end - pos).StartsWith(">THREE", StringComparison.Ordinal);
            }
            else if (inside)
            {
                for (int i = pos; i < end; i++) seq[len++] = (byte)char.ToUpperInvariant((char)input[i]);
            }
            pos = end + 1;
        }
        var output = new StringBuilder();
        Frequencies(output, seq, len, 1);
        Frequencies(output, seq, len, 2);
        foreach (var motif in new[] { "GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT" })
            Occurrences(output, seq, len, motif);
        using var stdout = Console.OpenStandardOutput();
        stdout.Write(Encoding.ASCII.GetBytes(output.ToString()));
    }
}
