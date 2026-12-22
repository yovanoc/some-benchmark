6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 2948691246507774229).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `tenor-opt` | 0.411 | 0.410 – 0.412 | 0.410 | 0.412 | 1.214 | 4.7 |
| `tenor` (témoin, non classé) | 0.645 | 0.644 – 0.649 | 0.644 | 0.649 | 1.215 | 4.6 |
| `c-opt` | 0.865 | 0.862 – 0.866 | 0.862 | 0.866 | 2.574 | 4.1 |
| `nim-opt` | 0.875 | 0.872 – 0.875 | 0.872 | 0.875 | 2.600 | 4.4 |
| `go-opt` | 0.894 | 0.893 – 0.895 | 0.893 | 0.895 | 2.657 | 4.0 |
| `zig-opt` | 0.898 | 0.891 – 0.899 | 0.891 | 0.899 | 2.668 | 5.1 |
| `rust-opt` | 0.900 | 0.898 – 0.900 | 0.898 | 0.900 | 2.677 | 4.1 |
| `csharp-opt` | 0.975 | 0.971 – 0.977 | 0.971 | 0.977 | 2.766 | 33.5 |
| `java-opt` | 1.000 | 0.993 – 1.008 | 0.993 | 1.008 | 2.848 | 43.3 |
| `tenor-single` (témoin, non classé) | 1.203 | 1.202 – 1.203 | 1.202 | 1.203 | 1.198 | 2.7 |
| `c` (témoin, non classé) | 1.437 | 1.436 – 1.438 | 1.436 | 1.438 | 2.552 | 4.1 |
| `nim` (témoin, non classé) | 1.467 | 1.463 – 1.470 | 1.463 | 1.470 | 2.595 | 4.4 |
| `rust` (témoin, non classé) | 1.494 | 1.487 – 1.497 | 1.487 | 1.497 | 2.658 | 4.1 |
| `go` (témoin, non classé) | 1.494 | 1.494 – 1.496 | 1.494 | 1.496 | 2.661 | 4.0 |
| `zig` (témoin, non classé) | 1.496 | 1.491 – 1.496 | 1.491 | 1.496 | 2.668 | 5.1 |
| `csharp` (témoin, non classé) | 1.586 | 1.584 – 1.588 | 1.584 | 1.588 | 2.762 | 33.1 |
| `java` (témoin, non classé) | 1.612 | 1.601 – 1.618 | 1.601 | 1.618 | 2.891 | 45.0 |
| `nim-single` (témoin, non classé) | 2.599 | 2.595 – 2.601 | 2.595 | 2.601 | 2.592 | 2.1 |
| `c-single` (témoin, non classé) | 2.650 | 2.648 – 2.651 | 2.648 | 2.651 | 2.642 | 2.2 |
| `go-single` (témoin, non classé) | 2.658 | 2.655 – 2.659 | 2.655 | 2.659 | 2.657 | 2.1 |
| `zig-single` (témoin, non classé) | 2.675 | 2.674 – 2.676 | 2.674 | 2.676 | 2.667 | 2.2 |
| `rust-single` (témoin, non classé) | 2.680 | 2.680 – 2.680 | 2.680 | 2.680 | 2.672 | 2.1 |
| `csharp-single` (témoin, non classé) | 2.784 | 2.780 – 2.789 | 2.780 | 2.789 | 2.813 | 35.1 |
| `java-single` (témoin, non classé) | 2.806 | 2.740 – 2.809 | 2.740 | 2.809 | 2.880 | 41.3 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust` | 0.602 | 0.601 – 0.604 | conforme |
| `c-opt` | `c` | 0.602 | 0.600 – 0.602 | conforme |
| `csharp-opt` | `csharp` | 0.615 | 0.612 – 0.616 | conforme |
| `go-opt` | `go` | 0.598 | 0.597 – 0.599 | conforme |
| `java-opt` | `java` | 0.620 | 0.615 – 0.627 | conforme |
| `nim-opt` | `nim` | 0.596 | 0.595 – 0.598 | conforme |
| `tenor-opt` | `tenor` | 0.637 | 0.634 – 0.639 | conforme |
| `zig-opt` | `zig` | 0.600 | 0.599 – 0.601 | conforme |
