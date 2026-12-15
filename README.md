# Benchmarks des exemples

Les algorithmes sont rangés dans `algos/`. Chaque dossier d'algorithme (`algos/fasta/`,
`algos/nbody/`, …) contient un programme par langage (Tenor, C, Rust, Zig, Nim, Go, Java et
C#) et par tableau. Tous les programmes d'un tableau suivent le même algorithme naïf, décrit
dans le `README.md` du tableau : le benchmark compare les langages et leurs compilateurs, pas des
astuces d'implémentation.

**Bibliothèques.** Chaque programme utilise la bibliothèque standard de son langage. Ce qu'elle
ne fournit pas (grands entiers, JSON, expressions régulières, zstd, tâches légères…) vient de la
bibliothèque de référence de son écosystème, la plus utilisée pour cet usage (GMP, serde_json,
tokio…), marquée † dans le rapport (note déduite des fichiers de compilation, voir Rapport). S'il n'en existe pas de reconnue, le
programme utilise ce que la bibliothèque standard fournit (des threads système à la place de
tâches légères, par exemple) et la note le dit. Une bibliothèque écrite dans le programme (table
de hachage, ordonnanceur, allocateur) n'est jamais une alternative.

```
algos/mandelbrot/
├── args.txt, expected.bin   arguments et sortie attendue de make check
├── single/                  tableau single : l'algorithme naïf de single/README.md,
│   ├── README.md            un programme par langage, sans astuce
│   ├── c/main.c             → label c-single
│   ├── rust/                → rust-single (crate Cargo)
│   └── tenor/ …             → tenor-single
├── multi/                   tableau multi : l'algorithme naïf multi-thread de multi/README.md
│   ├── README.md            (threads standard créés puis attendus, blocs contigus statiques)
│   ├── c/main.c             → label c
│   ├── rust/                → rust
│   └── tenor/ …             → tenor
└── bin/                     généré par make build (binaires, résultats)
```

Le `Makefile` et le programme Go de `bench/` les compilent toutes avec les mêmes options d'optimisation (voir « Options de compilation »), vérifient
leur sortie et les mesurent avec hyperfine. `make report` rassemble les résultats dans une page HTML autonome.

## Démarrage rapide

```sh
make -j8 build              # compile tout
make check ALGO=fasta       # vérifie la sortie de chaque programme
make bench ALGO=fasta       # mesure tous les programmes de fasta
make report                 # écrit report.html à partir des derniers résultats
```

Pour mesurer tous les algorithmes puis produire le rapport :

```sh
for a in $(make list); do make bench ALGO=$a; done
make report
```

## Prérequis

Il n'est pas nécessaire d'avoir tous les langages : un compilateur absent fait seulement ignorer
ses implémentations (`skip`), et un programme qui ne compile pas est signalé sans arrêter le
reste.

Chaque langage est à sa dernière version publiée. Son binaire officiel est téléchargé depuis le
site du projet, sans recompilation. Les versions, URL et empreintes sont épinglées dans
`toolchains.json`, et `shell.nix` construit l'environnement à partir de ce fichier
(`nix-shell shell.nix`, ou `nix-shell shell.nix --run "make ..."`) :

| Outil | Rôle | Version | Source officielle |
|---|---|---|---|
| `tenorc` | Tenor (`TENORC=/chemin/tenorc` pour en choisir un autre) | distribution 2026.12.23 | SDK local dans `/opt/tenor-sdk` (pas de téléchargement public) |
| `clang` avec OpenMP, `llvm-link` | C, et LLVM de Tenor (`--backend=llvm`) | 23.1.7 | binaire de la release GitHub `llvm/llvm-project` |
| `cargo` / `rustc` | Rust | 1.100.1 | static.rust-lang.org |
| `zig` | Zig | 0.17.1 | ziglang.org |
| `nim` | Nim | 2.4.4 | nim-lang.org |
| `go` | Go, et les outils `bench/` et `report/` (toutes les cibles du `Makefile`) | 1.27.5 | go.dev |
| `javac` / `java` | Java | OpenJDK 27.0.1.1 | jdk.java.net |
| `mvn` | dépendances Java | Maven 3.10.3 | archive.apache.org |
| `dotnet` | C# | .NET 11 (SDK 11.0.101) | builds.dotnet.microsoft.com |
| `hyperfine` | mesures (`make bench`) | 2.0.0 | release GitHub `sharkdp/hyperfine` |
| `libuv` | C et Zig de threadring et virtualthreads | 1.53.0 | nixpkgs |
| `taskset` (util-linux), `lscpu` | épinglage des threads (`BENCH_CPU`) | | système |

Versions relevées le 14 décembre 2026. Pour la version exacte d'une mesure, `make versions`
affiche celles de l'environnement. Le rapport montre celles de ses résultats (page Méthode,
« Versions utilisées »), que `make bench` relève à chaque mesure dans `results-*.toolchains`.

