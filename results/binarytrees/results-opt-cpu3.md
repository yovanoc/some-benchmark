6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 2265582805763233620).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `c-opt` | 0.469 | 0.466 – 0.475 | 0.466 | 0.475 | 1.374 | 66.3 |
| `tenor-opt` | 0.497 | 0.484 – 0.530 | 0.484 | 0.530 | 1.459 | 66.7 |
| `zig-opt` | 0.613 | 0.608 – 0.614 | 0.608 | 0.614 | 1.793 | 114.9 |
| `java-opt` | 1.207 | 1.195 – 1.276 | 1.195 | 1.276 | 2.946 | 892.0 |
| `java` (témoin, non classé) | 1.297 | 1.199 – 1.579 | 1.199 | 1.579 | 3.188 | 1064.0 |
| `nim-opt` | 1.774 | 1.771 – 1.804 | 1.771 | 1.804 | 5.211 | 132.4 |
| `nim` (témoin, non classé) | 2.140 | 2.136 – 2.171 | 2.136 | 2.171 | 5.807 | 148.7 |
| `java-single` (témoin, non classé) | 2.559 | 2.230 – 3.205 | 2.230 | 3.205 | 3.056 | 1197.8 |
| `tenor` (témoin, non classé) | 2.681 | 2.620 – 2.745 | 2.620 | 2.745 | 7.643 | 42.8 |
| `tenor-single` (témoin, non classé) | 2.999 | 2.983 – 3.024 | 2.983 | 3.024 | 2.988 | 34.7 |
| `go` (témoin, non classé) | 4.480 | 4.447 – 4.508 | 4.447 | 4.508 | 12.955 | 94.7 |
| `go-opt` | 4.492 | 4.467 – 4.520 | 4.467 | 4.520 | 13.007 | 109.4 |
| `c` (témoin, non classé) | 4.588 | 4.561 – 4.610 | 4.561 | 4.610 | 12.972 | 113.9 |
| `zig` (témoin, non classé) | 4.750 | 4.744 – 4.782 | 4.744 | 4.782 | 13.459 | 115.1 |
| `nim-single` (témoin, non classé) | 5.592 | 5.578 – 5.632 | 5.578 | 5.632 | 5.574 | 116.0 |
| `rust` (témoin, non classé) | 5.871 | 5.861 – 5.906 | 5.861 | 5.906 | 16.594 | 82.0 |
| `rust-opt` | 5.876 | 5.864 – 5.908 | 5.864 | 5.908 | 16.625 | 82.0 |
| `csharp-single` (témoin, non classé) | 6.145 | 5.946 – 6.182 | 5.946 | 6.182 | 6.447 | 209.2 |
| `csharp-opt` | 6.150 | 6.079 – 6.249 | 6.079 | 6.249 | 6.440 | 215.2 |
| `csharp` (témoin, non classé) | 6.518 | 6.391 – 6.595 | 6.391 | 6.595 | 8.934 | 412.7 |
| `go-single` (témoin, non classé) | 6.892 | 6.852 – 6.904 | 6.852 | 6.904 | 13.526 | 64.0 |
| `c-single` (témoin, non classé) | 9.191 | 9.178 – 9.222 | 9.178 | 9.222 | 9.162 | 66.2 |
| `zig-single` (témoin, non classé) | 9.621 | 9.614 – 9.634 | 9.614 | 9.634 | 9.591 | 66.3 |
| `rust-single` (témoin, non classé) | 12.778 | 12.752 – 12.804 | 12.752 | 12.804 | 12.731 | 66.0 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust` | 1.001 | 0.997 – 1.005 | copie justifiée : copy of rust (multi); dynamic blocks 0.99 x the multi, no standard arena (JOURNAL.md, opt table) |
| `c-opt` | `c` | 0.102 | 0.102 – 0.104 | conforme |
| `csharp-opt` | `csharp-single` | 1.001 | 0.989 – 1.031 | copie justifiée : copy of csharp-single; the default GC stops every thread, multi 1.06 and opt 1.05 x the single (JOURNAL.md, opt table) |
| `go-opt` | `go` | 1.003 | 0.999 – 1.010 | copie justifiée : copy of go (multi); dynamic blocks 0.98 x, sync.Pool +64 % (JOURNAL.md, opt table) |
| `java-opt` | `java` | 0.930 | 0.780 – 0.972 | copie justifiée : copy of java (multi); atomic counter of blocks 1.05 and 1.07 x the multi (JOURNAL.md, opt table) |
| `nim-opt` | `nim` | 0.829 | 0.824 – 0.839 | conforme |
| `tenor-opt` | `tenor` | 0.185 | 0.179 – 0.201 | conforme |
| `zig-opt` | `zig` | 0.129 | 0.129 – 0.129 | conforme |
