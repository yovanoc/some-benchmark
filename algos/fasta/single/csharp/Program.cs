// fasta, single table (SPEC.md, annex A.4): the ALU sequence repeated over 2n nucleotides, then 3n
// and 5n nucleotides drawn from the IUB and HOMO probabilities. One linear congruential generator
// (seed 42), stepped once per nucleotide in output order and divided by IM in double; the
// nucleotide is the first symbol whose cumulative probability exceeds the draw, found by a linear
// search. Lines of 60, each written in one Write through a BufferedStream of the default size, on
// one thread.

using System.Text;

public static class Program
{
    const int IM = 139968;
    const int IA = 3877;
    const int IC = 29573;
    const int LINE = 60;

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

    static void RandomFasta(Stream output, string header, string symbolText, double[] probabilities, int count)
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
        int k = symbols.Length;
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
        RandomFasta(output, ">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY",
            new[] { 0.27, 0.12, 0.12, 0.27, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02, 0.02 }, n * 3);
        RandomFasta(output, ">THREE Homo sapiens frequency\n", "acgt",
            new[] { 0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008 }, n * 5);
        output.Flush();
    }
}