### Mettre à jour les toolchains

```sh
make toolchains           # dernière version de chaque toolchain à sa source officielle
make toolchains-update    # télécharge les nouvelles, vérifie leur somme officielle, les épingle
                          # dans toolchains.json et prépare l'environnement nix-shell
make toolchains-update ALL=1   # la même chose pour toutes, même à jour
```

C'est le programme Go `toolchains/` (comme `bench/` et `report/`). Hors de `nix-shell`, il faut
Go : `nix-shell shell.nix --run 'make toolchains'`. `update` refuse une archive dont la
somme de contrôle diffère de celle que publie le projet. Le SDK Tenor se met à jour à la main.
Après une mise à jour, il faut relancer le bench complet (`make bench-all`) : les temps changent
avec les compilateurs.

Bibliothèques C utilisées par certains programmes : `libomp`, `pcre2` (regexredux), `gmp`
(pidigits), `apr` (binarytrees, via `pkg-config`), `zstd`. Rust, Go et Java téléchargent leurs
dépendances (crates, modules Go, artefacts Maven) au premier build : il faut un accès réseau ou
des caches déjà remplis.

## Compiler

```sh
make build                  # tous les algorithmes
make -j8 build              # plusieurs algorithmes en parallèle
make build ALGO=fasta       # un seul
make list                   # liste des algorithmes
make clean                  # supprime les dossiers algos/*/bin/
```

Dans la suite, `ALGO` désigne `algos/<algorithme>`. Chaque programme compilé va dans
`ALGO/bin/LABEL`, avec `LABEL.run` (sa ligne de commande) et `LABEL.log` (la sortie du
compilateur, à lire en cas d'échec). Le label est le nom du langage : `tenor`, `c`, `rust`…
dans `multi/`, `tenor-single`, `c-single`… dans `single/`.

### Options de compilation

Tous les langages compilent au **même niveau d'optimisation**. On mesure les langages, pas le
réglage de leurs compilateurs. Chacun garde seulement son mode release standard, avec les mêmes
règles pour tous :

- **Niveau** : l'optimisation ordinaire d'une version de production. C'est `-O3` pour Tenor, C,
  Rust et Zig (par LLVM) et pour Nim (par GCC, son compilateur C par défaut). Go n'a pas de
  niveaux : son compilateur optimise toujours, mais moins qu'un `-O3` (pas de vectorisation
  automatique, inlining plus prudent). Java et C# optimisent à l'exécution (JIT).
- **Processeur** : la base x86-64 commune (x86-64-v1, sans AVX ni BMI). Pas de `native` : un
  langage dont le compilateur vise par défaut ce processeur (Zig) ou AVX2 (Tenor) est ramené à la
  base.
- **Rien d'autre** : pas de LTO, de `codegen-units`, de PGO explicite, de fast-math, de réglage du
  ramasse-miettes, ni d'option qui retire les vérifications que le langage garde en release
  (`-d:danger` en Nim, `ReleaseFast` en Zig). Les sections `[profile]` des `Cargo.toml` sont
  refusées à la compilation.
  Le « hardening » que les wrappers de Nix ajoutent à clang et GCC (stack protector,
  `_FORTIFY_SOURCE`…) est coupé dans `shell.nix` (`NIX_HARDENING_ENABLE=`) : il ne touchait que C,
  Nim et Tenor.
- **Seules restent** les options fonctionnelles : bibliothèques (`-lgmp`, `-luv`…), en-têtes,
  OpenMP et threads, et `InvariantGlobalization` en C# (sortie indépendante de la locale, comme
  `printf` en C).

