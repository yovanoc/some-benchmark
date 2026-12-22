// fasta, opt table (SPEC.md §5.4, annex A.4): the single program's algorithm and output (one
// generator stepped once per nucleotide in output order, a linear search in the cumulative
// probabilities), with standard threads in a free split (family 1). The random sequences go by
// blocks of 16384 lines of 60, in a pipeline whose three stages run at once: one task draws block
// k+1, the main thread writes block k-1 in one Write through the BufferedStream of the default size,
// and every thread that is free chooses the nucleotides of block k, taking the next run of 256
// lines from an Interlocked counter. The generator, sequential, sets the pace; in the multi program
// the search and the write wait for it, here they run beside it. The BENCH_CPU - 1 tasks of each
// block go to the .NET thread pool (Task.Run), and the main thread searches beside them: at most
// BENCH_CPU threads; with one, the stages run in turn on the main thread. RandomNext, called once
// per nucleotide, is inlined on request (family 4, AggressiveInlining). The ALU repeat stays on the
// main thread, line by line. The draws, the text and the probabilities are already arrays of
// primitives (families 3 and 6); the alphabet as an array of structs gained nothing in C#
// (JOURNAL.md).

using System.Runtime.CompilerServices;
using System.Text;

public static class Program
{
    const int IM = 139968;
    const int IA = 3877;
    const int IC = 29573;
    const int LINE = 60;
    const int BLOCK = 16384 * LINE;
    const int RunLines = 256;

    static readonly byte[] ALU = Encoding.ASCII.GetBytes(
        "GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG" +
        "GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA" +
        "CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT" +
        "ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA" +
        "GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG" +
        "AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC" +
        "AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA");

    // seed < IM, so seed * IA + IC < 2^31: the signed int gives the annex's unsigned 32-bit values.
    static int seed = 42;

    [MethodImpl(MethodImplOptions.AggressiveInlining)]
    static double RandomNext()
    {
        seed = (seed * IA + IC) % IM;
        return (double)seed / IM;
    }

    static void Repeat(Stream output, string header, int count)
    {
        byte[] head = Encoding.ASCII.GetBytes(header);
        output.Write(head, 0, head.Length);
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

    static void Draw(double[] r, int n)
    {
        for (int i = 0; i < n; i++)
        {
            r[i] = RandomNext();
        }
    }

    // The nucleotides of the lines first to last of a block of m draws r: line l at byte 61*l of text.
    static void Lines(double[] r, byte[] text, double[] cumulative, byte[] symbols, int m, int first, int last)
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
                text[at + i] = symbols[j];
            }
            text[at + n] = (byte)'\n';
        }
    }

    // Block k: its m draws r and its text of NL lines of 61 bytes, cut into runs of RunLines lines
    // that the threads take one by one.
    sealed class Block
    {
        readonly double[] r;
        readonly byte[] text;
        readonly double[] cumulative;
        readonly byte[] symbols;
        readonly int m;
        public readonly int NL;
        readonly int runs;
        int taken;

        public Block(double[] r, byte[] text, double[] cumulative, byte[] symbols, int m)
        {
            this.r = r;
            this.text = text;
            this.cumulative = cumulative;
            this.symbols = symbols;
            this.m = m;
            NL = (m + LINE - 1) / LINE;
            runs = (NL + RunLines - 1) / RunLines;
        }

        public void Search()
        {
            while (true)
            {
                int run = Interlocked.Increment(ref taken) - 1;
                if (run >= runs)
                {
                    return;
                }
                int first = run * RunLines;
                Lines(r, text, cumulative, symbols, m, first, Math.Min(first + RunLines, NL));
            }
        }
    }

    static void RandomFasta(Stream output, int nt, string header, string symbolText, double[] probabilities, int count)
    {
        byte[] symbols = Encoding.ASCII.GetBytes(symbolText);
        double[] cumulative = new double[probabilities.Length];
        double sum = 0;
        for (int i = 0; i < probabilities.Length; i++)
        {
            sum += probabilities[i];
            cumulative[i] = sum;
        }
        byte[] head = Encoding.ASCII.GetBytes(header);
        output.Write(head, 0, head.Length);
        int size = Math.Min(count, BLOCK), bytes = size + (size + LINE - 1) / LINE;
        double[] r = new double[size], rNext = new double[size];
        byte[] text = new byte[bytes], textPrev = new byte[bytes];
        int prev = 0;
        Draw(r, size);
        Task[] running = new Task[nt - 1];
        for (int start = 0; start < count;)
        {
            int m = Math.Min(count - start, BLOCK), next = Math.Min(count - start - m, BLOCK);
            Block b = new Block(r, text, cumulative, symbols, m);
            double[] ahead = rNext;
            if (nt > 1)
            {
                running[0] = Task.Run(() =>
                {
                    Draw(ahead, next);
                    b.Search();
                });
                for (int t = 1; t < nt - 1; t++)
                {
                    running[t] = Task.Run(() => b.Search());
                }
            }
            else
            {
                Draw(ahead, next);
            }
            output.Write(textPrev, 0, prev);
            b.Search();
            Task.WaitAll(running);
            (r, rNext) = (rNext, r);
            (text, textPrev) = (textPrev, text);
            prev = m + b.NL;
            start += m;
        }
        output.Write(textPrev, 0, prev);
    }

    public static void Main(string[] args)
    {
        int n = args.Length > 0 ? int.Parse(args[0]) : 1000;
        int nt = Threads();
        using var output = new BufferedStream(Console.OpenStandardOutput());
        Repeat(output, ">ONE Homo sapiens alu\n", n * 2);
        RandomFasta(output, nt, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
            new[] { 0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02 }, n * 3);
        RandomFasta(output, nt, ">THREE Homo sapiens frequency\n", "acgt",
            new[] { 0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008 }, n * 5);
        output.Flush();
    }
}
