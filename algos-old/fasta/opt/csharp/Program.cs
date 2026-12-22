// fasta, optimized table (see SPEC.md, section 5.4): the algorithm of the multi-thread table, the
// single-thread algorithm by blocks of 1024 lines; for each block the main thread steps the linear
// congruential generator once per nucleotide, Parallel.For (at most BENCH_CPU threads) (contiguous
// runs of lines, no thread created per block) choose the nucleotides by the linear search of the
// single program, then the main thread writes the block. RandomNext, called once per nucleotide,
// is inlined on request ([MethodImpl(MethodImplOptions.AggressiveInlining)], inlining control).

using System.Runtime.CompilerServices;
using System.Text;

public static class Program
{
    const int IM = 139968;
    const int IA = 3877;
    const int IC = 29573;
    const int LINE = 60;
    const int BlockLines = 1024;
    static int seed = 42;

    static readonly byte[] ALU = Encoding.ASCII.GetBytes(
        "GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG" +
        "GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA" +
        "CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT" +
        "ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA" +
        "GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG" +
        "AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC" +
        "AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA");

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    static double RandomNext()
    {
        seed = (seed * IA + IC) % IM;
        return (double)seed / IM;
    }

    static void Repeat(Stream output, string header, int count)
    {
        output.Write(Encoding.ASCII.GetBytes(header));
        byte[] line = new byte[LINE + 1];
        int pos = 0;
        while (count > 0)
        {
            int n = Math.Min(count, LINE);
            for (int i = 0; i < n; i++)
            {
                line[i] = ALU[pos];
                pos = pos + 1 == ALU.Length ? 0 : pos + 1;
            }
            line[n] = (byte)'\n';
            output.Write(line, 0, n + 1);
            count -= n;
        }
    }

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    static void Lines(double[] r, byte[] block, double[] cumulative, byte[] symbols, int m, int first, int last)
    {
        int k = symbols.Length;
        for (int l = first; l < last; l++)
        {
            int start = l * LINE, n = Math.Min(m - start, LINE), at = l * (LINE + 1);
            for (int i = 0; i < n; i++)
            {
                double x = r[start + i];
                int j = 0;
                while (j < k - 1 && x >= cumulative[j])
                {
                    j++;
                }
                block[at + i] = symbols[j];
            }
            block[at + n] = (byte)'\n';
        }
    }

    static void Random(Stream output, string header, string symbolText, double[] probabilities, int count)
    {
        byte[] symbols = Encoding.ASCII.GetBytes(symbolText);
        int k = symbols.Length;
        double[] cumulative = new double[k];
        double sum = 0;
        for (int i = 0; i < k; i++)
        {
            sum += probabilities[i];
            cumulative[i] = sum;
        }
        output.Write(Encoding.ASCII.GetBytes(header));
        int nt = Threads();
        double[] r = new double[BlockLines * LINE];
        byte[] block = new byte[BlockLines * (LINE + 1)];
        while (count > 0)
        {
            int m = Math.Min(count, BlockLines * LINE), nl = (m + LINE - 1) / LINE;
            for (int i = 0; i < m; i++) r[i] = RandomNext();
            Parallel.For(0, nt, new ParallelOptions { MaxDegreeOfParallelism = nt },
                t => Lines(r, block, cumulative, symbols, m, nl * t / nt, nl * (t + 1) / nt));
            output.Write(block, 0, m + nl);
            count -= m;
        }
    }

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 1000;
        using var output = new BufferedStream(Console.OpenStandardOutput());
        Repeat(output, ">ONE Homo sapiens alu\n", n * 2);
        Random(output, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
            new[] { 0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02 }, n * 3);
        Random(output, ">THREE Homo sapiens frequency\n", "acgt",
            new[] { 0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008 }, n * 5);
        output.Flush();
    }
}