| Langage | Options | Ce qu'elles donnent |
|---|---|---|
| Tenor | `--backend=llvm --opt-level=3 --target-cpu=x86-64` | tenorc est en `-O0` et vise x86-64-v3 par défaut : ramené au niveau commun |
| C | `clang -O3` (+ `-fopenmp -pthread`, bibliothèques) | les fichiers `build` ne donnent que les bibliothèques et en-têtes ; toute option d'optimisation y est remplacée par `-O3` |
| Rust | `cargo build --release` | profil release de Cargo : `opt-level=3`, cible x86-64 |
| Zig | `-O ReleaseSafe -mcpu=baseline` | `-O3` comme `ReleaseFast`, mais avec les vérifications (bornes, débordements), comme Rust, Nim, Go, Java et C# |
| Nim | `-d:release --threads:on` | GCC en `-O3`, vérifications gardées |
| Go | `go build` | pas de niveaux : optimisations toujours actives, sans vectorisation automatique ; `GOAMD64=v1` par défaut |
| Java | `javac`, `java` sans option | JIT C2 par défaut |
| C# | `dotnet build -c Release` | JIT par niveaux, avec le PGO dynamique activé par défaut |

Exception inévitable : les JIT de Java et de C# compilent à l'exécution pour le processeur de la
machine, avec ses instructions (AVX2…). C'est leur fonctionnement par défaut, pas une option.
Les langages compilés à l'avance (AOT) restent sur la base x86-64. C n'a pas de vérification des
bornes à retirer, et Rust ne contrôle pas les débordements en release : ce sont les choix par
défaut de ces langages.

Les cibles du `Makefile` appellent le programme Go de `bench/`, compilé une fois dans
`bench/bin/bench` (`bench/bin/bench` sans argument affiche son aide) :

| Paquet | Rôle |
|---|---|
| `bench/main.go`, `config.go` | commande (`build`, `check`, `check-quick`, `check-size`, `bench`, `verify`, `versions`, `calibrate`, `foreign`, `list`) et variables d'environnement |
| `bench/check.go`, `measure.go`, `calibrate.go`, `foreign.go` | vérification des sorties, mesure avec hyperfine, calibrage des tailles, profils `perf` |
| `bench/internal/build` | compilation de chaque langage |
| `bench/internal/suite` | algorithmes, programmes, labels, `bench-sizes.txt` |
| `bench/internal/proc` | lancement des programmes (limite de temps, épinglage des CPU) |
| `bench/internal/foreign` | part du temps CPU dans les bibliothèques d'autres langages |

`make test-bench` lance `go vet` et `go test` de `bench/` : vérification des sorties, mesure (avec
un faux hyperfine), calibrage et compilation, sur un dépôt temporaire.

## Vérifier les sorties

```sh
make check ALGO=fasta
```

Lance chaque programme avec `args.txt` (et `input.txt` sur l'entrée standard s'il existe) et
compare sa sortie à `expected.txt` (ou `expected.bin`) octet par octet. Une sélection vide (`LANGS`/`FILTER`) est une erreur.

