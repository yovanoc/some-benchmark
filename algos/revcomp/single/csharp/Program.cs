// revcomp, single table (SPEC.md, annex A.12), on one thread. The whole standard input is read
// into one array (Console.OpenStandardInput copied into a MemoryStream, whose buffer is used in
// place), then taken line by line. A header line is written as is; the lines of a sequence are
// compacted in place in that array (Array.Copy), end to end without their newlines, right after
// their header line. At the next header and at the end, the sequence is complemented through the
// 256-entry COMP table, one lookup per nucleotide read from its end, into an output array of lines
// of 60, written in one write (the unbuffered stream of Console.OpenStandardOutput).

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

    static void Flush(byte[] seq, int off, int len)
    {
        int lines = (len + LINE - 1) / LINE;
        byte[] output = new byte[len + lines];
        Fill(seq, off, len, output, 0, lines);
        Out.Write(output, 0, output.Length);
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
        // The sequence being read, compacted in input[start..end); start < 0 before the first header.
        int start = -1, end = -1;
        for (int pos = 0; pos < size;)
        {
            int eol = Array.IndexOf(input, (byte)'\n', pos, size - pos);
            if (eol < 0) eol = size;
            int next = Math.Min(eol + 1, size);
            if (input[pos] == '>')
            {
                if (start >= 0) Flush(input, start, end - start);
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
        if (start >= 0) Flush(input, start, end - start);
    }
}
