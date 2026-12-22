// fasta, multi table (SPEC.md, annex A.4): the single program's algorithm, with the random
// sequences in blocks of B = 16384 lines of 60. For each block the main thread steps the one
// generator once per nucleotide, in order; then T threads (BENCH_CPU, new Thread started then
// joined for each block) each choose the nucleotides of a contiguous run of lines, L*t/T to
// L*(t+1)/T, by the single's linear search into the block buffer; then the main thread writes the
// block in one Write through the BufferedStream of the default size. The ALU repeat stays on the
// main thread, line by line.

using System.Text;

public static class Program
{
    const int IM = 139968;
    const int IA = 3877;
    const int IC = 29573;
    const int LINE = 60;
    const int BlockLines = 16384;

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
        double[] r = new double[BlockLines * LINE];
        byte[] block = new byte[BlockLines * (LINE + 1)];
        Thread[] running = new Thread[nt];
        while (count > 0)
        {
            int m = Math.Min(count, BlockLines * LINE), nl = (m + LINE - 1) / LINE;
            for (int i = 0; i < m; i++)
            {
                r[i] = RandomNext();
            }
            for (int t = 0; t < nt; t++)
            {
                int first = nl * t / nt, last = nl * (t + 1) / nt;
                running[t] = new Thread(() => Lines(r, block, cumulative, symbols, m, first, last));
                running[t].Start();
            }
            foreach (Thread worker in running)
            {
                worker.Join();
            }
            output.Write(block, 0, m + nl);
            count -= m;
        }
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
