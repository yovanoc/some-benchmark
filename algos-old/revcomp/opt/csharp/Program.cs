// Optimized table (see SPEC.md, section 5.4): the program of the multi-thread table. The blocks of lines
// on Parallel.For measured slower on this input (1.17 s against 1.14 s: three sequences and a run
// dominated by input and output, a pool gains nothing), and an optimized program is never slower
// than the single and multi programs of its language.
//
// reverse-complement, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose complement of each sequence is split into
// BENCH_CPU contiguous runs of output lines, one thread per run, created then joined for every
// sequence; reading, gathering and writing stay on the main thread.

public static class Program
{
    const int LINE = 60;
    static readonly byte[] Comp = new byte[256];

    static void Fill(byte[] seq, int len, byte[] output, int first, int last)
    {
        for (int l = first; l < last; l++)
        {
            int end = Math.Min((l + 1) * LINE, len);
            for (int i = l * LINE; i < end; i++)
            {
                output[i + l] = Comp[seq[len - 1 - i]];
            }
            output[end + l] = (byte)'\n';
        }
    }

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    static void Flush(Stream output, byte[] seq, int len)
    {
        int lines = (len + LINE - 1) / LINE;
        byte[] buffer = new byte[len + lines];
        int nt = Threads();
        var running = new Thread[nt];
        for (int t = 0; t < nt; t++)
        {
            int first = lines * t / nt, last = lines * (t + 1) / nt;
            running[t] = new Thread(() => Fill(seq, len, buffer, first, last));
            running[t].Start();
        }
        foreach (var t in running) t.Join();
        output.Write(buffer, 0, buffer.Length);
    }

    public static void Main()
    {
        for (int i = 0; i < 256; i++) Comp[i] = (byte)i;
        string from = "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy", to = "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR";
        for (int i = 0; i < from.Length; i++) Comp[from[i]] = (byte)to[i];
        var memory = new MemoryStream();
        using (var stdin = Console.OpenStandardInput()) stdin.CopyTo(memory);
        byte[] input = memory.GetBuffer();
        int size = (int)memory.Length;
        using var output = Console.OpenStandardOutput();
        byte[] seq = new byte[size];
        int len = 0;
        bool started = false;
        for (int pos = 0; pos < size;)
        {
            int end = Array.IndexOf(input, (byte)'\n', pos, size - pos);
            if (end < 0) end = size;
            if (input[pos] == '>')
            {
                if (started) Flush(output, seq, len);
                started = true;
                len = 0;
                output.Write(input, pos, Math.Min(end + 1, size) - pos);
            }
            else
            {
                Array.Copy(input, pos, seq, len, end - pos);
                len += end - pos;
            }
            pos = end + 1;
        }
        if (started) Flush(output, seq, len);
    }
}
