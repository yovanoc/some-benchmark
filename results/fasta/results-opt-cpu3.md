6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 10936955800177956354).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `tenor-opt` | 0.717 | 0.713 – 0.731 | 0.713 | 0.731 | 1.771 | 30.5 |
| `rust-opt` | 0.852 | 0.850 – 0.854 | 0.850 | 0.854 | 2.333 | 19.2 |
| `c-opt` | 0.918 | 0.916 – 0.922 | 0.916 | 0.922 | 2.491 | 19.0 |
| `zig-opt` | 0.927 | 0.921 – 0.934 | 0.921 | 0.934 | 2.515 | 19.9 |
| `go-opt` | 0.937 | 0.935 – 0.938 | 0.935 | 0.938 | 2.536 | 34.8 |
| `tenor` (témoin, non classé) | 1.124 | 1.119 – 1.126 | 1.119 | 1.126 | 1.814 | 19.6 |
| `java-opt` | 1.142 | 1.113 – 1.154 | 1.113 | 1.154 | 2.916 | 66.3 |
| `tenor-single` (témoin, non classé) | 1.183 | 1.171 – 1.185 | 1.171 | 1.185 | 1.179 | 2.6 |
| `csharp-opt` | 1.218 | 1.177 – 1.239 | 1.177 | 1.239 | 3.156 | 68.4 |
| `rust` (témoin, non classé) | 1.219 | 1.217 – 1.220 | 1.217 | 1.220 | 2.335 | 10.8 |
| `zig` (témoin, non classé) | 1.251 | 1.249 – 1.252 | 1.249 | 1.252 | 2.368 | 11.8 |
| `nim-opt` | 1.256 | 1.254 – 1.257 | 1.254 | 1.257 | 3.481 | 19.4 |
| `c` (témoin, non classé) | 1.262 | 1.260 – 1.267 | 1.260 | 1.267 | 2.420 | 10.7 |
| `go` (témoin, non classé) | 1.425 | 1.424 – 1.427 | 1.424 | 1.427 | 2.524 | 18.8 |
| `nim` (témoin, non classé) | 1.585 | 1.584 – 1.587 | 1.584 | 1.587 | 3.412 | 11.0 |
| `java` (témoin, non classé) | 1.694 | 1.679 – 1.750 | 1.679 | 1.750 | 3.186 | 59.2 |
| `csharp` (témoin, non classé) | 1.825 | 1.815 – 1.842 | 1.815 | 1.842 | 3.130 | 54.7 |
| `zig-single` (témoin, non classé) | 2.361 | 2.358 – 2.362 | 2.358 | 2.362 | 2.352 | 2.3 |
| `rust-single` (témoin, non classé) | 2.481 | 2.478 – 2.482 | 2.478 | 2.482 | 2.473 | 2.1 |
| `nim-single` (témoin, non classé) | 2.539 | 2.533 – 2.540 | 2.533 | 2.540 | 2.531 | 2.2 |
| `c-single` (témoin, non classé) | 2.578 | 2.576 – 2.579 | 2.576 | 2.579 | 2.569 | 2.1 |
| `go-single` (témoin, non classé) | 2.707 | 2.705 – 2.723 | 2.705 | 2.723 | 2.706 | 2.1 |
| `java-single` (témoin, non classé) | 3.219 | 3.211 – 3.372 | 3.211 | 3.372 | 3.302 | 40.7 |
| `csharp-single` (témoin, non classé) | 3.355 | 3.349 – 3.359 | 3.349 | 3.359 | 3.380 | 32.9 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust` | 0.699 | 0.697 – 0.701 | conforme |
| `c-opt` | `c` | 0.727 | 0.724 – 0.729 | conforme |
| `csharp-opt` | `csharp` | 0.668 | 0.647 – 0.683 | conforme |
| `go-opt` | `go` | 0.658 | 0.657 – 0.658 | conforme |
| `java-opt` | `java` | 0.674 | 0.661 – 0.683 | conforme |
| `nim-opt` | `nim` | 0.792 | 0.791 – 0.793 | conforme |
| `tenor-opt` | `tenor` | 0.638 | 0.634 – 0.651 | conforme |
| `zig-opt` | `zig` | 0.741 | 0.736 – 0.745 | conforme |
