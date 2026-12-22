// regexredux, écosystème, eco-single (SPEC.md, annex A.11), with System.Text.RegularExpressions
// (default options: the interpreter, without RegexOptions.Compiled), each pattern compiled where it
// is used (new Regex, outside the cache of the static methods): the whole standard input is read
// (Latin-1: one char per byte), the headers and newlines removed (">.*\n|\n" replaced by nothing),
// then the ten tasks run one after the other on that sequence: tasks 1 to 9 count the
// non-overlapping matches of the nine variants, task 0 applies the five IUB replacements one after
// the other and keeps the final length. One thread.

using System.Text;
using System.Text.RegularExpressions;

public static class Program
{
    static readonly string[] Variants = {
        "agggtaaa|tttaccct", "[cgt]gggtaaa|tttaccc[acg]", "a[act]ggtaaa|tttacc[agt]t",
        "ag[act]gtaaa|tttac[agt]ct", "agg[act]taaa|ttta[agt]cct", "aggg[acg]aaa|ttt[cgt]ccct",
        "agggt[cgt]aa|tt[acg]accct", "agggta[cgt]a|t[acg]taccct", "agggtaa[cgt]|[acg]ttaccct" };
    static readonly (string Pattern, string Replacement)[] Iub = {
        ("tHa[Nt]", "<4>"), ("aND|caN|Ha[DS]|WaS", "<3>"), ("a[NSt]|BY", "<2>"),
        ("<[^>]*>", "|"), ("\\|[^|][^|]*\\|", "-") };

    static int Count(string pattern, string seq) => new Regex(pattern).Count(seq);

    static string Replace(string pattern, string replacement, string seq) => new Regex(pattern).Replace(seq, replacement);

    // Task 0: the length after the five IUB replacements; task i (1 to 9): the matches of variant i - 1.
    static int RunTask(int i, string seq)
    {
        if (i > 0) return Count(Variants[i - 1], seq);
        string s = seq;
        foreach (var (pattern, replacement) in Iub) s = Replace(pattern, replacement, s);
        return s.Length;
    }

    public static void Main()
    {
        var memory = new MemoryStream();
        using (var stdin = Console.OpenStandardInput()) stdin.CopyTo(memory);
        string input = Encoding.Latin1.GetString(memory.GetBuffer(), 0, (int)memory.Length);
        string seq = Replace(">.*\n|\n", "", input);
        var results = new int[10];
        for (int i = 1; i < 10; i++) results[i] = RunTask(i, seq);
        results[0] = RunTask(0, seq);
        var output = new StringBuilder();
        for (int i = 1; i < 10; i++) output.Append(Variants[i - 1]).Append(' ').Append(results[i]).Append('\n');
        output.Append('\n').Append(input.Length).Append('\n').Append(seq.Length).Append('\n').Append(results[0]).Append('\n');
        using var stdout = Console.OpenStandardOutput();
        stdout.Write(Encoding.ASCII.GetBytes(output.ToString()));
    }
}
