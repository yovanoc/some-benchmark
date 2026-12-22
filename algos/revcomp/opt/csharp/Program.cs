// revcomp, opt table (SPEC.md §5.4, annex A.12): a copy of the multi program, as §5.4 allows when
// no family gains 3 %; the trials and their measurements are in JOURNAL.md. Three sequences and a
// time spent mostly reading and writing: overlapping the fill and write of a sequence with the
// compaction of the next (family 1) took 0.98 × the multi's time on the bench machine, and blocks
// on Parallel.For 1.02 ×; no structure to lay out, nothing to inline, no boxing. The multi's
// description follows.
//
// revcomp, multi table (SPEC.md, annex A.12): the single program's algorithm (the whole input read
// into one array, Console.OpenStandardInput copied into a MemoryStream, each sequence compacted in
// place after its header line, one COMP lookup per nucleotide read from the end, each sequence
// written in one write), with the output of each sequence filled by T standard threads
// (System.Threading.Thread, created then joined for each sequence), thread t taking the contiguous
// output lines L*t/T to L*(t+1)/T (64-bit bounds). Reading, splitting into lines and writing stay
// on the main thread. T = BENCH_CPU, else the number of logical processors.

public static class Program
{
    const int LINE = 60;
    static readonly byte[] Comp = new byte[256];
    static readonly Stream Out = Console.OpenStandardOutput();

    // Output lines first..last-1 of the reverse complement of the sequence seq[off..off+len).
    static void Fill(byte[] seq, int off, int len, byte[] output, int first, int last)
    {
        for (int l = first; l < last; l++)
        {
            int end = Math.Min(LINE * (l + 1), len);
            for (int i = LINE * l; i < end; i++)
            {
                output[i + l] = Comp[seq[off + len - 1 - i]];
            }
            output[end + l] = (byte)'\n';
        }
    }

    static int Threads() =>
        int.TryParse(Environment.GetEnvironmentVariable("BENCH_CPU"), out int t) && t > 0 ? t : Environment.ProcessorCount;

    static void Flush(byte[] seq, int off, int len, int nt)
    {
        int lines = (len + LINE - 1) / LINE;
        byte[] output = new byte[len + lines];
        var workers = new Thread[nt];
        for (int t = 0; t < nt; t++)
        {
            int first = (int)((long)lines * t / nt), last = (int)((long)lines * (t + 1) / nt);
            workers[t] = new Thread(() => Fill(seq, off, len, output, first, last));
            workers[t].Start();
        }
        foreach (var w in workers) w.Join();
        Out.Write(output, 0, output.Length);
    }

    public static void Main()
    {
        int nt = Threads();
        for (int i = 0; i < 256; i++) Comp[i] = (byte)i;
        string from = "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy", to = "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR";
        for (int i = 0; i < from.Length; i++) Comp[from[i]] = (byte)to[i];
        var memory = new MemoryStream();
        using (var stdin = Console.OpenStandardInput()) stdin.CopyTo(memory);
        byte[] input = memory.GetBuffer();
        int size = (int)memory.Length;
        // The sequence being read, compacted in input[start..end); start < 0 before the first header.
        int start = -1, end = -1;
        for (int pos = 0; pos < size;)
        {
            int eol = Array.IndexOf(input, (byte)'\n', pos, size - pos);
            if (eol < 0) eol = size;
            int next = Math.Min(eol + 1, size);
            if (input[pos] == '>')
            {
                if (start >= 0) Flush(input, start, end - start, nt);
                Out.Write(input, pos, next - pos);
                start = end = next;
            }
            else if (start >= 0)
            {
                Array.Copy(input, pos, input, end, eol - pos);
                end += eol - pos;
            }
            pos = next;
        }
        if (start >= 0) Flush(input, start, end - start, nt);
    }
}
