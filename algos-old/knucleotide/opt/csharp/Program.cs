// k-nucleotide, optimized table (see SPEC.md, section 5.4): the plain algorithm of the single-thread table
// (single/README.md) on standard threads with a free split. The positions of each of the 7 tasks
// (2 frequency tables, 5 motifs) are cut into BENCH_CPU blocks, each counted into its own table;
// all 7 x BENCH_CPU blocks are taken one by one from an atomic counter, the largest k first. Then
// the 7 tasks are taken one by one, the largest k first: each adds its block tables into a
// complete table and writes its lines into its own buffer, printed in order.
// The hash table is the one single/README.md imposes, written here: open addressing, ulong keys and
// uint counts in two arrays, power-of-two capacity (1024 at first), multiplicative hash, linear
// probing, doubled when more than half full.
// Non vérifié : écrit sans toolchain C#.

using System.Globalization;
using System.Text;

public static class Program
{
    /// The hash table single/README.md imposes. A slot is empty when its count is 0: every key held
    /// has been counted at least once.
    sealed class Table
    {
        public ulong[] Keys;
        public uint[] Counts;
        public int Bits, Size;

        public Table(int bits)
        {
            Bits = bits;
            Keys = new ulong[1 << bits];
            Counts = new uint[1 << bits];
        }

        int Slot(ulong key) => (int)(unchecked(key * 0x9E3779B97F4A7C15UL) >> (64 - Bits));

        public void Add(ulong key, uint n)
        {
            int mask = Counts.Length - 1, i = Slot(key);
            while (Counts[i] != 0)
            {
                if (Keys[i] == key)
                {
                    Counts[i] += n;
                    return;
                }
                i = (i + 1) & mask;
            }
            Keys[i] = key;
            Counts[i] = n;
            if (++Size * 2 > mask + 1) // more than half full: double, reinsert every entry
            {
                ulong[] oldKeys = Keys;
                uint[] oldCounts = Counts;
                Bits++;
                Size = 0;
                Keys = new ulong[1 << Bits];
                Counts = new uint[1 << Bits];
                for (int j = 0; j < oldCounts.Length; j++) if (oldCounts[j] != 0) Add(oldKeys[j], oldCounts[j]);
            }
        }

        public uint Get(ulong key)
        {
            int mask = Counts.Length - 1;
            for (int i = Slot(key); Counts[i] != 0; i = (i + 1) & mask) if (Keys[i] == key) return Counts[i];
            return 0;
        }

        public void AddAll(Table other)
        {
            for (int j = 0; j < other.Counts.Length; j++) if (other.Counts[j] != 0) Add(other.Keys[j], other.Counts[j]);
        }
    }

    static ulong Code(byte c) => c switch { (byte)'A' => 0UL, (byte)'C' => 1UL, (byte)'G' => 2UL, _ => 3UL };

    static void Count(byte[] seq, int k, int first, int last, Table table)
    {
        for (int i = first; i < last; i++)
        {
            ulong key = 0;
            for (int j = 0; j < k; j++) key = key * 4 + Code(seq[i + j]);
            table.Add(key, 1);
        }
    }

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    static void Frequencies(StringBuilder output, Table table, int len, int k)
    {
        var entries = new List<(ulong Key, uint Value)>(table.Size);
        for (int j = 0; j < table.Counts.Length; j++)
            if (table.Counts[j] != 0) entries.Add((table.Keys[j], table.Counts[j]));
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

    static void Occurrences(StringBuilder output, Table table, string motif)
    {
        ulong key = 0;
        foreach (char c in motif) key = key * 4 + Code((byte)c);
        output.Append(table.Get(key)).Append('\t').Append(motif).Append('\n');
    }

    // The 7 tasks in output order, with their length k; taken from the largest k down.
    static readonly string[] Motifs = { "GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT" };
    static readonly int[] TaskK = { 1, 2, 3, 4, 6, 12, 18 };

    static void RunThreads(int n, ThreadStart body)
    {
        var running = new Thread[n];
        for (int t = 0; t < n; t++) (running[t] = new Thread(body)).Start();
        foreach (var t in running) t.Join();
    }

    static StringBuilder[] Run(byte[] seq, int len)
    {
        int nt = Threads();
        var blocks = new Table[7 * nt]; // blocks[task * nt + b]
        int nextBlock = -1;
        RunThreads(nt, () =>
        {
            for (int n; (n = Interlocked.Increment(ref nextBlock)) < 7 * nt;)
            {
                int task = 6 - n / nt, b = n % nt, k = TaskK[task];
                long positions = Math.Max(len - k + 1, 0);
                var table = new Table(10);
                Count(seq, k, (int)(positions * b / nt), (int)(positions * (b + 1) / nt), table);
                blocks[task * nt + b] = table;
            }
        });
        var texts = new StringBuilder[7];
        int nextTask = -1;
        RunThreads(Math.Min(nt, 7), () =>
        {
            for (int n; (n = Interlocked.Increment(ref nextTask)) < 7;)
            {
                int task = 6 - n;
                var table = blocks[task * nt];
                for (int b = 1; b < nt; b++) table.AddAll(blocks[task * nt + b]);
                var output = new StringBuilder();
                if (task < 2) Frequencies(output, table, len, TaskK[task]);
                else Occurrences(output, table, Motifs[task - 2]);
                texts[task] = output;
            }
        });
        return texts;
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
        foreach (var text in Run(seq, len)) output.Append(text);
        using var stdout = Console.OpenStandardOutput();
        stdout.Write(Encoding.ASCII.GetBytes(output.ToString()));
    }
}
