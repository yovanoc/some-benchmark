6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 13847724327398626058).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `rust-opt` | 0.924 | 0.923 – 0.935 | 0.923 | 0.935 | 2.749 | 2.5 |
| `rust` (témoin, non classé) | 0.926 | 0.923 – 0.988 | 0.923 | 0.988 | 2.749 | 2.5 |
| `tenor-opt` | 1.006 | 1.003 – 1.009 | 1.003 | 1.009 | 2.906 | 3.2 |
| `tenor` (témoin, non classé) | 1.006 | 1.004 – 1.009 | 1.004 | 1.009 | 2.905 | 3.3 |
| `c` (témoin, non classé) | 1.027 | 1.024 – 1.031 | 1.024 | 1.031 | 3.042 | 2.4 |
| `c-opt` | 1.027 | 1.024 – 1.030 | 1.024 | 1.030 | 3.041 | 2.4 |
| `go` (témoin, non classé) | 1.254 | 1.252 – 1.256 | 1.252 | 1.256 | 3.704 | 2.3 |
| `go-opt` | 1.254 | 1.252 – 1.265 | 1.252 | 1.265 | 3.702 | 2.3 |
| `csharp-opt` | 1.285 | 1.282 – 1.295 | 1.282 | 1.295 | 3.555 | 36.1 |
| `csharp` (témoin, non classé) | 1.291 | 1.286 – 1.295 | 1.286 | 1.295 | 3.559 | 36.2 |
| `java` (témoin, non classé) | 1.420 | 1.402 – 1.437 | 1.402 | 1.437 | 4.018 | 44.9 |
| `java-opt` | 1.423 | 1.418 – 1.432 | 1.418 | 1.432 | 4.025 | 44.9 |
| `nim-opt` | 1.992 | 1.990 – 1.993 | 1.990 | 1.993 | 5.939 | 2.7 |
| `nim` (témoin, non classé) | 1.993 | 1.992 – 1.995 | 1.992 | 1.995 | 5.941 | 2.6 |
| `tenor-single` (témoin, non classé) | 2.224 | 2.220 – 2.226 | 2.220 | 2.226 | 2.217 | 2.9 |
| `zig` (témoin, non classé) | 2.284 | 2.283 – 2.298 | 2.283 | 2.298 | 6.785 | 3.4 |
| `zig-opt` | 2.285 | 2.282 – 2.289 | 2.282 | 2.289 | 6.785 | 3.4 |
| `c-single` (témoin, non classé) | 2.735 | 2.733 – 2.738 | 2.733 | 2.738 | 2.726 | 2.3 |
| `rust-single` (témoin, non classé) | 2.736 | 2.735 – 2.753 | 2.735 | 2.753 | 2.727 | 2.2 |
| `csharp-single` (témoin, non classé) | 3.541 | 3.541 – 3.544 | 3.541 | 3.544 | 3.531 | 31.4 |
| `java-single` (témoin, non classé) | 3.609 | 3.606 – 3.615 | 3.606 | 3.615 | 3.728 | 44.0 |
| `go-single` (témoin, non classé) | 3.747 | 3.737 – 3.753 | 3.737 | 3.753 | 3.744 | 2.1 |
| `nim-single` (témoin, non classé) | 6.103 | 6.099 – 6.104 | 6.099 | 6.104 | 6.086 | 2.4 |
| `zig-single` (témoin, non classé) | 6.779 | 6.776 – 6.782 | 6.776 | 6.782 | 6.760 | 2.6 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust` | 0.999 | 0.963 – 1.005 | copie justifiée : copy of rust (multi); threads created once and a Barrier 1.00 x the multi (JOURNAL.md, opt table) |
| `c-opt` | `c` | 1.000 | 0.998 – 1.003 | copie justifiée : copy of c (multi); pthread barrier and OpenMP team both 1.08 x the multi (JOURNAL.md, opt table) |
| `csharp-opt` | `csharp` | 0.995 | 0.991 – 1.003 | copie justifiée : copy of csharp (multi); threads created once, a Barrier and AggressiveInlining 1.02 x the multi (JOURNAL.md, opt table) |
| `go-opt` | `go` | 1.000 | 0.999 – 1.005 | copie justifiée : copy of go (multi); rows taken from an atomic counter 1.00 x the multi (JOURNAL.md, opt table) |
| `java-opt` | `java` | 1.002 | 0.993 – 1.007 | copie justifiée : copy of java (multi); threads created once and a Phaser 0.98 x the multi (JOURNAL.md, opt table) |
| `nim-opt` | `nim` | 0.999 | 0.998 – 1.000 | copie justifiée : copy of nim (multi); the standard library has no barrier (JOURNAL.md, opt table) |
| `tenor-opt` | `tenor` | 0.999 | 0.995 – 1.003 | copie justifiée : copy of tenor (multi); tenor.util.concurrent has no barrier, its ThreadPool was slower (JOURNAL.md, opt table) |
| `zig-opt` | `zig` | 1.000 | 0.997 – 1.002 | copie justifiée : copy of zig (multi); the pool of std.Io.Threaded 0.99 x the multi (JOURNAL.md, opt table) |