Puis `check` vérifie aussi chaque programme **à la taille de mesure de chaque tableau**
(`make verify [ALGO=fasta]` fait seulement cette partie) : ✓ même sortie que la référence, ✗ échec
(code de sortie d'erreur ou sortie différente), - plus lent que `MAX_TIME` (10 s, pas un échec).
Il lance chaque programme une fois sur la taille de chaque tableau (`bench-sizes.txt`) et compare le
SHA-256 de sa sortie à la référence de `ALGO/expected-sha256.txt` (une ligne par taille). Quand une
taille n'a pas encore de référence, celle sur laquelle s'accordent le plus de programmes (au moins
deux, sans égalité) est enregistrée ; si les programmes ne s'accordent pas, il faut l'écrire à la
main. `make bench` fait le même contrôle pendant l'essai qui précède Hyperfine, sans exécution en
plus : un programme en échec ou trop lent n’est pas mesuré ni imputé dans le score, et le SHA-256 vérifié est
enregistré avec les résultats (« sortie vérifiée » dans le rapport). Sans référence, les programmes peuvent être mesurés sans empreinte ; une empreinte seule ne prouve pas le calcul interne. `BENCH_EXPECTED` remplace la
référence par un fichier de sortie complet, et `make check-size ALGO=x SIZE=y EXPECTED=fichier` compare à
un oracle indépendant.

## Mesurer

```sh
make bench ALGO=fasta
make bench-native ALGO=fasta                 # seulement tenor, c, rust, zig, nim
make bench ALGO=fasta LANGS='tenor rust'     # seulement ces langages
make bench ALGO=fasta FILTER='^(tenor|rust-7)$'
make bench ALGO=fasta ARGS=10000000          # autre taille
make bench ALGO=fasta HYPERFINE_OPTS='--runs 20'
```

**Seul ce qui a changé est refait.** Un programme n'est recompilé que si ses fichiers, la
version de sa toolchain ou les règles de compilation de `bench/` ont changé (empreinte dans
`ALGO/bin/LABEL.fp`). Un tableau n'est remesuré que si l'un de ses programmes, sa taille, sa
sortie de référence ou les réglages de la mesure (`BENCH_CPU`, `MAX_TIME`, options d'hyperfine,
`SMOKE`…) ont changé (empreinte dans `results-*.fp`) : toute la ligne est alors remesurée, pour que
ses programmes restent comparables entre eux. `make foreign` ne reprofile de même que les
programmes changés (`foreign-fp.json`). `FORCE=1` refait tout. Dans `make bench-all`, la
vérification des sorties se limite à `args.txt` (`bench check-quick`) : la mesure vérifie déjà
chaque sortie aux tailles du bench, pendant l'essai.

Pour le bench le plus rapide possible, `make bench-all SMOKE=1` : hyperfine lance chaque programme
une seule fois, sans échauffement. Tout le reste est identique (vérification des sorties,
`foreign`, mêmes fichiers de résultats, `report.html`). Les temps donnent une tendance des
rapidités et permettent de vérifier le rapport, mais une seule exécution est plus bruitée que les
5 d'un bench normal.

Chaque algorithme est mesuré en **deux tableaux** :

- **multi** : les programmes de `multi/`, multi-thread, qui suivent tous le même algorithme
  naïf (décrit dans `multi/README.md`) ;
- **single** : les programmes de `single/`, mono-thread, qui suivent tous le même algorithme
  naïf (décrit dans `single/README.md`), à une taille plus petite pour qu'ils restent sous `MAX_TIME`.

Les tailles sont dans `bench-sizes.txt` (`algo | taille multi | taille single | tableau`).
`-` veut dire pas de tableau single, `none` aucun argument. `all` dans la dernière colonne fait
un seul tableau pour tous les programmes (algorithmes mono-thread par nature ou de
concurrence) ; sinon elle est vide.

Avant les mesures, chaque programme est lancé une fois (l'essai) : ceux qui échouent, dont la
sortie diffère de la référence ou qui dépassent `MAX_TIME` (10 s par défaut) sont écartés du
tableau et listés comme « left out ». Ensuite, hyperfine fait les mesures (5 par défaut,
`HYPERFINE_OPTS` pour changer), sortie vers `/dev/null`, après une exécution d'échauffement.
Une sélection vide ou sans essai admissible renvoie le code 2. Un contrôle de sortie ou un export Hyperfine en échec ne remplace pas les fichiers archivés du tableau.
Ce protocole mesure de **nouveaux processus de bout en bout**, démarrage et sortie inclus,
avec un essai préalable qui peut déjà réchauffer les caches système. Un échauffement de
Hyperfine ne conserve ni le JIT ni les données en mémoire d'un processus qui vient de
s'arrêter. Même `--warmup 0` ne rend pas les caches système froids. Un vrai essai à froid
(caches et état initial explicitement contrôlés) ou un débit en régime établi (plusieurs
opérations dans un même processus, après stabilisation) constituent des mesures séparées ;
ne pas les fusionner avec ces résultats.

Les tailles `multi` et `single` sélectionnent aussi des familles de variantes différentes :
ce n'est pas une courbe de montée en charge. Pour tester l'effet de la taille, remesurer les
**mêmes variantes** à plusieurs tailles, avec la même affinité et les mêmes entrées à taille
égale, un oracle par taille et des fichiers de résultats distincts. Pour les comparaisons
rapprochées, répéter des blocs en alternant l'ordre, conserver les échantillons bruts et
indiquer affinité, versions, options, état de départ et exclusions. Le temps CPU n'est pas
le temps écoulé ; le RSS rapporté ne doit pas être interprété comme le pic agrégé d'un arbre
de processus.

Les résultats vont dans `ALGO/bin/results-multi-cpu8.{md,json}` et
`results-single-cpu8.{md,json}` (`results-cpu8.*` pour un tableau unique).

Variables utiles :

| Variable | Effet |
|---|---|
| `ARGS` | taille du tableau multi (knucleotide, regexredux, revcomp : taille de l'entrée fasta) |
| `ARGS_SINGLE` | taille du tableau single |
| `TABLE=multi` ou `single` | un seul des deux tableaux |
| `MAX_TIME` | limite en secondes du lancement d'essai (10 par défaut) |
| `LANGS`, `FILTER` | langages, ou expression régulière sur les labels |
| `HYPERFINE_OPTS` | options passées à hyperfine |
| `JAVA_OPTS` | options de la JVM |

### Nombre de threads : `BENCH_CPU`

Par défaut, `make bench` demande un budget de 8 CPU ; cela ne prouve pas que huit workers
travaillent. Sous Linux, avec épinglage actif et `taskset` disponible, la sélection reste dans
le masque d’affinité autorisé du processus. Elle préfère un CPU logique par cœur puis utilise
les frères SMT si nécessaire. Si le budget ne tient pas dans le masque, le lanceur s’arrête
avant la mesure (code 2). Les programmes lisent `BENCH_CPU` à la place du nombre de
processeurs, et les runtimes reçoivent la même valeur (`OMP_NUM_THREADS`, `RAYON_NUM_THREADS`,
`GOMAXPROCS`, `TOKIO_WORKER_THREADS`, `DOTNET_PROCESSOR_COUNT`, `-XX:ActiveProcessorCount`).

```sh
make bench ALGO=fasta BENCH_CPU=4    # 4 threads sur 4 cœurs, résultats dans *-cpu4.*
make bench ALGO=fasta BENCH_CPU=     # pas de limite : tous les processeurs
make bench ALGO=fasta BENCH_PIN=0    # 8 threads, sans épinglage
```

### Piles des threads virtuels Tenor : `TENOR_VT_STACK_RESERVE`

`make bench` lance les programmes avec `TENOR_VT_STACK_RESERVE=512K` (le minimum accepté par le
runtime, au lieu de 1M par défaut). C'est une réserve de pile, pas une mesure de la mémoire
résidente. Son effet sur le RSS et le temps dépend de la plateforme et de la charge ; comparer
les deux réglages séparément avant d'en tirer une conclusion. C'est un réglage du runtime,
comme `GOMAXPROCS` pour Go ; pour mesurer avec le défaut du runtime :

```sh
make bench ALGO=threadring TENOR_VT_STACK_RESERVE=1M
```

### Recalibrer les tailles

```sh
make calibrate              # tous les algorithmes
make calibrate ALGO=fasta   # un seul
```

Pour chaque tableau (multi et single) de chaque algorithme, essaie des tailles croissantes et
s'arrête à la première où le programme le plus rapide dure au moins 1 s (`CALIBRATE_MS`, en ms) ;
de cette taille et de la précédente, retient celle dont la durée est la plus proche de 1 s (en
rapport), pour qu'un palier grossier ne fasse pas dépasser la cible. Un programme qui échoue,
dépasse `MAX_TIME`, ou est plus de 3 fois plus lent que le plus rapide (+300 ms de démarrage) n'est plus
essayé aux tailles suivantes. Sans taille atteignant le seuil,
retient la dernière taille ayant au moins un essai réussi. Si un tableau non vide n'en a aucun,
la calibration échoue sans changer la ligne de cet algorithme dans `bench-sizes.txt`. La
calibration utilise toujours tous les processeurs, quel que soit `BENCH_CPU`. À refaire sur une
autre machine, ou après avoir ajouté un programme beaucoup plus rapide.

## Rapport

```sh
make report                 # résultats de BENCH_CPU=8 (le défaut)
make report BENCH_CPU=4     # résultats d'un bench lancé avec BENCH_CPU=4
```

Écrit `report.html` : une ligne par algorithme, une colonne par langage, chaque cellule montrant
le meilleur programme du langage, coloré selon son rang (1er, 2e, 3e, dernier). Le score d'un
langage est la moyenne géométrique, sur les benchmarks, de son temps divisé par le
meilleur temps du benchmark (×1 = toujours premier) : chaque benchmark pèse autant quelle que soit
sa durée. Les non-mesures ne sont pas imputées ; les scores partiels affichent leur couverture et ne sont comparables ni aux scores complets ni entre eux. La limite `MAX_TIME` déclarée concerne l'essai préalable, pas les mesures Hyperfine. La page permet
de passer du tableau multi au tableau single, et du temps réel au temps CPU ou à la mémoire ;
cliquer une ligne affiche tous ses programmes. Le fichier est autonome (CSS, script et données
intégrés, aucune ressource externe) : il peut être envoyé ou ouvert hors ligne. Il est produit
par le programme Go de `report/` (`go -C report run . BENCH_CPU`), qui intègre le modèle
`report/template.html`, à partir des fichiers que `bench/` écrit dans `ALGO/bin/`.

| Paquet | Rôle |
|---|---|
| `report/main.go` | commande : `report [CPU [OUT]]`, `report libs` ; ses tests ouvrent la page dans Chrome |
| `report/internal/page` | résultats, sources, historique des tags, résumé des commandes, page |
| `report/internal/libs` | notes des bibliothèques hors bibliothèque standard |

`make test-report` lance `go vet` et `go test`. Les tests de la page (classement d'une ligne par
`rank()`, navigation dans `report.html`) l'ouvrent dans Chrome ou Chromium sans fenêtre, piloté
par chromedp : le navigateur installé est trouvé seul (`REPORT_BROWSER=/chemin/vers/chromium` pour
en choisir un), et ces tests sont sautés s'il n'y en a pas. Le numéro de version affiché est la constante `Version` de
`report/internal/page/page.go`.

**Notes.** Un programme qui utilise une bibliothèque hors de la bibliothèque standard de son
langage porte un « † », avec la note en infobulle et son nom dans le détail de la ligne. La note
est déduite des fichiers qui le compilent (`report/internal/libs`) : le fichier `build` de C, `libs` de
Zig, `Cargo.toml` de Rust, `maven` de Java, les `#cgo` de Go, `DllImport` de C#, `passL` et
`importc` de Nim, un en-tête copié à côté du programme, la regex de la libc. Une bibliothèque
inconnue fait échouer `make report` : on l'ajoute à la table `Libs` de `report/internal/libs/libs.go`, avec ce
qui manque à la bibliothèque standard. `make test-report` le vérifie sur tous les programmes.
`make libs` (`go -C report run . libs`) liste les programmes qui en utilisent, par algorithme,
tableau et programme, avec leurs bibliothèques ; une bibliothèque entre parenthèses accompagne une
autre et n'a pas de note à elle (`num-traits` avec `num-bigint`).

**Programmes hors classement.** `report-exclude.txt`, au même format (`algo label: raison`), retire
un programme du classement de sa ligne : il ne peut plus être la cellule de son langage, mais reste
dans le détail de la ligne, marqué « hors classement » avec la raison en infobulle. Y sont les
programmes dont le SIMD est écrit pour une seule famille de processeurs
(intrinsèques ou assembleur x86, sans repli pour les autres) : ils ne tournent pas sur macOS,
Windows et Linux sur au moins trois processeurs courants (x86-64, ARM64, RISC-V…). Les vecteurs du
langage (`@Vector` de Zig, `vector<>` de Tenor, `std::simd`) et la vectorisation par le compilateur
sont portables et restent classés.

**Part des bibliothèques d'autres langages.** `make foreign` (`bench foreign`, paquet
`bench/internal/foreign`) profile chaque programme avec `perf`, aux tailles, threads et épinglage du bench, et
écrit dans `ALGO/bin/foreign.json` la part de son temps CPU (tous threads et processus fils) passée
dans des bibliothèques écrites dans un autre langage : bibliothèques dynamiques (libc, libgmp,
libzstd…) ou liées en statique (reconnues à leurs symboles, ou à leurs messages dans un binaire
sans symboles). Le runtime du langage (JVM et code JIT, CLR, runtime Go)
compte comme le langage ; le noyau et les lanceurs du harnais ne comptent ni pour l'un ni pour
l'autre ; les bibliothèques C ne sont pas étrangères à un programme C, et l'allocateur de la libc
(`malloc`, `free`… et leurs fonctions internes) ne l'est à aucun programme : c'est la gestion
mémoire par défaut de la plupart des langages (C, `Box` en Rust, `c_allocator` en Zig…). Le rapport montre cette part
dans le détail de chaque ligne (colonne « Libs ext. », répartition en infobulle) et met hors
classement tout programme au-delà de 50 %. `perf` est nécessaire (`perf_event_paranoid` ≤ 2).

**Options et code source.** Survoler le nom d'un langage affiche ses options de compilation
(celles de la plupart de ses programmes, puis celles de certains seulement) et l'environnement
d'exécution donné par `make bench` (`BENCH_CPU`, `OMP_NUM_THREADS`, `GOMAXPROCS`,
`TENOR_VT_STACK_RESERVE`, épinglage…). Elles viennent des fichiers `bin/LABEL.cmd` (commande de
compilation, écrite par `make build`) et `bin/results*.env` (écrit par `make bench`). Dans le
détail d'une ligne, chaque programme a un bouton « Code » vers sa source
sur le dépôt distant `origin` : au commit (ou à la branche) courant pour les derniers résultats,
au tag choisi pour une ancienne version.

**Versions précédentes.** `make report` lit aussi, pour chaque tag git de la forme `x.y` (ou
`vx.y`), le `report.html` tel qu'il était commité à ce tag, et intègre ses données dans la
page : le sélecteur de version, en haut, permet alors de passer des derniers résultats au
rapport de n'importe lequel de ces tags (le plus récent en premier). Le fichier reste autonome. Pour figer une version :

```sh
make report
git add report.html && git commit -m "Rapport 1.1"
git tag v1.1                  # x.y : nouveaux résultats, proposés dans le sélecteur
```

Les tags `x.y.z` (par exemple `v1.1.1`) marquent des changements du rapport lui-même, pas des
algorithmes : ils ne sont pas proposés dans le sélecteur.

Pour un tag dont le rapport ne contient pas encore les options de compilation (`v1.0`), `make
report` les reconstitue à partir du code du tag : il rejoue son `bench.sh` (le script qui précédait
`bench/`) sur une copie de ses
fichiers, en notant chaque commande de compilation au lieu de l'exécuter, avec les variables de
son `Makefile`.

Les tags dont le commit ne contient pas de `report.html` sont ignorés ; sans tag, le sélecteur
n'apparaît pas.

## Ajouter une implémentation

Il suffit de créer le dossier du programme, `make build ALGO=x` le prend en compte. Le premier
mot du nom donne le langage, le reste la variante :

- **dans `algos/x/multi/`** : un dossier par langage (`c/`, `rust/`, …) → label = nom du
  langage. Le programme doit suivre exactement l'algorithme de `algos/x/multi/README.md` ;
- **dans `algos/x/single/`** : un dossier par langage (`c/`, `rust/`, …) → label `langage-single`.
  Le programme doit suivre exactement l'algorithme de `algos/x/single/README.md`.

Le dossier contient le programme : les fichiers `.tenor` pour Tenor, un crate Cargo pour Rust,
un seul fichier source pour les autres langages (`main.c`, `main.zig`, `main.nim`, `main.go`,
`Program.cs`, `NomDeClasse.java`). Il peut contenir en plus : `build` (commande C, sans option
d'optimisation : `-O3` est ajouté), `libs` (Zig), `nimflags`, `require` (Go), `packages` (C#), `maven` (Java).

Un programme multi-thread doit lire `BENCH_CPU` pour son nombre de threads. Les algorithmes
marqués `all` dans `bench-sizes.txt` n'ont qu'un tableau, qui contient tout `multi/`. Pensez ensuite à `make check ALGO=x`.
