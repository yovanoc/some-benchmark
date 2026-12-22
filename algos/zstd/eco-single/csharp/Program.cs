// zstd, écosystème eco-single (SPEC.md, annexe A.16), with the Zstandard codec of the .NET 11
// standard library (System.IO.Compression, the codec of ZstandardStream; its libzstd is bundled with
// .NET) and its contexts, ZstandardEncoder and ZstandardDecoder. One 64-bit LCG generates a text
// corpus (words and numbers, sentences, lines of about 72 columns), then a binary corpus (32-byte
// records), of m MiB each. For each corpus: its FNV-1a hash, then for level 1 and level 3 a
// ZstandardEncoder (the level's default parameters, AppendChecksum, the source length given: content
// size in the frame; no workers: one thread) compresses it once, then r times (timed), each time into
// a frame of its own, kept; the corpus's ZstandardDecoder, reused (Reset before each frame),
// decompresses the first frame, then the r others (timed), into one preallocated array, compared with
// the corpus after each decompression. The round trip is ok if every output equals the corpus and
// every frame descriptor declares the checksum and the content size. Arguments: m and r. Standard
// output: hashes and round trip checks; standard error: version of System.IO.Compression, sizes,
// ratios and best throughputs (MB = 10^6 bytes).
// Non vérifié : écrit sans toolchain .NET.
using System.Buffers;
using System.Diagnostics;
using System.IO.Compression;
using System.Reflection;
using System.Text;

static class Program
{
    static ulong state = 0x9E3779B97F4A7C15UL;

    // Next 31 random bits (64-bit LCG of Knuth's MMIX, high bits).
    static ulong Next()
    {
        state = state * 6364136223846793005UL + 1442695040888963407UL;
        return state >> 33;
    }

    static readonly byte[][] Words = Bytes("the of and to in a is that for it as was with be by on not he this are or his from at "
        + "which but have an had they you were their one all we can her has there been if more when will would who so no "
        + "compression stream window literal sequence offset entropy table state decoder encoder frame block Huffman checksum");

    static readonly byte[][] Tags = Bytes("alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi");

    static byte[][] Bytes(string words) => words.Split(' ').Select(w => Encoding.ASCII.GetBytes(w)).ToArray();

