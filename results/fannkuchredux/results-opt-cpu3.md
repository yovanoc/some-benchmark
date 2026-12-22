6 manches (+1 d'échauffement), ordre tiré au hasard à chaque manche (graine 8844375829770331346).

| Programme | Temps réel, médiane (s) | IC 95 % (s) | Min (s) | Max (s) | Temps CPU, médiane (s) | Mémoire, médiane (Mio) |
|:---|---:|---:|---:|---:|---:|---:|
| `tenor-opt` | 0.844 | 0.843 – 0.848 | 0.843 | 0.848 | 2.507 | 2.8 |
| `tenor` (témoin, non classé) | 0.845 | 0.843 – 0.845 | 0.843 | 0.845 | 2.510 | 2.8 |
| `zig-opt` | 1.729 | 1.729 – 1.730 | 1.729 | 1.730 | 5.159 | 3.2 |
| `rust-opt` | 1.740 | 1.738 – 1.745 | 1.738 | 1.745 | 5.125 | 2.4 |
| `rust` (témoin, non classé) | 1.745 | 1.742 – 1.747 | 1.742 | 1.747 | 5.133 | 2.4 |
| `c-opt` | 1.776 | 1.765 – 1.778 | 1.765 | 1.778 | 5.234 | 2.4 |
| `c` (témoin, non classé) | 1.777 | 1.765 – 1.781 | 1.765 | 1.781 | 5.236 | 2.4 |
| `nim` (témoin, non classé) | 1.819 | 1.819 – 1.821 | 1.819 | 1.821 | 5.337 | 2.4 |
| `nim-opt` | 1.820 | 1.820 – 1.829 | 1.820 | 1.829 | 5.338 | 2.4 |
| `zig` (témoin, non classé) | 1.822 | 1.821 – 1.823 | 1.821 | 1.823 | 5.344 | 3.1 |
| `go` (témoin, non classé) | 1.923 | 1.920 – 1.927 | 1.920 | 1.927 | 5.661 | 2.1 |
| `go-opt` | 1.926 | 1.922 – 1.927 | 1.922 | 1.927 | 5.661 | 2.1 |
| `java` (témoin, non classé) | 2.231 | 2.147 – 2.658 | 2.147 | 2.658 | 6.395 | 43.6 |
| `csharp-opt` | 2.312 | 2.204 – 2.335 | 2.204 | 2.335 | 6.765 | 33.6 |
| `java-opt` | 2.404 | 2.343 – 2.456 | 2.343 | 2.456 | 7.043 | 44.9 |
| `tenor-single` (témoin, non classé) | 2.665 | 2.663 – 2.670 | 2.663 | 2.670 | 2.657 | 2.6 |
| `csharp` (témoin, non classé) | 2.693 | 2.675 – 2.719 | 2.675 | 2.719 | 6.825 | 33.2 |
| `rust-single` (témoin, non classé) | 4.910 | 4.900 – 4.934 | 4.900 | 4.934 | 4.895 | 2.2 |
| `zig-single` (témoin, non classé) | 5.046 | 5.037 – 5.164 | 5.037 | 5.164 | 5.031 | 2.2 |
| `c-single` (témoin, non classé) | 5.181 | 5.174 – 5.252 | 5.174 | 5.252 | 5.165 | 2.2 |
| `go-single` (témoin, non classé) | 5.522 | 5.519 – 5.529 | 5.519 | 5.529 | 5.519 | 2.1 |
| `java-single` (témoin, non classé) | 6.393 | 6.087 – 7.307 | 6.087 | 7.307 | 6.464 | 41.7 |
| `csharp-single` (témoin, non classé) | 6.448 | 6.445 – 6.451 | 6.445 | 6.451 | 6.432 | 34.7 |
| `nim-single` (témoin, non classé) | 6.947 | 6.888 – 6.956 | 6.888 | 6.956 | 6.928 | 2.1 |

Contrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.

| Programme | Témoin | Rapport | IC 95 % | Verdict |
|:---|:---|---:|---:|:---|
| `rust-opt` | `rust` | 0.998 | 0.997 – 1.000 | copie justifiée : copy of rust (multi); dynamic blocks 0.98 x the multi, no other family applies (JOURNAL.md, opt table) |
| `c-opt` | `c` | 1.000 | 0.994 – 1.007 | copie justifiée : copy of c (multi); dynamic blocks 1.02 x the multi, no other family applies (JOURNAL.md, opt table) |
| `csharp-opt` | `csharp` | 0.858 | 0.834 – 0.866 | conforme |
| `go-opt` | `go` | 1.001 | 1.000 – 1.003 | copie justifiée : copy of go (multi); dynamic blocks 0.99 x the multi, no other family applies (JOURNAL.md, opt table) |
| `java-opt` | `java` | 1.078 | 0.920 – 1.106 | non conforme : moins de 3 % de gain ou IC qui atteint 1 |
| `nim-opt` | `nim` | 1.000 | 1.000 – 1.002 | copie justifiée : copy of nim (multi); dynamic blocks 0.99 x the multi, no other family applies (JOURNAL.md, opt table) |
| `tenor-opt` | `tenor` | 0.999 | 0.998 – 1.003 | copie justifiée : copy of tenor (multi); dynamic blocks 1.00 x the multi with tenorc 2026.12.41, arrays on the stack 2 x slower (JOURNAL.md, opt table) |
| `zig-opt` | `zig` | 0.949 | 0.949 – 0.949 | conforme |
