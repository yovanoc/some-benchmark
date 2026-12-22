6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 18298420651406049723).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `zig-opt` | 0.795 | 0.795 – 0.796 | 0.795 | 0.796 | 0.792 | 2.4 |
| `zig-single` (témoin, non classé) | 0.795 | 0.795 – 0.796 | 0.795 | 0.796 | 0.793 | 2.4 |
| `c-opt` | 0.960 | 0.947 – 0.976 | 0.947 | 0.976 | 0.957 | 2.2 |
| `c-single` (témoin, non classé) | 0.966 | 0.946 – 0.981 | 0.946 | 0.981 | 0.962 | 2.3 |
| `rust-opt` | 0.970 | 0.968 – 0.995 | 0.968 | 0.995 | 0.967 | 2.1 |
| `rust-single` (témoin, non classé) | 0.971 | 0.969 – 0.974 | 0.969 | 0.974 | 0.968 | 2.1 |
| `nim-opt` | 1.342 | 1.330 – 1.376 | 1.330 | 1.376 | 1.338 | 2.3 |
| `tenor-opt` | 1.365 | 1.363 – 1.366 | 1.363 | 1.366 | 1.360 | 2.8 |
| `tenor-single` (témoin, non classé) | 1.451 | 1.429 – 1.454 | 1.429 | 1.454 | 1.447 | 2.8 |
| `go-single` (témoin, non classé) | 1.733 | 1.729 – 1.738 | 1.729 | 1.738 | 1.732 | 2.1 |
| `go-opt` | 1.736 | 1.729 – 1.737 | 1.729 | 1.737 | 1.734 | 2.1 |
| `java-opt` | 1.748 | 1.723 – 1.777 | 1.723 | 1.777 | 1.883 | 44.6 |
| `nim-single` (témoin, non classé) | 1.768 | 1.763 – 1.936 | 1.763 | 1.936 | 1.763 | 2.3 |
| `csharp-opt` | 1.962 | 1.942 – 1.966 | 1.942 | 1.966 | 1.957 | 32.5 |
| `csharp-single` (témoin, non classé) | 1.966 | 1.962 – 1.974 | 1.962 | 1.974 | 1.964 | 32.5 |
| `java-single` (témoin, non classé) | 1.990 | 1.983 – 2.013 | 1.983 | 2.013 | 2.140 | 45.1 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust-single` | 0.999 | 0.998 – 1.013 | copie justifiée : copy of rust-single; no family gains 3 % (JOURNAL.md, opt table) |
| `c-opt` | `c-single` | 0.994 | 0.983 – 1.011 | copie justifiée : copy of c-single; no family gains 3 % (JOURNAL.md, opt table) |
| `csharp-opt` | `csharp-single` | 0.998 | 0.993 – 1.000 | copie justifiée : copy of csharp-single; struct Body 0.99 x the single, structure of arrays in the noise (JOURNAL.md, opt table) |
| `go-opt` | `go-single` | 1.001 | 0.999 – 1.004 | copie justifiée : copy of go-single; no family gains 3 % (JOURNAL.md, opt table) |
| `java-opt` | `java-single` | 0.878 | 0.864 – 0.890 | conforme |
| `nim-opt` | `nim-single` | 0.759 | 0.722 – 0.779 | conforme |
| `tenor-opt` | `tenor-single` | 0.940 | 0.938 – 0.950 | conforme |
| `zig-opt` | `zig-single` | 1.000 | 0.999 – 1.001 | copie justifiée : copy of zig-single; no family gains 3 % (JOURNAL.md, opt table) |
