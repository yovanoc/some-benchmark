6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 16742594751776938510).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `rust-opt` | 3.373 | 3.371 – 3.377 | 3.371 | 3.377 | 3.835 | 2.4 |
| `zig-opt` | 3.373 | 3.372 – 3.375 | 3.372 | 3.375 | 3.831 | 3.0 |
| `c-opt` | 3.376 | 3.375 – 3.380 | 3.375 | 3.380 | 3.836 | 2.3 |
| `nim-opt` | 3.736 | 3.730 – 3.792 | 3.730 | 3.792 | 4.292 | 2.7 |
| `go-opt` | 3.788 | 3.786 – 3.795 | 3.786 | 3.795 | 4.917 | 6.4 |
| `java-opt` | 3.820 | 3.728 – 3.857 | 3.728 | 3.857 | 5.559 | 56.6 |
| `c-single` (témoin, non classé) | 3.824 | 3.823 – 3.825 | 3.823 | 3.825 | 3.813 | 2.3 |
| `rust-single` (témoin, non classé) | 3.832 | 3.832 – 3.834 | 3.832 | 3.834 | 3.822 | 2.2 |
| `zig-single` (témoin, non classé) | 3.843 | 3.842 – 3.846 | 3.842 | 3.846 | 3.832 | 2.3 |
| `csharp-opt` | 4.115 | 4.114 – 4.126 | 4.114 | 4.126 | 5.515 | 39.1 |
| `nim-single` (témoin, non classé) | 4.295 | 4.288 – 4.300 | 4.288 | 4.300 | 4.283 | 2.3 |
| `tenor-opt` | 4.804 | 4.800 – 4.805 | 4.800 | 4.805 | 5.879 | 3.5 |
| `java-single` (témoin, non classé) | 4.914 | 4.913 – 4.939 | 4.913 | 4.939 | 5.472 | 51.1 |
| `go-single` (témoin, non classé) | 4.921 | 4.920 – 4.924 | 4.920 | 4.924 | 4.919 | 6.1 |
| `csharp-single` (témoin, non classé) | 5.191 | 5.187 – 5.200 | 5.187 | 5.200 | 5.243 | 38.1 |
| `tenor-single` (témoin, non classé) | 6.108 | 6.106 – 6.123 | 6.106 | 6.123 | 6.092 | 2.9 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust-single` | 0.880 | 0.880 – 0.881 | conforme |
| `c-opt` | `c-single` | 0.883 | 0.883 – 0.883 | conforme |
| `csharp-opt` | `csharp-single` | 0.793 | 0.791 – 0.793 | conforme |
| `go-opt` | `go-single` | 0.770 | 0.769 – 0.770 | conforme |
| `java-opt` | `java-single` | 0.777 | 0.760 – 0.783 | conforme |
| `nim-opt` | `nim-single` | 0.870 | 0.868 – 0.881 | conforme |
| `tenor-opt` | `tenor-single` | 0.786 | 0.785 – 0.787 | conforme |
| `zig-opt` | `zig-single` | 0.878 | 0.877 – 0.878 | conforme |
