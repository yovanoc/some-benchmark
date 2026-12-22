6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 17980476119115931740).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `zig-opt` | 2.871 | 2.866 – 2.875 | 2.866 | 2.875 | 3.190 | 303.6 |
| `nim-opt` | 3.987 | 3.974 – 4.017 | 3.974 | 4.017 | 4.227 | 159.3 |
| `nim-single` (témoin, non classé) | 4.207 | 4.201 – 4.217 | 4.201 | 4.217 | 4.192 | 159.0 |
| `java-single` (témoin, non classé) | 4.830 | 4.756 – 5.077 | 4.756 | 5.077 | 7.134 | 1369.9 |
| `java-opt` | 4.866 | 4.801 – 5.110 | 4.801 | 5.110 | 7.195 | 1380.9 |
| `go-single` (témoin, non classé) | 4.916 | 4.894 – 4.963 | 4.894 | 4.963 | 6.483 | 199.5 |
| `go-opt` | 4.918 | 4.890 – 4.938 | 4.890 | 4.938 | 6.474 | 203.8 |
| `tenor-single` (témoin, non classé) | 5.293 | 5.271 – 5.309 | 5.271 | 5.309 | 5.272 | 157.8 |
| `tenor-opt` | 5.297 | 5.274 – 5.305 | 5.274 | 5.305 | 5.277 | 157.8 |
| `rust-opt` | 5.758 | 5.674 – 5.846 | 5.674 | 5.846 | 6.051 | 199.3 |
| `rust-single` (témoin, non classé) | 6.262 | 6.221 – 6.268 | 6.221 | 6.268 | 6.238 | 198.7 |
| `zig-single` (témoin, non classé) | 6.384 | 6.376 – 6.394 | 6.376 | 6.394 | 6.360 | 234.6 |
| `c-opt` | 6.387 | 6.328 – 6.456 | 6.328 | 6.456 | 6.677 | 187.0 |
| `c-single` (témoin, non classé) | 6.676 | 6.638 – 6.702 | 6.638 | 6.702 | 6.651 | 186.4 |
| `csharp-opt` | 11.941 | 11.853 – 12.093 | 11.853 | 12.093 | 13.533 | 978.8 |
| `csharp-single` (témoin, non classé) | 11.973 | 11.789 – 12.055 | 11.789 | 12.055 | 13.598 | 980.1 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust-single` | 0.920 | 0.907 – 0.935 | conforme |
| `c-opt` | `c-single` | 0.957 | 0.946 – 0.969 | conforme |
| `csharp-opt` | `csharp-single` | 0.997 | 0.992 – 1.004 | copie justifiée : copy of csharp-single; parallel walk 1.00 x the single, the sequential parse dominates (JOURNAL.md, opt table) |
| `go-opt` | `go-single` | 1.000 | 0.995 – 1.004 | copie justifiée : copy of go-single; parallel walk 0.99 x the single, the sequential parse dominates (JOURNAL.md, opt table) |
| `java-opt` | `java-single` | 1.007 | 0.971 – 1.044 | copie justifiée : copy of java-single; parallel walk 0.99 x the single, the sequential parse dominates (JOURNAL.md, opt table) |
| `nim-opt` | `nim-single` | 0.948 | 0.944 – 0.951 | conforme |
| `tenor-opt` | `tenor-single` | 1.001 | 0.998 – 1.004 | copie justifiée : copy of tenor-single; a parallel walk and regions were measured slower (JOURNAL.md, opt table) |
| `zig-opt` | `zig-single` | 0.450 | 0.449 – 0.450 | conforme |
