6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 9451783251781609319).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `c-opt` | 0.586 | 0.582 – 0.588 | 0.582 | 0.588 | 0.905 | 414.3 |
| `c` (témoin, non classé) | 0.612 | 0.601 – 0.619 | 0.601 | 0.619 | 0.903 | 365.8 |
| `rust-opt` | 0.660 | 0.655 – 0.709 | 0.655 | 0.709 | 1.152 | 365.8 |
| `c-single` (témoin, non classé) | 0.890 | 0.886 – 0.904 | 0.886 | 0.904 | 0.886 | 365.5 |
| `rust` (témoin, non classé) | 0.907 | 0.905 – 0.965 | 0.905 | 0.965 | 1.282 | 365.8 |
| `zig` (témoin, non classé) | 1.052 | 1.050 – 1.076 | 1.050 | 1.076 | 1.726 | 366.9 |
| `zig-opt` | 1.054 | 1.046 – 1.057 | 1.046 | 1.057 | 1.729 | 366.9 |
| `csharp-opt` | 1.224 | 1.213 – 1.240 | 1.213 | 1.240 | 1.772 | 759.9 |
| `csharp` (témoin, non classé) | 1.224 | 1.220 – 1.230 | 1.220 | 1.230 | 1.769 | 759.9 |
| `rust-single` (témoin, non classé) | 1.347 | 1.338 – 1.354 | 1.338 | 1.354 | 1.341 | 365.6 |
| `tenor-opt` | 1.468 | 1.466 – 1.469 | 1.466 | 1.469 | 2.448 | 500.9 |
| `tenor` (témoin, non classé) | 1.468 | 1.464 – 1.472 | 1.464 | 1.472 | 2.449 | 500.9 |
| `go-opt` | 1.507 | 1.459 – 1.533 | 1.459 | 1.533 | 2.616 | 804.7 |
| `go` (témoin, non classé) | 1.522 | 1.481 – 1.543 | 1.481 | 1.543 | 2.644 | 804.7 |
| `nim-opt` | 1.607 | 1.604 – 1.616 | 1.604 | 1.616 | 1.999 | 852.6 |
| `nim` (témoin, non classé) | 1.611 | 1.605 – 1.618 | 1.605 | 1.618 | 2.003 | 852.5 |
| `csharp-single` (témoin, non classé) | 1.667 | 1.613 – 1.725 | 1.613 | 1.725 | 1.698 | 759.2 |
| `zig-single` (témoin, non classé) | 1.710 | 1.705 – 1.719 | 1.705 | 1.719 | 1.703 | 365.8 |
| `java-opt` | 1.721 | 1.676 – 1.741 | 1.676 | 1.741 | 2.504 | 972.0 |
| `java` (témoin, non classé) | 1.949 | 1.891 – 1.978 | 1.891 | 1.978 | 2.617 | 977.3 |
| `tenor-single` (témoin, non classé) | 1.962 | 1.957 – 1.967 | 1.957 | 1.967 | 1.954 | 500.8 |
| `nim-single` (témoin, non classé) | 1.998 | 1.993 – 2.003 | 1.993 | 2.003 | 1.990 | 852.2 |
| `go-single` (témoin, non classé) | 2.007 | 1.970 – 2.020 | 1.970 | 2.020 | 2.698 | 804.6 |
| `java-single` (témoin, non classé) | 2.046 | 2.023 – 2.062 | 2.023 | 2.062 | 2.339 | 977.1 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust` | 0.728 | 0.687 – 0.730 | conforme |
| `c-opt` | `c` | 0.959 | 0.944 – 0.972 | conforme |
| `csharp-opt` | `csharp` | 1.000 | 0.993 – 1.008 | copie justifiée : copy of csharp (multi); overlap 0.98 x, Parallel.For 1.02 x the multi (JOURNAL.md, opt table) |
| `go-opt` | `go` | 0.990 | 0.961 – 1.016 | copie justifiée : copy of go (multi); overlapping fill and compaction 0.99 x the multi (JOURNAL.md, opt table) |
| `java-opt` | `java` | 0.883 | 0.855 – 0.900 | conforme |
| `nim-opt` | `nim` | 0.997 | 0.993 – 1.002 | copie justifiée : copy of nim (multi); overlapping fill and compaction 1.01 x the multi (JOURNAL.md, opt table) |
| `tenor-opt` | `tenor` | 1.000 | 0.998 – 1.002 | copie justifiée : copy of tenor (multi); overlapping fill and compaction took 1.03 x the multi (JOURNAL.md, opt table) |
| `zig-opt` | `zig` | 1.002 | 0.991 – 1.004 | copie justifiée : copy of zig (multi); overlapping fill and compaction 0.99 x the multi (JOURNAL.md, opt table) |
