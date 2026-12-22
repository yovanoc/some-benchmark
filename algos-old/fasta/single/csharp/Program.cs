// fasta, single-threaded, the plain algorithm of the single-thread table (see single/README.md): one
// linear congruential generator stepped once per nucleotide, the nucleotide chosen by a linear
// search in the cumulative probabilities, the lines of 60 written one by one through a
// BufferedStream of the standard library (default size).

using System.Text;

public static class Program
{
    const int IM = 139968;
    const int IA = 3877;
    const int IC = 29573;
    const int LINE = 60;
    static int seed = 42;

    static readonly byte[] ALU = Encoding.ASCII.GetBytes(
        "GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG" +
        "GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA" +
        "CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT" +
        "ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA" +
        "GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG" +
        "AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC" +
        "AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA");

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
        byte[] line = new byte[LINE + 1];
        while (count > 0)
        {
            int n = Math.Min(count, LINE);
            for (int i = 0; i < n; i++)
            {
                double r = RandomNext();
                int j = 0;
                while (j < k - 1 && r >= cumulative[j])
                {
                    j++;
                }
                line[i] = symbols[j];
            }
            line[n] = (byte)'\n';
            output.Write(line, 0, n + 1);
            count -= n;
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
