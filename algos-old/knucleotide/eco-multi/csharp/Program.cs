// k-nucleotide, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose count of each length k is split into
// BENCH_CPU contiguous runs of positions, one thread per run (created then joined for every k),
// each counting into its own hash table; the main thread then adds the tables together.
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

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    static Dictionary<long, int> TableOf(byte[] seq, int len, int k)
    {
        int positions = Math.Max(len - k + 1, 0), nt = Threads();
        var tables = new Dictionary<long, int>[nt];
        var running = new Thread[nt];
        for (int t = 0; t < nt; t++)
        {
            int slot = t, first = (int)((long)positions * t / nt), last = (int)((long)positions * (t + 1) / nt);
            tables[t] = new Dictionary<long, int>();
            running[t] = new Thread(() => Count(seq, k, first, last, tables[slot]));
            running[t].Start();
        }
        foreach (var t in running) t.Join();
        for (int t = 1; t < nt; t++)
        {
            foreach (var e in tables[t])
            {
                tables[0].TryGetValue(e.Key, out int n);
                tables[0][e.Key] = n + e.Value;
            }
        }
        return tables[0];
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
