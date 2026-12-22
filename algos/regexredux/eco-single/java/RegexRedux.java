// regexredux, écosystème, eco-single (SPEC.md, annex A.11), with java.util.regex (default
// options), each pattern compiled where it is used: the whole standard input is read (ISO-8859-1:
// one char per byte), the headers and newlines removed (">.*\n|\n" replaced by nothing), then the
// ten tasks run one after the other on that sequence: tasks 1 to 9 count the non-overlapping
// matches of the nine variants, task 0 applies the five IUB replacements one after the other and
// keeps the final length. One thread.

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public final class RegexRedux {
    static final String[] VARIANTS = {
        "agggtaaa|tttaccct", "[cgt]gggtaaa|tttaccc[acg]", "a[act]ggtaaa|tttacc[agt]t",
        "ag[act]gtaaa|tttac[agt]ct", "agg[act]taaa|ttta[agt]cct", "aggg[acg]aaa|ttt[cgt]ccct",
        "agggt[cgt]aa|tt[acg]accct", "agggta[cgt]a|t[acg]taccct", "agggtaa[cgt]|[acg]ttaccct"};
    static final String[][] IUB = {
        {"tHa[Nt]", "<4>"}, {"aND|caN|Ha[DS]|WaS", "<3>"}, {"a[NSt]|BY", "<2>"},
        {"<[^>]*>", "|"}, {"\\|[^|][^|]*\\|", "-"}};

    static int count(String pattern, String seq) {
        Matcher m = Pattern.compile(pattern).matcher(seq);
        int n = 0;
        while (m.find()) n++;
        return n;
    }

    static String replace(String pattern, String replacement, String seq) {
        return Pattern.compile(pattern).matcher(seq).replaceAll(replacement);
    }

    /** Task 0: the length after the five IUB replacements; task i (1 to 9): the matches of variant i - 1. */
    static int task(int i, String seq) {
        if (i > 0) return count(VARIANTS[i - 1], seq);
        String s = seq;
        for (String[] r : IUB) s = replace(r[0], r[1], s);
        return s.length();
    }

    public static void main(String[] args) throws IOException {
        String input = new String(System.in.readAllBytes(), StandardCharsets.ISO_8859_1);
        String seq = replace(">.*\n|\n", "", input);
        int[] results = new int[10];
        for (int i = 1; i < 10; i++) results[i] = task(i, seq);
        results[0] = task(0, seq);
        StringBuilder out = new StringBuilder();
        for (int i = 1; i < 10; i++) out.append(VARIANTS[i - 1]).append(' ').append(results[i]).append('\n');
        out.append('\n').append(input.length()).append('\n').append(seq.length()).append('\n').append(results[0]).append('\n');
        System.out.print(out);
        System.out.flush();
    }
}
