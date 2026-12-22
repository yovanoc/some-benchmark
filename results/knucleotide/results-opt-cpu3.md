6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 15917912376310923120).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `c-opt` | 0.797 | 0.794 – 0.799 | 0.794 | 0.799 | 2.158 | 48.1 |
| `rust-opt` | 0.829 | 0.823 – 0.831 | 0.823 | 0.831 | 2.223 | 42.2 |
| `c` (témoin, non classé) | 0.902 | 0.901 – 0.906 | 0.901 | 0.906 | 2.453 | 42.4 |
| `rust` (témoin, non classé) | 0.921 | 0.918 – 0.921 | 0.918 | 0.921 | 2.476 | 42.3 |
| `zig-opt` | 1.067 | 1.063 – 1.070 | 1.063 | 1.070 | 2.628 | 85.8 |
| `go` (témoin, non classé) | 1.229 | 1.225 – 1.237 | 1.225 | 1.237 | 2.966 | 96.2 |
| `go-opt` | 1.231 | 1.219 – 1.237 | 1.219 | 1.237 | 2.975 | 96.7 |
| `csharp-opt` | 1.368 | 1.358 – 1.400 | 1.358 | 1.400 | 3.003 | 173.8 |
| `csharp` (témoin, non classé) | 1.368 | 1.361 – 1.374 | 1.361 | 1.374 | 2.997 | 173.8 |
| `zig` (témoin, non classé) | 1.411 | 1.405 – 1.413 | 1.405 | 1.413 | 3.642 | 80.0 |
| `nim-opt` | 1.511 | 1.508 – 1.513 | 1.508 | 1.513 | 3.693 | 126.7 |
| `c-single` (témoin, non classé) | 1.525 | 1.510 – 1.552 | 1.510 | 1.552 | 1.519 | 38.2 |
| `java-opt` | 1.526 | 1.493 – 1.539 | 1.493 | 1.539 | 3.760 | 182.6 |
| `nim` (témoin, non classé) | 1.598 | 1.595 – 1.607 | 1.595 | 1.607 | 3.920 | 115.0 |
| `rust-single` (témoin, non classé) | 1.652 | 1.628 – 1.660 | 1.628 | 1.660 | 1.645 | 38.2 |
| `java` (témoin, non classé) | 1.662 | 1.590 – 1.837 | 1.590 | 1.837 | 3.932 | 184.9 |
| `tenor-opt` | 1.880 | 1.867 – 1.945 | 1.867 | 1.945 | 5.152 | 51.1 |
| `tenor` (témoin, non classé) | 1.883 | 1.870 – 1.886 | 1.870 | 1.886 | 5.142 | 51.4 |
| `go-single` (témoin, non classé) | 2.083 | 2.056 – 2.105 | 2.056 | 2.105 | 2.154 | 91.2 |
| `csharp-single` (témoin, non classé) | 2.126 | 2.119 – 2.145 | 2.119 | 2.145 | 2.130 | 124.7 |
| `java-single` (témoin, non classé) | 2.173 | 2.157 – 2.191 | 2.157 | 2.191 | 2.458 | 148.2 |
| `tenor-single` (témoin, non classé) | 2.232 | 2.203 – 2.243 | 2.203 | 2.243 | 2.223 | 50.4 |
| `zig-single` (témoin, non classé) | 2.382 | 2.377 – 2.425 | 2.377 | 2.425 | 2.372 | 61.3 |
| `nim-single` (témoin, non classé) | 2.805 | 2.767 – 2.825 | 2.767 | 2.825 | 2.794 | 79.0 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust` | 0.900 | 0.896 – 0.902 | conforme |
| `c-opt` | `c` | 0.883 | 0.880 – 0.886 | conforme |
| `csharp-opt` | `csharp` | 1.000 | 0.994 – 1.010 | copie justifiée : copy of csharp (multi); blocks taken one by one 1.00 x the multi, AggressiveInlining -0.4 % (JOURNAL.md, opt table) |
| `go-opt` | `go` | 1.002 | 0.996 – 1.006 | copie justifiée : copy of go (multi); blocks taken one by one 0.99 x the multi (JOURNAL.md, opt table) |
| `java-opt` | `java` | 0.919 | 0.873 – 0.933 | conforme |
| `nim-opt` | `nim` | 0.945 | 0.940 – 0.947 | conforme |
| `tenor-opt` | `tenor` | 0.999 | 0.994 – 1.017 | copie justifiée : copy of tenor (multi); blocks taken one by one 1.00 x the multi (JOURNAL.md, opt table) |
| `zig-opt` | `zig` | 0.756 | 0.753 – 0.759 | conforme |
