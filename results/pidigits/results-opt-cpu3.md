6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 5203889910574325233).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `c-single` (témoin, non classé) | 4.010 | 4.008 – 4.016 | 4.008 | 4.016 | 3.996 | 2.9 |
| `c-opt` | 4.011 | 4.006 – 4.014 | 4.006 | 4.014 | 3.997 | 2.9 |
| `rust-opt` | 4.190 | 4.188 – 4.201 | 4.188 | 4.201 | 4.175 | 2.7 |
| `rust-single` (témoin, non classé) | 4.190 | 4.188 – 4.197 | 4.188 | 4.197 | 4.175 | 2.6 |
| `java-single` (témoin, non classé) | 5.227 | 5.178 – 5.289 | 5.178 | 5.289 | 5.639 | 232.2 |
| `java-opt` | 5.234 | 5.178 – 5.283 | 5.178 | 5.283 | 5.660 | 232.1 |
| `go-opt` | 5.866 | 5.860 – 5.872 | 5.860 | 5.872 | 6.090 | 7.7 |
| `go-single` (témoin, non classé) | 5.878 | 5.872 – 5.884 | 5.872 | 5.884 | 6.106 | 7.8 |
| `zig-opt` | 5.937 | 5.935 – 5.939 | 5.935 | 5.939 | 5.917 | 2.9 |
| `zig-single` (témoin, non classé) | 5.940 | 5.938 – 5.945 | 5.938 | 5.945 | 5.920 | 3.0 |
| `tenor-single` (témoin, non classé) | 6.880 | 6.875 – 6.884 | 6.875 | 6.884 | 6.856 | 3.2 |
| `tenor-opt` | 6.885 | 6.881 – 6.891 | 6.881 | 6.891 | 6.860 | 3.1 |
| `csharp-opt` | 6.958 | 6.847 – 7.214 | 6.847 | 7.214 | 7.000 | 46.9 |
| `csharp-single` (témoin, non classé) | 6.968 | 6.940 – 7.047 | 6.940 | 7.047 | 7.008 | 46.9 |
| `nim-single` (témoin, non classé) | 7.655 | 7.645 – 7.669 | 7.645 | 7.669 | 7.629 | 4.6 |
| `nim-opt` | 7.660 | 7.650 – 7.670 | 7.650 | 7.670 | 7.633 | 4.6 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust-single` | 1.000 | 0.999 – 1.001 | copie justifiée : copy of rust-single; sequential spigot (JOURNAL.md, opt table) |
| `c-opt` | `c-single` | 1.000 | 0.999 – 1.001 | copie justifiée : copy of c-single; sequential spigot (JOURNAL.md, opt table) |
| `csharp-opt` | `csharp-single` | 0.999 | 0.980 – 1.018 | copie justifiée : copy of csharp-single; sequential spigot (JOURNAL.md, opt table) |
| `go-opt` | `go-single` | 0.998 | 0.997 – 0.999 | copie justifiée : copy of go-single; sequential spigot (JOURNAL.md, opt table) |
| `java-opt` | `java-single` | 1.001 | 0.992 – 1.015 | copie justifiée : copy of java-single; sequential spigot (JOURNAL.md, opt table) |
| `nim-opt` | `nim-single` | 1.001 | 0.999 – 1.002 | copie justifiée : copy of nim-single; sequential spigot (JOURNAL.md, opt table) |
| `tenor-opt` | `tenor-single` | 1.001 | 1.000 – 1.002 | copie justifiée : copy of tenor-single; sequential spigot (JOURNAL.md, opt table) |
| `zig-opt` | `zig-single` | 0.999 | 0.999 – 1.000 | copie justifiée : copy of zig-single; sequential spigot (JOURNAL.md, opt table) |
