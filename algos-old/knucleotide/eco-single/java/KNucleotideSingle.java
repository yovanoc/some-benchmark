// k-nucleotide, single-threaded, the plain algorithm of the single-thread table (see
// single/README.md): sequence THREE read from standard input; for each length k, every k-mer coded
// on 2 bits per nucleotide in a 64-bit key (a loop of k at every position) and counted in the
// standard hash table of the language
// (HashMap<Long, Integer>).

import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

public final class KNucleotideSingle {
    static long code(byte c) {
        switch (c) {
            case 'A': return 0;
            case 'C': return 1;
            case 'G': return 2;
            default: return 3;
        }
    }

    static void count(byte[] seq, int k, int first, int last, Map<Long, Integer> table) {
        for (int i = first; i < last; i++) {
            long key = 0;
            for (int j = 0; j < k; j++) key = key * 4 + code(seq[i + j]);
            table.merge(key, 1, Integer::sum);
        }
    }

    static Map<Long, Integer> tableOf(byte[] seq, int len, int k) {
        Map<Long, Integer> table = new HashMap<>();
        if (len >= k) count(seq, k, 0, len - k + 1, table);
        return table;
    }

    static void frequencies(StringBuilder out, byte[] seq, int len, int k) {
        List<Map.Entry<Long, Integer>> entries = new ArrayList<>(tableOf(seq, len, k).entrySet());
        entries.sort((a, b) -> !a.getValue().equals(b.getValue())
                ? Integer.compare(b.getValue(), a.getValue()) : Long.compare(a.getKey(), b.getKey()));
        double total = len - k + 1;
        for (Map.Entry<Long, Integer> e : entries) {
            StringBuilder text = new StringBuilder();
            for (int j = 0; j < k; j++) text.append("ACGT".charAt((int) ((e.getKey() >> (2 * (k - 1 - j))) & 3)));
            out.append(String.format(Locale.ROOT, "%s %.3f\n", text, 100.0 * e.getValue() / total));
        }
        out.append('\n');
    }

    static void occurrences(StringBuilder out, byte[] seq, int len, String motif) {
        Map<Long, Integer> table = tableOf(seq, len, motif.length());
        long key = 0;
        for (int j = 0; j < motif.length(); j++) key = key * 4 + code((byte) motif.charAt(j));
        out.append(table.getOrDefault(key, 0)).append('\t').append(motif).append('\n');
    }

    public static void main(String[] args) throws IOException {
        byte[] input = System.in.readAllBytes();
        byte[] seq = new byte[input.length];
        int len = 0;
        boolean inside = false;
        for (int pos = 0; pos < input.length;) {
            int end = pos;
            while (end < input.length && input[end] != '\n') end++;
            if (input[pos] == '>') {
                if (inside) break;
                inside = new String(input, pos, end - pos, java.nio.charset.StandardCharsets.US_ASCII).startsWith(">THREE");
            } else if (inside) {
                for (int i = pos; i < end; i++) seq[len++] = (byte) Character.toUpperCase(input[i]);
            }
            pos = end + 1;
        }
        StringBuilder out = new StringBuilder();
        frequencies(out, seq, len, 1);
        frequencies(out, seq, len, 2);
        for (String motif : new String[] {"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"})
            occurrences(out, seq, len, motif);
        System.out.print(out);
        System.out.flush();
    }
}
