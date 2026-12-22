6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 1861852288576290481).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `nim-opt` | 1.818 | 1.808 – 1.854 | 1.808 | 1.854 | 4.526 | 297.3 |
| `rust-opt` | 2.587 | 2.472 – 2.693 | 2.472 | 2.693 | 6.580 | 250.5 |
| `go-opt` | 3.026 | 2.938 – 3.137 | 2.938 | 3.137 | 7.976 | 318.7 |
| `java-opt` | 3.580 | 3.372 – 3.790 | 3.372 | 3.790 | 9.247 | 1419.7 |
| `c-opt` | 3.704 | 3.680 – 3.719 | 3.680 | 3.719 | 10.041 | 190.0 |
| `nim-single` (témoin, non classé) | 4.070 | 4.057 – 4.101 | 4.057 | 4.101 | 4.055 | 215.2 |
| `java-single` (témoin, non classé) | 4.426 | 4.311 – 4.791 | 4.311 | 4.791 | 6.934 | 1229.0 |
| `zig-opt` | 4.737 | 4.687 – 4.779 | 4.687 | 4.779 | 11.893 | 261.1 |
| `tenor-opt` | 4.766 | 4.752 – 4.771 | 4.752 | 4.771 | 4.749 | 182.7 |
| `rust-single` (témoin, non classé) | 4.807 | 4.791 – 4.816 | 4.791 | 4.816 | 4.788 | 174.9 |
| `go-single` (témoin, non classé) | 4.888 | 4.773 – 4.938 | 4.773 | 4.938 | 8.172 | 258.3 |
| `zig-single` (témoin, non classé) | 5.553 | 5.539 – 5.559 | 5.539 | 5.559 | 5.533 | 262.0 |
| `c-single` (témoin, non classé) | 7.339 | 7.333 – 7.354 | 7.333 | 7.354 | 7.313 | 162.7 |
| `tenor-single` (témoin, non classé) | 7.656 | 7.637 – 7.675 | 7.637 | 7.675 | 7.626 | 221.8 |
| `csharp-opt` | 8.278 | 8.189 – 8.483 | 8.189 | 8.483 | 12.802 | 1233.0 |
| `csharp-single` (témoin, non classé) | 9.852 | 9.659 – 10.175 | 9.659 | 10.175 | 11.113 | 736.7 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust-single` | 0.538 | 0.521 – 0.553 | conforme |
| `c-opt` | `c-single` | 0.505 | 0.502 – 0.506 | conforme |
| `csharp-opt` | `csharp-single` | 0.840 | 0.821 – 0.864 | conforme |
| `go-opt` | `go-single` | 0.619 | 0.603 – 0.638 | conforme |
| `java-opt` | `java-single` | 0.809 | 0.768 – 0.834 | conforme |
| `nim-opt` | `nim-single` | 0.447 | 0.444 – 0.454 | conforme |
| `tenor-opt` | `tenor-single` | 0.623 | 0.621 – 0.624 | conforme |
| `zig-opt` | `zig-single` | 0.853 | 0.846 – 0.860 | conforme |
