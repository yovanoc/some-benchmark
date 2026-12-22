// Reference of examples/algos/zstd in C#: the same corpora and work as eco-single/c/main.c, with the
// Zstandard codec of the standard library (System.IO.Compression.ZstandardEncoder and
// ZstandardDecoder, .NET 11): one encoder per level (checksum on, content size given), one decoder,
// both reused through Reset. The corpora are generated in C#. Arguments: corpus size in MiB
// (default 8), number of timed runs (default 10). Standard output: corpus checksums and round trip
// checks; standard error: sizes, ratios and best throughputs (MB = 10^6 bytes).
// Non vérifié : écrit sans toolchain C#.
using System.Buffers;
using System.Diagnostics;
using System.IO.Compression;
using System.Text;

public static class Program
{
    private static ulong state = 0x9E3779B97F4A7C15UL;

    private static ulong Next()
    {
        state = unchecked(state * 6364136223846793005UL + 1442695040888963407UL);
        return state >> 33;
    }

    private static readonly byte[][] Words = Bytes("the", "of", "and", "to", "in", "a", "is", "that", "for", "it", "as", "was", "with",
        "be", "by", "on", "not", "he", "this", "are", "or", "his", "from", "at", "which", "but", "have", "an", "had", "they", "you",
        "were", "their", "one", "all", "we", "can", "her", "has", "there", "been", "if", "more", "when", "will", "would", "who", "so",
        "no", "compression", "stream", "window", "literal", "sequence", "offset", "entropy", "table", "state", "decoder", "encoder",
        "frame", "block", "Huffman", "checksum");

    private static readonly byte[][] Tags = Bytes("alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota",
        "kappa", "lambda", "mu", "nu", "xi", "omicron", "pi");

    private static byte[][] Bytes(params string[] strings) => strings.Select(Encoding.ASCII.GetBytes).ToArray();

    private static byte[] Text(int size)
    {
        var output = new byte[size];
        int p = 0;
        ulong column = 0, left = 0;
        bool capital = true;
        while (p < size)
        {
            if (left == 0)
            {
                left = 4 + Next() % 16;
                capital = true;
            }
            ulong r = Next();
            byte[] w = Words[(int)(((r & 63) * ((r >> 6) & 63)) >> 6)];
            if ((r >> 12) % 16 == 0) w = Encoding.ASCII.GetBytes(((r >> 16) % 100000).ToString());
            for (int i = 0; i < w.Length && p < size; i++)
            {
                byte c = w[i];
                if (i == 0 && capital && c >= 97) c -= 32;
                output[p++] = c;
            }
            capital = false;
            column += (ulong)w.Length;
            left--;
            if (left == 0 && p < size)
            {
                output[p++] = 46;
                column++;
            }
            if (p < size)
            {
                if (column >= 72)
                {
                    output[p] = 10;
                    column = 0;
                }
                else
                {
                    output[p] = 32;
                    column++;
                }
                p++;
            }
        }
        return output;
    }

    private static void Put(byte[] b, int p, ulong v, int n)
    {
        for (int i = 0; i < n; i++) b[p + i] = (byte)(v >> (8 * i));
    }

    private static byte[] Binary(int size)
    {
        var output = new byte[size];
        ulong time = 1700000000, value = 1UL << 31;
        for (int i = 0; i < size / 32; i++)
        {
            int p = i * 32;
            ulong r = Next();
            time += r % 1000;
            value = unchecked(value + (r >> 10) % 201 - 100);
            Put(output, p, (ulong)i, 4);
            Put(output, p + 4, time, 4);
            Put(output, p + 8, value, 4);
            Put(output, p + 12, ((r >> 18) % 8) * 257, 2);
            Put(output, p + 14, 1UL << (int)((r >> 21) % 4), 2);
            byte[] tag = Tags[(int)((r >> 23) % 16)];
            for (int k = 0; k < tag.Length && k < 8; k++) output[p + 16 + k] = tag[k];
            if ((r >> 27) % 2 == 0)
            {
                Put(output, p + 24, Next(), 4);
                Put(output, p + 28, Next(), 4);
            }
        }
        return output;
    }

    private static ulong Fnv(byte[] b)
    {
        ulong h = 0xCBF29CE484222325UL;
        foreach (byte c in b) h = unchecked((h ^ c) * 0x100000001B3UL);
        return h;
    }

    private static int Compress(ZstandardEncoder c, byte[] data, byte[] z)
    {
        c.Reset();
        c.SetSourceLength(data.Length);
        if (c.Compress(data, z, out _, out int written, isFinalBlock: true) != OperationStatus.Done)
            throw new InvalidOperationException("zstd compression failed");
        return written;
    }

    private static int Decompress(ZstandardDecoder d, byte[] z, int zn, byte[] back)
    {
        d.Reset();
        if (d.Decompress(z.AsSpan(0, zn), back, out _, out int written) != OperationStatus.Done)
            throw new InvalidOperationException("zstd decompression failed");
        return written;
    }

    private static void Run(string name, byte[] data, int runs)
    {
        Console.WriteLine($"{name}: {data.Length} bytes, fnv {Fnv(data):x16}");
        var back = new byte[data.Length];
        var z = new byte[ZstandardEncoder.GetMaxCompressedLength(data.Length)];
        using var d = new ZstandardDecoder();
        for (int level = 1; level <= 3; level += 2)
        {
            using var c = new ZstandardEncoder(new ZstandardCompressionOptions { Quality = level, AppendChecksum = true });
            int zn = Compress(c, data, z);
            long bestC = long.MaxValue, bestD = long.MaxValue;
            for (int k = 0; k < runs; k++)
            {
                long t0 = Stopwatch.GetTimestamp();
                zn = Compress(c, data, z);
                bestC = Math.Min(bestC, Stopwatch.GetTimestamp() - t0);
            }
            int n = Decompress(d, z, zn, back);
            for (int k = 0; k < runs; k++)
            {
                long t0 = Stopwatch.GetTimestamp();
                n = Decompress(d, z, zn, back);
                bestD = Math.Min(bestD, Stopwatch.GetTimestamp() - t0);
            }
            bool ok = n == data.Length && back.AsSpan().SequenceEqual(data);
            Console.WriteLine($"  level {level}: round trip {(ok ? "ok" : "FAILED")}");
            double megabytes = data.Length / 1e6;
            Console.Error.WriteLine(FormattableString.Invariant(
                $"cs {name} level {level}: {data.Length} -> {zn} bytes, ratio {data.Length / (double)zn:F3}, compress {megabytes * Stopwatch.Frequency / bestC:F1} MB/s, decompress {megabytes * Stopwatch.Frequency / bestD:F1} MB/s"));
        }
    }

    public static void Main(string[] args)
    {
        int size = (args.Length > 0 ? int.Parse(args[0]) : 8) * 1048576;
        int runs = args.Length > 1 ? int.Parse(args[1]) : 10;
        Run("text", Text(size), runs);
        Run("binary", Binary(size), runs);
    }
}
