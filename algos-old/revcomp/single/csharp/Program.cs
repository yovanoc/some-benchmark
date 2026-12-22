// reverse-complement, single-threaded, the plain algorithm of the single-thread table (see
// single/README.md): the whole standard input read into memory, each sequence gathered without its
// newlines, then complemented one byte at a time through a 256-entry table, from the end, into an
// output buffer of lines of 60, written with one Write.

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

    static void Flush(Stream output, byte[] seq, int len)
    {
        int lines = (len + LINE - 1) / LINE;
        byte[] buffer = new byte[len + lines];
        Fill(seq, len, buffer, 0, lines);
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
