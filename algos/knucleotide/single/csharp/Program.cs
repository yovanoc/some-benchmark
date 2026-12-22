// k-nucleotide, single table (SPEC.md, annex A.7), one thread: the sequence THREE is read from
// standard input, each letter converted once to a code 0-3. For each length k, the key of every
// k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits) and counted in the
// hash table the annex imposes, written here: open addressing, ulong keys and uint counts in two
// arrays, capacity 1024 at first, multiplicative hash, linear probing, doubled when more than half
// full. Prints the frequencies of the 1-mers and 2-mers, then for each of 5 motifs its count and
// the number of keys of its table.

using System.Globalization;
using System.Text;

public static class Program
{
    /// The hash table of the annex. A slot is empty when its count is 0: every key held has been
    /// counted at least once.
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
            Size++;
            if (Size * 2 > mask + 1)
            {
                // more than half full: double, reinsert every entry in slot order
                ulong[] oldKeys = Keys;
                uint[] oldCounts = Counts;
                Bits++;
                Size = 0;
                Keys = new ulong[1 << Bits];
                Counts = new uint[1 << Bits];
                for (int j = 0; j < oldCounts.Length; j++)
                    if (oldCounts[j] != 0) Add(oldKeys[j], oldCounts[j]);
            }
        }

        public uint Get(ulong key)
        {
            int mask = Counts.Length - 1;
            for (int i = Slot(key); Counts[i] != 0; i = (i + 1) & mask)
                if (Keys[i] == key) return Counts[i];
            return 0;
        }
    }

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

    static void Count(byte[] seq, int k, int first, int last, Table table)
    {
        for (int i = first; i < last; i++)
        {
            ulong key = 0;
            for (int j = i; j < i + k; j++) key = key * 4 + seq[j];
            table.Add(key, 1);
        }
    }

    static Table TableOf(byte[] seq, int k)
    {
        var table = new Table(10);
        Count(seq, k, 0, Math.Max(seq.Length - k + 1, 0), table);
        return table;
    }

    static void Frequencies(StringBuilder output, byte[] seq, int k)
    {
        var table = TableOf(seq, k);
        var entries = new List<(ulong Key, uint Value)>(table.Size);
        for (int j = 0; j < table.Counts.Length; j++)
            if (table.Counts[j] != 0) entries.Add((table.Keys[j], table.Counts[j]));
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
        ulong key = 0;
        foreach (char c in motif) key = key * 4 + Code((byte)c);
        output.Append(table.Get(key)).Append('\t').Append(motif).Append('\t').Append(table.Size).Append('\n');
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
