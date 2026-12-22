// k-nucleotide, multithreaded, the plain algorithm of the multi-thread table (see
// multi/README.md): the single-thread algorithm, whose count of each length k is split into
// BENCH_CPU contiguous runs of positions, one thread per run (created then joined for every k),
// each counting into its own hash table; the main thread then adds the tables together.
// (HashMap<Long, Integer>).

import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;

public final class KNucleotide {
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

    static int threads() {
        try {
            int t = Integer.parseInt(System.getenv("BENCH_CPU"));
            if (t > 0) return t;
        } catch (NumberFormatException e) {
        }
        return Runtime.getRuntime().availableProcessors();
    }

    static Map<Long, Integer> tableOf(byte[] seq, int len, int k) {
        int positions = Math.max(len - k + 1, 0), nt = threads();
        @SuppressWarnings("unchecked")
        Map<Long, Integer>[] tables = new Map[nt];
        Thread[] running = new Thread[nt];
        for (int t = 0; t < nt; t++) {
            int slot = t, first = (int) ((long) positions * t / nt), last = (int) ((long) positions * (t + 1) / nt);
            tables[t] = new HashMap<>();
            running[t] = new Thread(() -> count(seq, k, first, last, tables[slot]));
            running[t].start();
        }
        for (Thread t : running) {
            try {
                t.join();
            } catch (InterruptedException e) {
                throw new RuntimeException(e);
            }
        }
        for (int t = 1; t < nt; t++)
            for (Map.Entry<Long, Integer> e : tables[t].entrySet()) tables[0].merge(e.getKey(), e.getValue(), Integer::sum);
        return tables[0];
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
