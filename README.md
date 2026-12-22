# Benchmarks des exemples

Les algorithmes sont rangés dans `algos/`. Chaque dossier d'algorithme (`algos/fasta/`,
`algos/nbody/`, …) contient un programme par langage (Tenor, C, Rust, Zig, Nim, Go, Java et
C#) et par tableau. Tous les programmes d'un tableau suivent le même algorithme, spécifié dans
`SPEC.md`.

## Spécification

Le modèle du benchmark (les cinq tableaux, les règles du langage pur et de l'écosystème, la
compilation, la vérification, la mesure, le classement) et la spécification de chaque algorithme
et de chaque tableau sont dans [`SPEC.md`](SPEC.md), qui fait foi. Ce README n'est que le mode
d'emploi des commandes.

| | single (1 thread) | multi (threads) | opt |
|---|---|---|---|
| **Langage pur** | `single/` → `LANG-single` | `multi/` → `LANG` | `opt/` → `LANG-opt` |
| **Écosystème** | `eco-single/` → `LANG-eco-single` | `eco-multi/` → `LANG-eco` | — |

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
| `hyperfine` | mesures à la main ; `make bench` ne l'utilise plus (SPEC §9.1) | 2.0.0 | release GitHub `sharkdp/hyperfine` |
| GMP, libzstd, json-glib, Jansson, json-c, uthash | bibliothèques des programmes C de l'écosystème (§6.4 de `SPEC.md`) | celle de nixpkgs (`make versions`) | nixpkgs |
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
| `bench/check.go`, `measure.go`, `calibrate.go`, `foreign.go` | vérification des sorties, mesure en manches (`rounds.go`), description de la machine (`machine.go`), calibrage des tailles, profils `perf` |
| `bench/internal/build` | compilation de chaque langage |
| `bench/internal/suite` | algorithmes, programmes, labels, `bench-sizes.txt` |
| `bench/internal/proc` | lancement des programmes (limite de temps, épinglage des CPU) |
| `bench/internal/foreign` | part du temps CPU dans les bibliothèques d'autres langages |

`make test-bench` lance `go vet` et `go test` de `bench/` : vérification des sorties, mesure (avec
manches, ordre, remplissage, sortie fausse en cours de mesure, contrôle à n/2), calibrage et compilation, sur un dépôt temporaire.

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
main. `make bench` fait le même contrôle pendant l'essai qui précède les manches, sans exécution en
plus : un programme en échec ou trop lent n’est pas mesuré : il est affiché « Échec » ou « > 10 s » dans le rapport, compte pour `MAX_TIME` dans le score et met son langage dernier de la ligne, et le SHA-256 vérifié est
enregistré avec les résultats (« sortie vérifiée » dans le rapport). `BENCH_EXPECTED` remplace la
référence par un fichier de sortie complet, et `make check-size ALGO=x SIZE=y EXPECTED=fichier` compare à
un oracle indépendant.

## Mesurer

```sh
make bench ALGO=fasta
make bench-native ALGO=fasta                 # seulement tenor, c, rust, zig, nim
make bench ALGO=fasta LANGS='tenor rust'     # seulement ces langages
make bench ALGO=fasta FILTER='^(tenor|rust-7)$'
make bench ALGO=fasta ARGS=10000000          # autre taille
make bench ALGO=fasta BENCH_RUNS=50         # plus de manches (6 au moins)
```

**Seul ce qui a changé est recompilé.** Un programme n'est recompilé que si ses fichiers, la
version de sa toolchain ou les règles de compilation de `bench/` ont changé (empreinte dans
`ALGO/bin/LABEL.fp`). La mesure, elle, est toujours refaite : `make bench ALGO=x` efface d'abord les
résultats de x (avec `TABLE=`, ceux de ce tableau seulement) et `make bench-all` tout `results/`,
pour qu'aucun ancien résultat, d'un programme ou d'un tableau supprimé, ne reste dans le rapport.
`make foreign` ne reprofile que les programmes changés (`foreign-fp.json` : binaire, commande,
charge, réglages, règles de classification ; pas MAX_TIME, qui varie à chaque bench) ; ces profils
(`foreign.json`, `foreign-fp.json`) survivent à l'effacement des résultats par `make bench` et
`make bench-all`, et ceux des programmes retirés de `algos/` en sont ôtés. `FORCE=1` recompile et
reprofile tout. Dans `make bench-all`, la
vérification des sorties se limite à `args.txt` (`bench check-quick`) : la mesure vérifie déjà
chaque sortie aux tailles du bench, pendant l'essai.

Pour le bench le plus rapide possible, `make bench-all SMOKE=1` : une seule manche, chaque programme
lancé une fois, sans échauffement. Tout le reste est identique (vérification des sorties,
`foreign`, mêmes fichiers de résultats, `report.html`). Les temps donnent une tendance des
rapidités et permettent de vérifier le rapport, mais une seule exécution est plus bruitée que les
6 manches d'un bench normal.

Chaque algorithme est mesuré dans ceux des **cinq tableaux** (voir « Les cinq tableaux ») dont il
a des programmes, dans cet ordre :

- **multi** : les programmes de `multi/`, multi-thread, qui suivent tous le même algorithme
  naïf (décrit dans `SPEC.md`, annexe A) ;
- **single** : les programmes de `single/`, mono-thread, qui suivent tous le même algorithme
  naïf (décrit dans `SPEC.md`, annexe A), à une taille plus petite pour qu'ils restent sous `MAX_TIME` ;
- **opt** : les programmes de `opt/`, à la taille du multi (du single sans tableau multi) ;
- **eco-multi** : les programmes de `eco-multi/`, à la taille du multi ;
- **eco-single** : les programmes de `eco-single/`, à la taille du single.

Les tailles sont dans `bench-sizes.txt` (`algo | taille multi | taille single | tableau | taille opt`).
`-` veut dire pas de tableau, `none` aucun argument. `all` dans la colonne tableau fait
un seul tableau pour tous les programmes du langage pur (algorithmes mono-thread par nature ou de
concurrence), et de même un seul tableau eco-multi pour ceux de l'écosystème ; sinon elle est
vide. Les tableaux de l'écosystème n'ont pas de colonne : ils reprennent les tailles multi et
single.

Avant les mesures, chaque programme est lancé une fois (l'essai) : ceux qui échouent, dont la
sortie diffère de la référence ou qui dépassent `MAX_TIME` (10 s par défaut) sont écartés du
tableau et listés comme « left out ». threadring et virtualthreads sont aussi lancés à n/2, et
écartés si ce temps dépasse les trois quarts du temps à n (leur sortie se calcule sans le travail).
Ensuite viennent les manches (SPEC §9.1, `bench/rounds.go`) : une manche d'échauffement non comptée,
puis `BENCH_RUNS` manches (6 par défaut, et au moins 6 ; la SPEC en demande 10). Une manche lance une fois chaque programme
admis, dans un ordre tiré au hasard à chaque manche. Chaque exécution est un nouveau processus, sa
sortie écrite dans un fichier en tmpfs (`/dev/shm`) dont le SHA-256 est vérifié après coup, hors du
temps mesuré : une seule sortie fausse, un échec ou un dépassement de `MAX_TIME` écarte le programme
du tableau. L'environnement reçoit une variable `BENCH_PAD` de 0 à 4 096 octets, tirée à chaque
exécution, et l'ASLR reste active. Le temps réel, les temps utilisateur et système et le pic de RSS
(`ru_maxrss`) du programme sont relevés à chaque exécution. Le programme est lancé par un lanceur en Zig
(`bench/internal/proc/launcher/launch.zig`, compilé par zig dans `bench/bin/` au premier bench : statique, sans
libc, environ 3 Kio), qui le crée par un vrai `fork()` et rapporte son `wait4`. Lancé directement par Go (vfork),
son `ru_maxrss` serait le maximum de son pic et de celui du banc, environ 8 Mio : on ne peut pas le soustraire, et
la mémoire des petits programmes serait fausse. Le lanceur n'y laisse que ses propres pages, quelques Kio. La graine du tirage (`BENCH_SEED`
pour la fixer) et chaque exécution brute (manche, place dans la manche, remplissage) vont dans le
`.json` des résultats, au format d'un export hyperfine (schéma 2) ; la description de la machine
(§9.2) dans `.machine`.
Une sélection vide ou sans essai admissible renvoie le code 2. Une mesure en échec ne remplace pas les fichiers archivés du tableau.
Ce protocole mesure de **nouveaux processus de bout en bout**, démarrage et sortie inclus,
avec un essai préalable qui peut déjà réchauffer les caches système. La manche d'échauffement
ne conserve ni le JIT ni les données en mémoire d'un processus qui vient de
s'arrêter. Même `SMOKE=1` (sans échauffement) ne rend pas les caches système froids. Un vrai essai à froid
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

Les résultats vont dans `results/ALGO/results-TABLE-cpuN.{md,json}`, TABLE valant `multi`, `single`,
`opt`, `eco-multi` ou `eco-single` (`results-cpuN.*` pour le tableau unique `all`). Ce dossier est
commité avec le code : il garde les derniers résultats, ceux que montre le rapport. Les compilations
restent dans `ALGO/bin/`, non commité, que `make clean` vide sans toucher à `results/`.

Variables utiles :

| Variable | Effet |
|---|---|
| `ARGS` | taille des tableaux multi et eco-multi (knucleotide, regexredux, revcomp : taille de l'entrée fasta) |
| `ARGS_SINGLE` | taille des tableaux single et eco-single |
| `ARGS_OPT` | taille du tableau opt |
| `TABLE=multi`, `single`, `opt`, `eco-multi` ou `eco-single` | un seul des cinq tableaux |
| `MAX_TIME` | limite en secondes du lancement d'essai (10 par défaut) |
| `LANGS`, `FILTER` | langages, ou expression régulière sur les labels |
| `BENCH_RUNS` | nombre de manches (6 par défaut, au moins 6) |
| `BENCH_SEED` | graine du tirage de l'ordre et du remplissage de l'environnement (par défaut, une nouvelle, archivée) |
| `JAVA_OPTS` | options de la JVM |

**Démarrage (SPEC §9.3).** `algos/startup/` contient, dans chaque langage, un programme qui ne fait
rien et sort, en deux copies : `multi/` (mesuré sur `BENCH_CPU` cœurs) et `single/` (sur un seul). Il
est compilé, vérifié et mesuré comme les autres par `make bench-all`, mais sans `MAX_TIME` relatif à Rust
(la JVM démarre en quelques dizaines de millisecondes, Rust en une), sans calibration ni profil `perf`.
Le rapport ne le classe pas : il l'affiche sous chaque tableau en repère, la part fixe de chaque
temps (runtime, chargement, JIT, sortie), dans la mesure affichée. Les tableaux opt et eco-multi
reprennent le programme de `multi/`, eco-single celui de `single/`.

### Nombre de threads : `BENCH_CPU`

Par défaut, `make bench` demande un budget de 3 CPU (SPEC §7) ; cela ne prouve pas que trois workers
travaillent. Sous Linux, avec épinglage actif et `taskset` disponible, la sélection reste dans
le masque d’affinité autorisé du processus. Elle préfère un CPU logique par cœur puis utilise
les frères SMT si nécessaire. Si le budget ne tient pas dans le masque, le lanceur s’arrête
avant la mesure (code 2). Les programmes lisent `BENCH_CPU` à la place du nombre de
processeurs, et les runtimes reçoivent la même valeur (`OMP_NUM_THREADS`, `RAYON_NUM_THREADS`,
`GOMAXPROCS`, `TOKIO_WORKER_THREADS`, `DOTNET_PROCESSOR_COUNT`, `-XX:ActiveProcessorCount`).

```sh
make bench ALGO=fasta BENCH_CPU=4    # 4 threads sur 4 cœurs, résultats dans *-cpu4.*
make bench ALGO=fasta BENCH_CPU=     # pas de limite : tous les processeurs
make bench ALGO=fasta BENCH_PIN=0    # 3 threads, sans épinglage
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

Les tableaux opt, eco-multi et eco-single ne sont pas calibrés : ils reprennent les tailles multi
et single. Seule exception, un algorithme sans programme multi ou single (regexredux, zstd) calibre
cette taille sur son tableau eco-multi ou eco-single.

## Rapport

```sh
make report                 # résultats de BENCH_CPU=3 (le défaut)
make report BENCH_CPU=4     # résultats d'un bench lancé avec BENCH_CPU=4
```

Écrit `report.html` : une ligne par algorithme, une colonne par langage, chaque cellule montrant
la médiane du programme du langage (en écosystème, la moyenne géométrique de ses bibliothèques, détaillée au survol),
colorée selon son rang au temps réel (1er, 2e, 3e, dernier ; « ex aequo », précisé au survol : écart sous 3 % ou intervalle
de confiance du rapport contenant 1). Le temps CPU et la mémoire sont publiés sans classement. Le
score d'un langage est la moyenne géométrique, sur les benchmarks, de son temps divisé par celui
du programme Rust du tableau (×1 = la référence), avec son intervalle de confiance à 95 % par
bootstrap des manches (SPEC §10) : chaque benchmark pèse autant quelle que soit sa durée. Un programme écarté (plus de `MAX_TIME`, enregistré avec les résultats) compte pour `MAX_TIME`, le score est alors un minimum (≥). La page présente
deux catégories, **langage pur** (tableaux multi, single et opt) et **écosystème** (eco-multi et
eco-single) ; chaque tableau a son propre classement et son propre score, et un programme d'une
catégorie ne compte jamais dans le score de l'autre. Elle permet de passer d'une catégorie et
d'un tableau à l'autre, et du temps réel au temps CPU ou à la mémoire ;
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

**Contrôle du tableau opt (SPEC §5.4, « Jamais plus lent »).** Le tableau opt mesure aussi, comme
témoins, les programmes single et multi de chaque langage qui a un programme opt (même si `FILTER` ne
garde que les opt), dans les mêmes manches et à la taille opt. Pour chaque programme opt, `bench` prend le
témoin le plus rapide de son langage et calcule le rapport des médianes, avec son intervalle de
confiance à 95 % par bootstrap (manches tirées avec remise, appariées). Le programme est conforme si le
rapport est au plus 0,97 et l'intervalle entièrement sous 1. Le verdict est dans
`results-opt-*.md` (tableau « Contrôle ») et `results-opt-*.json` (`metadata.opt_check`). Exception :
`opt-copies.txt` (`algo label: raison`) liste les programmes opt qui recopient leur single ou multi parce
qu'aucune famille ne gagne 3 % (`JOURNAL.md`). Le rapport montre les témoins dans le détail de la ligne,
marqués « témoin, non classé », et met hors classement un programme opt non conforme, avec la raison.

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
écrit dans `results/ALGO/foreign.json` la part de son temps CPU (tous threads et processus fils) passée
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
compilation, écrite par `make build`) et `results/ALGO/results*.env` (écrit par `make bench`). Dans le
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
  langage. Le programme doit suivre exactement l'algorithme de sa section dans `SPEC.md` (annexe A) ;
- **dans `algos/x/single/`** : un dossier par langage (`c/`, `rust/`, …) → label `langage-single`.
  Le programme doit suivre exactement l'algorithme de sa section dans `SPEC.md` (annexe A).

Le dossier contient le programme : les fichiers `.tenor` pour Tenor, un crate Cargo pour Rust,
un seul fichier source pour les autres langages (`main.c`, `main.zig`, `main.nim`, `main.go`,
`Program.cs`, `NomDeClasse.java`). Il peut contenir en plus : `build` (commande C, sans option
d'optimisation : `-O3` est ajouté), `libs` (Zig), `nimflags`, `require` (Go), `packages` (C#), `maven` (Java).

Un programme multi-thread doit lire `BENCH_CPU` pour son nombre de threads. Les algorithmes
marqués `all` dans `bench-sizes.txt` n'ont qu'un tableau, qui contient tout `multi/`. Pensez ensuite à `make check ALGO=x`.

**Remplacer un programme en place (SPEC §10, point 2).** Un programme proposé pour remplacer celui de
son langage est mis à côté, avec une variante (`algos/x/multi/rust-2/`, label `rust-2`), puis départagé
par `make duel ALGO=x HELD=rust CANDIDATE=rust-2`. Les deux programmes, seuls, sont mesurés sur une série de
manches à part, avec le protocole du §9.1 et à la taille de leur tableau. Le candidat ne gagne que s'il est
plus rapide d'au moins 3 %, avec un intervalle de confiance à 95 % du rapport entièrement sous 1 ; sinon,
égalité ou défaite, le programme en place reste. Le verdict s'affiche et va dans
`algos/x/bin/duel-HELD-CANDIDATE.md`. Le gagnant prend la place du programme en place, le perdant est
retiré, puis `make bench ALGO=x TABLE=…` remesure le tableau : choisir et publier sur les mêmes manches
avantagerait le programme qui a eu de la chance.
