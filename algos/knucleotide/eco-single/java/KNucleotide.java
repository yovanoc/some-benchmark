// k-nucleotide, eco-single table (SPEC.md, annex A.7), one thread: the sequence THREE is read from
// standard input, each letter converted once to a code 0-3. For each length k, the key of every
// k-mer is recomputed at each position by a loop of k (key * 4 + code, 64 bits) and counted in the
// standard hash table of the language, a HashMap<Long, Integer> with its default hashing. Prints
// the frequencies of the 1-mers and 2-mers, rounded from their exact binary value (BigDecimal,
// SPEC.md §4.7), then for each of 5 motifs its count and the number of keys of its table.

import java.io.IOException;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

public final class KNucleotide {
    static byte code(byte c) {
        switch (c) {
            case 'A': case 'a': return 0;
            case 'C': case 'c': return 1;
            case 'G': case 'g': return 2;
            case 'T': case 't': return 3;
            default: throw new IllegalArgumentException("not a nucleotide: " + (char) c);
        }
    }

    static void count(byte[] seq, int k, int first, int last, HashMap<Long, Integer> table) {
        for (int i = first; i < last; i++) {
            long key = 0;
            for (int j = i; j < i + k; j++) key = key * 4 + seq[j];
            table.merge(key, 1, Integer::sum);
        }
    }

    static HashMap<Long, Integer> tableOf(byte[] seq, int k) {
        HashMap<Long, Integer> table = new HashMap<>();
        count(seq, k, 0, Math.max(seq.length - k + 1, 0), table);
        return table;
    }

    static void frequencies(StringBuilder out, byte[] seq, int k) {
        List<Map.Entry<Long, Integer>> entries = new ArrayList<>(tableOf(seq, k).entrySet());
        entries.sort((a, b) -> !a.getValue().equals(b.getValue())
                ? Integer.compare(b.getValue(), a.getValue()) : Long.compare(a.getKey(), b.getKey()));
        double total = Math.max(seq.length - k + 1, 0);
        for (Map.Entry<Long, Integer> e : entries) {
            long key = e.getKey();
            for (int j = 0; j < k; j++) out.append("ACGT".charAt((int) ((key >> (2 * (k - 1 - j))) & 3)));
            // Formatter would round the text of Double.toString, a double rounding (SPEC.md §4.7).
            BigDecimal percent = new BigDecimal(100.0 * e.getValue() / total).setScale(3, RoundingMode.HALF_EVEN);
            out.append(' ').append(percent.toPlainString()).append('\n');
        }
        out.append('\n');
    }

    static void occurrences(StringBuilder out, byte[] seq, String motif) {
        HashMap<Long, Integer> table = tableOf(seq, motif.length());
        long key = 0;
        for (int j = 0; j < motif.length(); j++) key = key * 4 + code((byte) motif.charAt(j));
        out.append(table.getOrDefault(key, 0)).append('\t').append(motif).append('\t').append(table.size()).append('\n');
    }

    static final byte[] THREE = {'>', 'T', 'H', 'R', 'E', 'E'};

    /** The lines after the one that starts with ">THREE", up to the next '>' line, as codes 0-3. */
    static byte[] readSequence() throws IOException {
        byte[] input = System.in.readAllBytes();
        byte[] seq = new byte[input.length];
        int len = 0;
        boolean inside = false;
        for (int start = 0, end; start < input.length; start = end + 1) {
            end = start;
            while (end < input.length && input[end] != '\n') end++;
            if (input[start] == '>') {
                if (inside) break;
                inside = end - start >= THREE.length && Arrays.equals(input, start, start + THREE.length, THREE, 0, THREE.length);
            } else if (inside) {
                for (int i = start; i < end; i++) seq[len++] = code(input[i]);
            }
        }
        return Arrays.copyOf(seq, len);
    }

    public static void main(String[] args) throws IOException {
        byte[] seq = readSequence();
        StringBuilder out = new StringBuilder();
        frequencies(out, seq, 1);
        frequencies(out, seq, 2);
        for (String motif : new String[] {"GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"})
            occurrences(out, seq, motif);
        System.out.print(out);
        System.out.flush();
    }
}