    static byte[] Text(int size)
    {
        var output = new byte[size];
        int p = 0;
        ulong column = 0, left = 0;
        bool capital = true;
        var digits = new byte[12];
        while (p < size)
        {
            if (left == 0)
            {
                left = 4 + Next() % 16;
                capital = true;
            }
            ulong r = Next();
            ReadOnlySpan<byte> w = Words[(int)(((r & 63) * ((r >> 6) & 63)) >> 6)];
            if ((r >> 12) % 16 == 0)
            {
                ulong v = (r >> 16) % 100000;
                int start = digits.Length;
                do
                {
                    digits[--start] = (byte)('0' + v % 10);
                    v /= 10;
                } while (v != 0);
                w = digits.AsSpan(start);
            }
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
                output[p++] = (byte)'.';
                column++;
            }
            if (p < size)
            {
                if (column >= 72)
                {
                    output[p] = (byte)'\n';
                    column = 0;
                }
                else
                {
                    output[p] = (byte)' ';
                    column++;
                }
                p++;
            }
        }
        return output;
    }

    // Writes the n low bytes of v at b[p..], little-endian.
    static void Put(byte[] b, int p, ulong v, int n)
    {
        for (int i = 0; i < n; i++) b[p + i] = (byte)(v >> (8 * i));
    }

    static byte[] Binary(int size)
    {
        var output = new byte[size];
        ulong t = 1700000000, v = 1UL << 31;
        for (int i = 0; i < size / 32; i++)
        {
            int p = i * 32;
            ulong r = Next();
            t += r % 1000;
            v = v + (r >> 10) % 201 - 100;
            Put(output, p, (ulong)i, 4);
            Put(output, p + 4, t, 4);
            Put(output, p + 8, v, 4);
            Put(output, p + 12, ((r >> 18) % 8) * 257, 2);
            Put(output, p + 14, 1UL << (int)((r >> 21) % 4), 2);
            byte[] tag = Tags[(int)((r >> 23) % 16)];
            tag.AsSpan(0, Math.Min(tag.Length, 8)).CopyTo(output.AsSpan(p + 16));
            if ((r >> 27) % 2 == 0)
            {
                Put(output, p + 24, Next(), 4);
                Put(output, p + 28, Next(), 4);
            }
        }
        return output;
    }

    static ulong Fnv(byte[] b)
    {
        ulong h = 0xCBF29CE484222325UL;
        foreach (byte x in b) h = (h ^ x) * 0x100000001B3UL;
        return h;
    }

    // The frame descriptor (5th byte, RFC 8878) declares the checksum (bit 2) and the content size
    // (Frame_Content_Size_flag, bits 7-6, or Single_Segment_flag, bit 5).
    static bool DeclaresChecksumAndSize(byte[] frame)
    {
        int d = frame[4];
        return (d & 0x04) != 0 && ((d >> 6) != 0 || (d & 0x20) != 0);
    }

    static void Run(string name, byte[] data, int runs)
    {
        int size = data.Length;
        Console.WriteLine($"{name}: {size} bytes, fnv {Fnv(data):x16}");
        using var d = new ZstandardDecoder();
        var back = new byte[size];
        foreach (int level in new[] { 1, 3 })
        {
            using var c = new ZstandardEncoder(new ZstandardCompressionOptions { Quality = level, AppendChecksum = true });
            long bound = ZstandardEncoder.GetMaxCompressedLength(size);
            var frames = new byte[runs + 1][];
            var lengths = new int[runs + 1];
            for (int k = 0; k <= runs; k++) frames[k] = new byte[bound];
            TimeSpan bestC = TimeSpan.MaxValue, bestD = TimeSpan.MaxValue;
            for (int k = 0; k <= runs; k++)
            {
                long t0 = Stopwatch.GetTimestamp();
                c.Reset();
                c.SetSourceLength(size);
                OperationStatus status = c.Compress(data, frames[k], out _, out lengths[k], isFinalBlock: true);
                TimeSpan t = Stopwatch.GetElapsedTime(t0);
                if (status != OperationStatus.Done) throw new InvalidOperationException($"zstd compression: {status}");
                if (k > 0 && t < bestC) bestC = t;
            }
            bool ok = true;
            for (int k = 0; k <= runs; k++)
            {
                long t0 = Stopwatch.GetTimestamp();
                d.Reset();
                OperationStatus status = d.Decompress(frames[k].AsSpan(0, lengths[k]), back, out _, out int n);
                TimeSpan t = Stopwatch.GetElapsedTime(t0);
                if (k > 0 && t < bestD) bestD = t;
                ok &= status == OperationStatus.Done && n == size && back.AsSpan().SequenceEqual(data)
                    && DeclaresChecksumAndSize(frames[k]);
            }
            Console.WriteLine($"  level {level}: round trip {(ok ? "ok" : "FAILED")}");
            Console.Error.WriteLine($"csharp {name} level {level}: {size} -> {lengths[0]} bytes, ratio {(double)size / lengths[0]:F3}, "
                + $"compress {size / bestC.TotalSeconds / 1e6:F1} MB/s, decompress {size / bestD.TotalSeconds / 1e6:F1} MB/s");
        }
    }

    static void Main(string[] args)
    {
        int mib = args.Length > 0 ? int.Parse(args[0]) : 8;
        int runs = args.Length > 1 ? int.Parse(args[1]) : 10;
        string version = typeof(ZstandardEncoder).Assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion;
        Console.Error.WriteLine($"System.IO.Compression {version}");
        int size = mib * 1048576;
        Run("text", Text(size), runs);
        Run("binary", Binary(size), runs);
    }
}
