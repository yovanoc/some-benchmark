# Spécification du modèle de benchmark

Ce document définit ce que le benchmark mesure, comment, et selon quelles règles. Il fait foi
pour écrire un programme, ajouter un algorithme ou lire un résultat. Le mode d'emploi des
commandes est dans `README.md` ; l'historique des mesures et des optimisations dans `JOURNAL.md`. Les
algorithmes, structures et bibliothèques imposés sont dans l'annexe A de ce document.

« Doit » marque une règle obligatoire : un programme qui ne la respecte pas n'est pas conforme et
n'a pas sa place dans son tableau.

## 1. Objet

Le benchmark compare des **langages** (Tenor, C, Rust, Zig, Nim, Go, Java, C#) sur des
**algorithmes** courts et déterministes. Il ne résume pas un langage par un chiffre unique : chaque algorithme
sollicite surtout un aspect (calcul flottant, allocation, table de hachage, parsing, grands
entiers, threads…), et le résultat se lit algorithme par algorithme, pour voir où chaque langage
est fort et où il est faible. Le score du §10 résume un tableau, pas un langage.

Il répond à deux questions distinctes, qui ne se mélangent jamais :

| Catégorie | Question |
|---|---|
| **Langage pur** | À code égal, quel compilateur et quel runtime vont le plus vite ? |
| **Écosystème** | Que donne le langage avec les bibliothèques que ses développeurs utilisent vraiment ? |

## 2. Vocabulaire

| Terme | Définition |
|---|---|
| Algorithme | Un dossier `algos/ALGO/` : un travail défini, ses arguments (`args.txt`), son entrée éventuelle (`input.txt`) et sa sortie attendue (`expected.txt` ou `expected.bin`). |
| Tableau | Un ensemble de programmes d'un même algorithme qui suivent tous le même algorithme décrit dans sa section de l'annexe A, et se comparent entre eux. |
| Programme | Une implémentation d'un tableau dans un langage : `ALGO/TABLEAU/LANG/`, ou `ALGO/TABLEAU/LANG/BIB/` pour chacune des bibliothèques d'une case qui en garde plusieurs (§6.2). |
| Label | Le nom d'un programme dans les résultats. Son premier mot est le langage. |
| Taille | L'argument donné au programme pour la mesure, fixé par tableau dans `bench-sizes.txt`. |
| Référence | La sortie attendue : `expected.txt` pour `args.txt`, et une empreinte SHA-256 par taille de mesure dans `expected-sha256.txt`. |
| Programme de référence | Le programme Rust du tableau (dossier `rust/`). Si Rust en est absent, le programme Rust `single` du même algorithme, lancé à la taille du tableau dans ses manches (§9.1), hors classement ; s'il n'y en a pas non plus (threadring et virtualthreads en langage pur), le tableau n'a pas de référence. Sa sortie fait foi faute d'oracle (§8), et son temps sert d'unité aux ratios du §10. |
| Cœur | La partie du travail que l'algorithme mesure (table de hachage, parseur, arithmétique…). |
| Plomberie | Tout le reste : entrées-sorties, allocation, conversions, threads. |

## 3. Les cinq tableaux

Les catégories croisent un second axe, le nombre de cœurs :

| | single (1 thread) | multi (threads) | opt |
|---|---|---|---|
| **Langage pur** | `single/` → `LANG-single` | `multi/` → `LANG` | `opt/` → `LANG-opt` |
| **Écosystème** | `eco-single/` → `LANG-eco-single` | `eco-multi/` → `LANG-eco` | — |

Les programmes d'un tableau sont les dossiers de son répertoire (`ALGO/TABLE/LANG/`), avec le
label ci-dessus. Une case à plusieurs bibliothèques (§6.2) n'a pas de programme dans `LANG/`,
mais un sous-dossier par bibliothèque, `LANG/BIB/`, qui est un programme ; `BIB` est le nom de
la bibliothèque au §6.4, en minuscules, que le label reprend (`java/jackson/`, label
`java-jackson-eco-single`). Il n'y a pas d'autre registre : la conformité d'un programme se lit dans
`make check` et dans `reviews.txt` (§8).

Un algorithme n'a que les tableaux qui ont un sens pour lui :

| Algorithmes | Langage pur | Écosystème | Raison |
|---|---|---|---|
| binarytrees, fannkuchredux, fasta, mandelbrot, nbody, revcomp, spectralnorm | oui | non | Aucune bibliothèque ne fait le cœur : le résultat serait celui du langage pur. |
| knucleotide, bignums, pidigits, jsonparse, jsonserialize | oui, cœur écrit à la main | oui | Le cœur est petit et spécifiable, et une bibliothèque le fait couramment. |
| regexredux, zstd | non | oui | Moteur regex et codec trop gros pour être spécifiés et réécrits équitablement. |
| threadring, virtualthreads | oui, sans C, Rust ni Zig | oui | Le coût d'une tâche légère : celles du langage d'un côté, des bibliothèques de concurrence de l'autre. Hors score en langage pur, score propre en eco-multi (§10). |

Les cinq tableaux d'un algorithme partagent la même référence : tous les programmes d'un
algorithme doivent produire la même sortie à l'octet près.

## 4. Règles communes à tous les programmes

Un programme doit :

1. Suivre **exactement** l'algorithme de son tableau (annexe A) : mêmes opérations, même
   ordre quand il change le résultat (calcul flottant), même quantité de travail.
2. Produire une sortie identique à la référence, pour `args.txt` et pour chaque taille de mesure,
   et, pour un programme parallèle, pour toute valeur de `BENCH_CPU`.
3. Faire tout le travail à chaque exécution : pas de résultat précalculé, mis en cache, lu sur
   disque ou calculé une seule fois pour plusieurs répétitions.
4. Ne pas écrire de SIMD à la main en langage pur (intrinsèques, `@Vector`, `std::simd`,
   `Vector<T>`, `vector<N, T>` de Tenor) ; la vectorisation automatique du compilateur reste
   permise. En écosystème, le SIMD de la bibliothèque est permis s'il est portable : un SIMD écrit
   pour une seule famille de processeurs, sans repli, met le programme hors classement (§10).
5. Garder la configuration par défaut du langage : pas de réglage du ramasse-miettes ou du
   runtime (`GOGC`, options `-XX`, Server GC…), pas d'option de compilation propre (voir §7).
   Seule exception, la même pour tous : le nombre de processeurs, que le banc transmet aux
   runtimes (§9.2).
6. Ne s'écarter en aucun cas de ses voisins de tableau : même algorithme, même structure de
   données, même découpage du travail, même façon de distribuer les blocs. Aucune justification
   (absence d'une feature, plateforme, mesure) n'autorise un écart ; un programme qui ne peut pas
   suivre le tableau n'en fait pas partie. Son commentaire d'en-tête décrit son algorithme.
   Seuls varient d'un langage à l'autre ce que le tableau rend variable par définition : les
   features du langage énumérées au §5.4 en opt, la bibliothèque choisie par l'échelle du §6.2 en
   écosystème.
7. Calculer les réels en double IEEE 754, dans l'ordre et le groupement de l'annexe : ni
   fast-math, ni réassociation, ni contraction en multiplication-addition fusionnée (FMA). La base
   x86-64-v1 du §7 n'a pas de FMA ; ailleurs, `-ffp-contract=off` la retire en C et en Nim, et une
   conversion `float64(x*y)` explicite en Go. Écrire un réel en décimal arrondi au plus proche
   depuis sa valeur binaire exacte, une égalité allant au chiffre pair, comme `printf` de la
   glibc. `Formatter` de Java arrondit au demi supérieur le texte de `Double.toString`, un double
   arrondi qui diffère parfois : Java passe par
   `new BigDecimal(x).setScale(d, RoundingMode.HALF_EVEN)`.

Les tableaux multi et opt lisent le nombre de threads dans `BENCH_CPU` (à défaut, le nombre de
processeurs) et ne lancent pas plus de threads de calcul que cette valeur.

## 5. Langage pur

### 5.1 Cœur et plomberie

Le cœur doit être écrit dans le programme, avec l'algorithme **et la structure de données** que
la section du tableau (annexe A) impose, identiques dans tous les langages. La bibliothèque standard
n'est permise que pour la plomberie :

| Permis (plomberie) | Écrit à la main (cœur) |
|---|---|
| Entrées-sorties : lecture, écrivain tamponné standard avec sa taille par défaut | Table de hachage (knucleotide) |
| Allocation par défaut : `malloc`, `new`, `Box`, ramasse-miettes | Parseur et sérialiseur JSON, CRC-32 |
| Fonctions mathématiques de base (`sqrt`) | Arithmétique multiprécision |
| Chaînes et tableaux de base, conversion nombre ↔ texte, tri | |
| Threads standard et atomiques (multi et opt) | |
| Tâches légères du langage ou de son runtime (goroutines, threads virtuels de Java, `async` de C#, `VirtualThread` de Tenor) | |

Aucune bibliothèque tierce n'est permise. Un langage qui n'a pas de tâches légères dans son
langage ou son runtime (C, Zig, Rust, Nim) est absent des tableaux qui en mesurent le coût
(threadring, virtualthreads) : des threads du noyau y mesureraient le noyau, pas le langage.

**Une boucle d'événements n'est pas une tâche légère.** Une tâche légère est une tâche qu'un
ordonnanceur suspend et reprend, avec sa pile ou son état propre, et que le runtime peut répartir
sur ses threads porteurs. Une boucle d'événements (libevent, libev, libuv, `asyncdispatch` de Nim)
n'appelle que des rappels, l'un après l'autre, sur un seul thread : elle n'est admise ni en
threadring ni en virtualthreads, aux tableaux langage pur comme écosystème. Nim, dont la
bibliothèque standard n'a que `asyncdispatch` et `std/coro` (instable, à activer par
`-d:nimCoroutines`), est absent de ces deux algorithmes (décision du 2026-12-19, `JOURNAL.md`).

### 5.2 single

L'algorithme naïf, sur un seul thread, sans astuce : pas de pool, d'arène, de déroulage manuel,
de table précalculée, de clé glissante ni d'autre raccourci que la section du tableau (annexe A)
interdit.

### 5.3 multi

Le même algorithme, réparti sur les threads standard du langage, créés puis attendus, en blocs
contigus statiques, comme le décrit la section multi de l'algorithme (annexe A). Interdits : pools de threads, API
parallèles, découpage dynamique.

### 5.4 opt

**Question posée.** Le tableau opt ne demande plus « à travail et code égaux, quel compilateur va
le plus vite ? » mais « que donne chaque langage quand on utilise ce qu'il fournit lui-même pour
cet algorithme ? ». C'est la position du Benchmarks Game, limitée au langage pur.

**Principe.** opt garde **toutes les règles du langage pur** (§5.1) : le cœur est écrit à la main
avec la structure imposée, la bibliothèque standard (et ce que livre le compilateur) n'est
permise que pour la plomberie, et **aucune bibliothèque tierce** n'est admise, même dominante et
écrite dans le langage. Il y **ajoute seulement les features que le langage apporte**, listées
ci-dessous. Le parallélisme et la gestion de la mémoire sont de la plomberie : opt peut y utiliser
les outils standard (pools, arènes) que single et multi s'interdisent. Un langage dont la
bibliothèque standard n'a pas de pool ou d'arène (Rust) n'en a pas en opt ; rayon et `bumpalo`
restent dans l'écosystème. Le tableau a son propre classement ; les tableaux single et multi gardent leurs
règles.

**Même travail.** Un programme opt mesure le même algorithme que le single
(section single du même algorithme), avec la même structure de données du cœur et la même sortie octet par
octet, pour toute valeur de `BENCH_CPU`.

**Critère.** Une feature se juge par son effet, pas par sa syntaxe :

| Question | Si oui |
|---|---|
| Change-t-elle **le travail** : nombre d'opérations, algorithme, travail sorti de la mesure ? | Interdite **pour tous** (ou permise pour tous si elle est faisable partout) |
| Change-t-elle **l'exécution du même travail** : mémoire, dispatch, inlining, parallélisme, spécialisation ? | Permise : c'est une force du langage, et un langage qui ne l'a pas perd |

Seules les familles ci-dessous passent ce test. Une feature qui n'y figure pas est interdite ;
pour en ajouter une, elle doit d'abord le passer, et cette spécification est modifiée.

Retirer un contrôle dans le code (`get_unchecked` en Rust, `@setRuntimeSafety(false)` en Zig,
`{.push boundChecks: off.}` en Nim, pointeurs `unsafe` en C# ou en Go) n'en fait pas partie :
c'est moins d'opérations, donc un autre travail, et Java n'en a pas l'équivalent dans son API
standard. C'est interdit pour tous. Un contrôle que le compilateur retire de lui-même, sans
directive dans le code, reste permis.

**Familles permises :**

1. **Le parallélisme standard, avec un découpage libre.** Les threads de la section multi de
   l'algorithme (annexe A) (`pthread_create`, `std::thread::scope`, `std.Thread`, `Thread` en
   Java, C# et Tenor, goroutines, `std/typedthreads`), les atomiques du langage, et les verrous,
   barrières, pools et API parallèles de la bibliothèque standard ou livrés avec le compilateur
   (`ExecutorService` et streams parallèles en Java, `Parallel.For` et `Task` en C#, `ThreadPool`
   et `TaskScope` de Tenor, OpenMP en C). Le découpage peut être dynamique
   (compteur atomique de blocs : chaque thread prend la tâche suivante, si bien que les threads
   libres prennent le reste quand une tâche est longue) et différent du multi ; le parallélisme
   peut porter sur toute partie indépendante du travail d'un tour, jamais sur des tours qui
   refont le même calcul (bignums, jsonparse, jsonserialize) : ce serait mesurer l'allocateur sur
   un travail dupliqué. Les tâches légères du langage
   (goroutines, threads virtuels de Java, `VirtualThread` de Tenor) en font partie.
2. **Les constantes évaluées à la compilation**, par le compilateur du langage seulement
   (`comptime` en Zig, `const` et `const fn` en Rust, `const`/`static` en Nim) : une taille, un
   masque, une valeur calculée une fois. Jamais une table qui remplace une partie du calcul
   (table indexée par l'état du générateur, résultats précalculés), ni à la compilation ni au
   démarrage : elle change le travail.
3. **La disposition mémoire** : types valeur (`struct` en C# et en Tenor, `object` plutôt que
   `ref object` en Nim), tableaux de structures (AoS) ou structures de tableaux (SoA, `new<aos>` /
   `new<soa>` de Tenor), compacité des structures (`new<bitpacked>` de Tenor, ordre et taille des
   champs, `@Align`). Une valeur que la structure imposée d'un algorithme range déjà dans une
   liste en single (la paire clé-nœud de jsonparse et jsonserialize, annexe A.5 et A.6) n'en fait
   pas partie : elle est un `struct` dans tous les tableaux.
4. **Le contrôle de l'inlining** : forcer ou interdire (`inline`, `always_inline` / `noinline` en
   C, `#[inline(always)]` / `#[inline(never)]` en Rust, `inline fn` et `@call(.always_inline, …)`
   en Zig, `{.inline.}` en Nim, `AggressiveInlining` en C#, `//go:noinline` en Go).
5. **Les informations d'aliasing** : `restrict` en C, `noalias` en Zig, `{.noalias.}` en Nim,
   `&mut` en Rust.
6. **La monomorphisation plutôt que le boxing** : génériques spécialisés par type (Rust, Zig, C#,
   Nim, génériques réifiés de Tenor) ou code écrit pour le type primitif, au lieu de collections
   d'objets boxés.
7. **Les régions et arènes du langage ou de sa bibliothèque standard** : `region` et
   `new<region(r)>` en Tenor, `ArenaAllocator` et `FixedBufferAllocator` de `std.heap` en Zig,
   `obstack` de la glibc en C, l'annotation `{.acyclic.}` de Nim, les recycleurs d'objets standard
   (`sync.Pool` en Go). Une arène peut être vidée et réutilisée (une par tâche, par arbre,
   par thread). Les langages sans arène standard (Rust, Go, Java, C#, Nim) gardent leur gestion
   mémoire par défaut ; `typed_arena`, `bumpalo` (tiers) et `GOEXPERIMENT=arenas` (expérimental)
   sont exclus.

Toutes ces features gardent l'algorithme et la sortie à l'octet près : une nouvelle disposition ne
change ni l'ordre des calculs flottants ni le nombre d'opérations.

**Interdit en opt :**

- Changer l'algorithme ou sauter du travail : chaque répétition, chaque arbre, chaque tirage du
  générateur est fait.
- Les pools, API parallèles et arènes de bibliothèques tierces : rayon, crossbeam, TBB,
  `bumpalo`, `typed_arena`.
- Un allocateur, un pool d'objets, une arène (y compris des nœuds rangés dans un tableau et
  désignés par des indices) ou un ordonnanceur écrits à la main ; une structure de données du cœur
  autre que celle qu'impose la section single de l'algorithme (annexe A) ; toute bibliothèque tierce.
- Le SIMD écrit à la main (intrinsèques, `@Vector`, `std::simd`, `Vector<T>`, Vector API,
  `vector<N, T>` de Tenor) ; la vectorisation automatique du compilateur reste permise.
- Le réglage du ramasse-miettes ou du runtime (`GOGC`, options `-XX`, Server GC, `--gc=none` de
  Tenor, `GOEXPERIMENT`, nombre de porteurs des threads virtuels) et toute option de compilation
  différente de celles de `bench/` (`--mm:arc` en Nim compris).
- La génération de code par un générateur de source ou un outil à part (générateurs de source de
  C#, `go generate`, script qui écrit un fichier source).

**Taille.** Le tableau opt tourne sur la taille du multi (celle du single sans tableau multi) et
n'est pas calibré : un programme opt travaille sur la même entrée que les single et multi de son
langage.

**Jamais plus lent.** Un programme opt doit être plus rapide que le meilleur des programmes single
et multi de son langage à la taille opt, mesurés ensemble selon le §9.1 : écart d'au moins 3 % et
intervalle de confiance du rapport entièrement sous 1 (§10). S'il ne l'est pas, l'optimisation est ratée : le programme opt
n'est pas conforme et doit être retravaillé (autre découpage, autre disposition, autre feature).
Reprendre le programme single ou multi n'est pas une solution, sauf quand aucune famille du §5.4 ne
fait gagner 3 % à l'algorithme dans ce langage, essais et mesures consignés dans `JOURNAL.md` : le
programme opt est alors le plus rapide des programmes single et multi, recopié, et son en-tête
renvoie au journal. C'est le cas attendu de pidigits (séquentiel), peut-être de nbody (cinq corps).

**Journal.** Les features gardées par algorithme et par langage, et les portages essayés puis
retirés avec leurs mesures, sont consignés dans `JOURNAL.md`. Ce journal n'ajoute aucune
règle : en cas de désaccord, cette spécification fait foi.

## 6. Écosystème

### 6.1 Principe

Le cœur passe par une bibliothèque, utilisée **comme ses utilisateurs l'utilisent** : options par
défaut, API habituelle (désérialisation typée pour JSON quand la bibliothèque la propose).

### 6.2 Choix de la bibliothèque

Pour chaque langage et chaque algorithme, la bibliothèque est choisie au premier niveau qui
répond :

1. **Le standard du langage ou de la plateforme** : sa bibliothèque standard, ou un standard de
   la plateforme comme POSIX (pthreads, `regex.h`).
2. **La bibliothèque dominante de fait** : au moins deux fois plus d'usage que la deuxième,
   selon la source fixée pour son écosystème.

   | Écosystème | Source |
   |---|---|
   | Rust | téléchargements sur crates.io |
   | Java | dépendants directs sur Maven Central (deps.dev), à la version la plus citée |
   | C# | téléchargements sur NuGet |
   | Go | « Imported by » sur pkg.go.dev (modules importateurs connus) |
   | C | dépendances inverses dans Debian sid (`Depends` des paquets binaires ; `Build-Depends` des paquets sources quand une candidate est en en-tête seul) |
   | Nim | dépendants dans le registre Nimble (champ `requires` des fichiers `.nimble`) |
   | Zig | aucune : pas de registre central, donc ni niveau 2 ni niveau 3 |
3. **Pas de gagnant clair** : toutes les bibliothèques qui ont au moins la moitié de l'usage de la
   première, un programme chacune (§3) ; la cellule du langage est la moyenne géométrique de leurs
   temps, à poids égaux (§10). Choisir entre des bibliothèques d'usage voisin serait arbitraire :
   comme pour la disposition du code (§9.1), le banc fait varier ce facteur et moyenne au lieu de
   le fixer (Mytkowicz et al., ASPLOS 2009). Pondérer par l'usage ajouterait le bruit des relevés.
   Jamais la plus rapide des candidates (§12).
4. **Aucune bibliothèque mesurable** (aucune candidate, ou pas de source d'usage) : la primitive
   standard la plus proche, avec une note ; si elle n'existe pas, le langage est absent du
   tableau. Jamais une bibliothèque de niche.

Règles complémentaires :

- **La plus utilisée, pas la plus rapide.** Une variante plus rapide mais moins utilisée n'est pas
  admise.
- **Une liaison vers une bibliothèque C compte** si c'est elle que l'écosystème utilise le plus :
  le programme est admis et affiché, mais hors classement s'il passe plus de 50 % de son temps CPU
  dans la bibliothèque (§10). Une liaison écrite pour le benchmark (`importc`, P/Invoke, `java.lang.foreign` dans le
  programme) ne compte pas.
- **Le SIMD de la bibliothèque est permis** : c'est ce que l'écosystème donne. Une bibliothèque
  compilée avec le programme (sources copiées, crate) l'est avec les mêmes options ; une
  bibliothèque du système (libzstd, GMP) est prise telle que la distribution la livre, sa
  version archivée avec les résultats (§9.1).
- **Une bibliothèque généraliste ne gagne pas une famille par sa taille** : GLib n'entre pas dans
  la comparaison des tables de hachage ni des boucles d'événements, ses dépendants l'utilisant pour
  autre chose.
- **Une candidate doit faire le travail de la section**, à tout niveau : `hsearch` de POSIX (une
  seule table, sans parcours) ne fait pas celui de knucleotide, `std/re` de Nim, dépréciée, charge
  PCRE 1, que Debian ne livre plus, `stint` de Nim, à largeur fixe choisie à la compilation, ne
  fait pas l'arithmétique de taille quelconque de bignums et pidigits, et le paquet `zstd` de Nim
  (0.9.0), qui compresse par `ZSTD_compressCCtx` sans pouvoir activer la somme de contrôle, ne fait
  pas celui de zstd ; le compléter par des `importc` serait une liaison écrite pour le benchmark.
- **Le choix est épinglé** au §6.4 : bibliothèque, niveau de l'échelle, chiffres de la source
  avec la date du relevé ; la version utilisée est archivée avec les résultats (§9.1).

### 6.3 eco-single et eco-multi

- **eco-single** : un seul thread, y compris dans la bibliothèque (compression zstd sans workers,
  par exemple).
- **eco-multi** : les tâches légères seulement, threadring et virtualthreads, où la bibliothèque de
  concurrence est le cœur lui-même (tokio en Rust). Les autres algorithmes n'y sont pas : il y faut
  un travail qui se partage entre threads et dont une bibliothèque fait le cœur, ce qui ne laissait
  que knucleotide et regexredux, retirés le 2026-12-20. knucleotide y refaisait le découpage du
  multi avec la table standard ; regexredux n'y mesurait guère le parallélisme, sa tâche 0 (les
  remplacements, 80 % du travail) restant sur un thread.

### 6.4 Bibliothèques retenues

Relevé du 2026-12-17, refait chaque année. Une bibliothèque retenue le reste tant qu'aucune autre
n'atteint deux fois son usage, pour qu'un relevé ne fasse pas osciller le choix entre deux
bibliothèques proches ; un changement est consigné dans `JOURNAL.md` et fait remesurer le tableau
(§9.1). Dans toutes les cases que ce tableau ne cite pas, la bibliothèque standard
du langage, ou POSIX, fait le travail (niveau 1). Un langage absent n'a ni bibliothèque mesurable
ni primitive standard qui fasse le travail ; il l'est de toutes les sections de la famille. Une
case à plusieurs bibliothèques (niveau 3) a un programme par bibliothèque.

| Famille | Langage | Choix | Niveau | Chiffres de la source |
|---|---|---|---|---|
| Entiers multiprécision | C | GMP | 2 | 2 912 dépendants ; 13 au suivant (FLINT) |
| | Rust | `num-bigint` | 2 | 879 M téléchargements ; 14 M au suivant (`malachite-nz`) |
| | Nim | `bigints` | 2 | 13 dépendants ; `stint` (11) est à largeur fixe (§6.2) |
| JSON | C | json-glib, Jansson, json-c | 3 | 167, 144 et 117 dépendants ; 9 au suivant (yyjson) |
| | Rust | `serde_json` | 2 | 1 856 M ; 29 M au suivant (`simd-json`) |
| | Java | Jackson, Gson | 3 | 4 098 et 3 828 dépendants directs |
| Table de hachage | C | uthash | 2 | 25 paquets sources (`Build-Depends`) ; 9 au suivant (Judy) |
| Expressions régulières | Rust | `regex` | 2 | 1 572 M ; 369 M au suivant (`fancy-regex`) |
| | Nim | `regex` (nim-regex) | 2 | 57 dépendants ; 2 au suivant (`nre`) |
| Tâches légères | C | absent | 4 | relevé du 2026-12-20 : les plus utilisées, libevent (67 dépendants), libev (47) et libuv (43), sont des boucles d'événements, exclues (§5.1) ; aucune bibliothèque de coroutines à pile n'est dans Debian sid (libdill, libmill, libco, libaco, libtask, GNU Pth : 0 ; npth, 7 dépendants, tous de GnuPG, repose sur les threads du noyau) ; la primitive POSIX la plus proche, `ucontext`, demanderait un ordonnanceur et des canaux écrits à la main |
| | Nim | absent | 4 | `asyncdispatch` est une boucle d'événements (§5.1) |
| | Rust | tokio | 2 | 1 361 M ; 105 M au suivant (`async-std`) |
| | Zig | absent | 4 | `std.Io.Evented` ne compile pas en 0.17.1 |
| Zstandard | C | libzstd | 2 | 1 854 dépendants ; seule bibliothèque zstd en C |
| | Rust | `zstd` (liaison à libzstd) | 2 | 553 M ; 93 M au suivant (`ruzstd`) |
| | Go | `github.com/klauspost/compress/zstd` | 2 | 3 691 modules ; 293 au suivant (`DataDog/zstd`) |
| | Java | `zstd-jni` (liaison à libzstd) | 2 | 355 dépendants directs ; 57 au suivant (aircompressor) |
| | C# | `ZstandardStream` à partir de .NET 11 ; avant, ZstdSharp.Port | 1 ; 2 | ZstdSharp.Port 323 M ; 19,7 M au suivant (IronCompress) |
| | Nim | absent | 4 | `zstd` (liaison à libzstd, 3 dépendants ; aucun aux autres) n'active pas la somme de contrôle (§6.2) |
| | Zig | absent | 4 | `std.compress.zstd` ne fait que décompresser |

Sources : Debian sid (paquets binaires amd64), crates.io (téléchargements depuis l'origine),
pkg.go.dev, NuGet, deps.dev pour Maven Central, fichiers `.nimble` du registre Nimble (bornes
basses : 221 fichiers introuvables).

## 7. Compilation

Tous les langages compilent au niveau de leur version de production (mode release standard), sans
réglage. Les options
exactes sont appliquées par `bench/internal/build/languages.go`.

| Règle | Contenu |
|---|---|
| Niveau | L'optimisation d'une version de production : `-O3` (Tenor, C, Rust, Zig par LLVM ; Nim par GCC), `go build`, JIT par défaut de Java et C#. |
| Processeur | La base commune x86-64-v1, sans `native` : SSE2, ni AVX ni FMA. Les JIT de Java et C# visent la machine (AVX2, voire AVX-512) : c'est leur fonctionnement par défaut (§11). |
| Vérifications | Celles que le langage garde en release restent : bornes (Rust, Zig `ReleaseSafe`, Nim, Go, Java, C#) et débordements d'entiers (Zig `ReleaseSafe` et Nim seulement ; Rust, Go, Java et C# ne les vérifient pas en release, §11). |
| Interdit | LTO, PGO explicite, fast-math, `codegen-units`, sections `[profile]` de Cargo, options qui retirent des vérifications, réglage du ramasse-miettes. |
| Permis | Options fonctionnelles seulement : bibliothèques, en-têtes, threads, `InvariantGlobalization` en C#, calcul flottant strict (`-ffp-contract=off`). |

Options par langage :

| Langage | Options | Ce qu'elles donnent |
|---|---|---|
| Tenor | `--backend=llvm --opt-level=3 --target-cpu=x86-64` | tenorc est en `-O0` et vise x86-64-v3 par défaut : ramené au niveau commun |
| C | `clang -O3` (+ `-fopenmp -pthread`, bibliothèques) | les fichiers `build` ne donnent que les bibliothèques et en-têtes ; toute option d'optimisation y est remplacée par `-O3` |
| Rust | `cargo build --release` | profil release de Cargo : `opt-level=3`, cible x86-64 |
| Zig | `-O ReleaseSafe -mcpu=baseline` | `-O3` comme `ReleaseFast`, mais avec les vérifications de bornes et de débordements ; Rust, Go, Java et C# ne gardent que les bornes |
| Nim | `-d:release --threads:on` | GCC en `-O3`, vérifications gardées |
| Go | `go build` | pas de niveaux : optimisations toujours actives, sans vectorisation automatique ; `GOAMD64=v1` par défaut |
| Java | `javac`, `java` sans option | JIT C2 par défaut |
| C# | `dotnet build -c Release` | JIT par niveaux, avec le PGO dynamique activé par défaut |

Un programme n'est recompilé que si ses fichiers, sa toolchain ou les règles de compilation ont
changé (empreinte `ALGO/bin/LABEL.fp`). Les toolchains sont épinglées dans `toolchains.json`.

## 8. Vérification de la correction

Un résultat n'est valable que si la sortie est juste et le programme conforme. La vérification a
trois niveaux :

1. **`args.txt`** : chaque programme est lancé avec `args.txt` (et `input.txt` sur l'entrée
   standard s'il existe) ; sa sortie doit être identique octet par octet à `expected.txt` ou
   `expected.bin`. Cette référence vient d'un oracle extérieur au banc quand il en existe un :
   un programme Go `ALGO/oracle.go`, lancé par `go run`, qui suit la section avec la bibliothèque
   standard de Go (`math/big` pour bignums et pidigits, `encoding/json` pour jsonparse et
   jsonserialize, `regexp` pour regexredux, une `map` pour knucleotide, dont la troisième colonne
   manque à la sortie du Benchmarks Game), ou la sortie que publie le Benchmarks Game pour les
   autres algorithmes qu'il partage. L'oracle partage sa bibliothèque avec les programmes Go de
   l'écosystème : il les vérifie moins bien que les autres. Deux programmes du banc suivent le
   même pseudo-code : leur accord ne prouve pas qu'ils ont raison.
2. **Tailles de mesure** : chaque programme est lancé une fois à la taille de chaque tableau ; le
   SHA-256 de sa sortie doit être celui de `expected-sha256.txt` pour cette taille. Sans
   référence, celle de l'oracle s'il tourne en un temps raisonnable ; sinon celle sur laquelle
   s'accordent au moins deux programmes qui passent le niveau 1, sans égalité ; sinon il faut
   l'écrire à la main.
3. **Relecture** : chaque programme est relu, section de l'annexe A en main, par une autre
   personne que son auteur, de préférence quelqu'un qui pratique le langage ; les programmes Tenor
   comme les autres. `reviews.txt`, à la racine, donne pour chaque programme (son dossier
   `ALGO/TABLE/LANG/`, ou `ALGO/TABLE/LANG/BIB/`) le relecteur, la date et le commit relu ; une modification du dossier
   annule sa relecture. Un programme non relu est publié avec la
   mention « non relu », et l'en-tête de chaque tableau dit combien de ses programmes sont relus.

**Effort égal.** Une optimisation d'opt qui fait gagner un langage est essayée, avant publication, dans chaque langage
qui a la même famille du §5.4 ; l'essai, gardé ou retiré, est consigné dans `JOURNAL.md`. Un
programme proposé de l'extérieur est accepté s'il suit cette spécification et passe les trois
niveaux ci-dessus ; il remplace celui de son langage s'il est plus rapide (§10, point 2).

Pendant la mesure, l'essai du §9.1 refait le contrôle du niveau 2. Un programme en échec, de
sortie fausse ou plus lent que `MAX_TIME` n'est pas mesuré.

## 9. Mesure

### 9.1 Protocole

Pour chaque tableau de chaque algorithme :

1. **Essai** : chaque programme est lancé une fois à la taille du tableau. Il est écarté s'il
   échoue, si sa sortie diffère de la référence ou s'il dépasse `MAX_TIME` : 30 fois le temps
   d'essai du programme de référence, lancé le premier (60 s pour un tableau sans référence). Un
   plafond fixe de 10 s couperait les programmes d'un ordre de grandeur plus lents que la
   référence, un écart que le §11 attend en regexredux.
   threadring et virtualthreads ont une sortie qui se calcule sans faire le travail : leurs
   programmes sont aussi lancés à n/2, et écartés si ce temps dépasse les trois quarts du temps
   à n (faire le travail en prend à peu près la moitié).
2. **Mesure** : une manche d'échauffement non comptée, puis N manches, N = 10 au moins :
   l'intervalle de confiance d'une médiane se lit sur les rangs des manches, et avec 10 manches il
   va de la deuxième à l'avant-dernière, à 97,9 % (Hoefler et Belli, SC15). Sur le run de 30 manches
   du 21 décembre 2026, une médiane sur 10 manches s'écarte de celle sur 30 de moins de 0,5 % pour
   neuf programmes sur dix, et aucun ordre entre deux programmes ne s'inverse au-delà du seuil
   d'égalité du §10 ; 30 manches coûtent trois fois plus pour un classement identique. **Pour le
   moment, les runs se font à 6 manches**, le moins qui donne un intervalle de rangs à 95 % : de
   la plus rapide à la plus lente, il couvre 96,9 % (93,75 % à 5 manches, sous le seuil). Les
   ratios, les égalités et les scores gardent leur intervalle par bootstrap (§10). Une manche
   lance une fois chaque programme admis, dans un ordre tiré au hasard à chaque manche : une dérive
   de la machine (température, fréquence) se répartit sur tous les programmes au lieu de pénaliser
   ceux mesurés en dernier. Chaque exécution est un nouveau processus, entrée standard redirigée
   depuis le fichier d'entrée, sortie dans un fichier en mémoire (tmpfs). Le SHA-256 de chaque
   sortie est comparé à la référence après l'exécution, hors du temps mesuré : une seule sortie
   fausse écarte le programme du tableau. Une sortie vers `/dev/null` ne se vérifie pas, et un
   programme peut la détecter et sauter le travail (GNU tar le fait).
3. **Disposition** : la taille de l'environnement change à chaque exécution (une variable de
   remplissage de 0 à 4 096 octets, tirée au hasard) et la randomisation des adresses (ASLR) reste
   active. La position de la pile et du code déplace un temps de quelques pourcents (Mytkowicz et
   al., ASPLOS 2009 ; mesures de zstd dans `JOURNAL.md`) : la faire varier change ce biais en bruit, que la médiane du
   §10 absorbe.
4. **Archivage** : chaque temps brut, la graine du tirage, les versions des toolchains et des
   bibliothèques du système, la description de la machine (§9.2) et le SHA-256 vérifié vont dans
   `results/ALGO/results-TABLE-cpuN.{md,json}`, commités avec le code. Chaque bench efface d'abord
   les résultats qu'il remplace (ceux de l'algorithme, ou du tableau demandé ; tout `results/` pour
   un run complet) et remesure chaque tableau en entier, pour que ses programmes restent
   comparables et qu'aucun résultat d'un programme ou d'un tableau supprimé ne subsiste.

### 9.2 Environnement

| Paramètre | Valeur |
|---|---|
| Machine | Linux x86-64, cœurs identiques (sur un processeur hybride, les cœurs performance seuls), au repos : rien d'autre ne tourne pendant la mesure. Le rapport décrit la machine : modèle du processeur, cœurs, SMT, fréquence et turbo, RAM, noyau et mitigations, version de la libc, pages énormes transparentes (THP). |
| Fréquence | Gouverneur `performance`, turbo désactivé ; sinon le rapport le dit. |
| Threads | `BENCH_CPU=3` pour multi, opt et eco-multi ; `BENCH_CPU=1` pour single et eco-single, où le JIT et le ramasse-miettes d'un runtime ne prennent pas de cœurs que C n'a pas, et pour threadring, dont une seule tâche est active à la fois (annexe A.14). La valeur est transmise aux runtimes (`GOMAXPROCS`, `OMP_NUM_THREADS`, `RAYON_NUM_THREADS`, `TOKIO_WORKER_THREADS`, `DOTNET_PROCESSOR_COUNT`, `-XX:ActiveProcessorCount`) ; tous les programmes reçoivent le même environnement. Un rapport mesuré avec d'autres valeurs le dit en tête. |
| Épinglage | Sur `BENCH_CPU` cœurs physiques (`taskset`), un CPU logique par cœur, le premier cœur laissé au système (sur le PC du banc, 4 cœurs : les cœurs 1 à 3). |
| Tailles | `bench-sizes.txt`, calibrées pour que le programme de référence d'un tableau (§2) dure environ 1 s, le plus rapide pour un tableau sans référence : la calibration et les ratios (§10) ont la même unité ; quand l'argument avance par sauts (n de fannkuchredux), la première taille où il dure au moins 1 s. |
| Tableaux eco et opt | Pas de calibration propre : tailles multi et single. Un algorithme sans tableau pur (regexredux, zstd) calibre ses tableaux eco. |

### 9.3 Ce qui est mesuré

| Grandeur | Définition |
|---|---|
| Temps réel | Durée de bout en bout d'un **nouveau processus** : démarrage du runtime, chargement, JIT, travail, écriture de la sortie, sortie du processus. Classé avec son propre score (médiane des manches, §10), après la mémoire × temps. |
| Temps CPU | Temps utilisateur et système de tous les threads. Il n'est pas le temps écoulé : il montre le coût du parallélisme. |
| Mémoire | Pic de RSS du processus mesuré (`ru_maxrss` du processus attendu), pas d'un arbre de processus, runtime compris. Publiée seule sans classement : les programmes sont optimisés pour la vitesse, pas pour la mémoire ; de plus, un ramasse-miettes échange de la mémoire contre du temps, et la mémoire ne compte que pondérée par le temps (la mémoire × temps). |
| Mémoire × temps | Temps réel × mémoire de chaque manche, en Mio·s, les deux pris dans la même exécution ; la médiane des manches. C'est la mémoire occupée pendant le temps où elle l'est, ce que facture un hébergement à la durée : deux fois moins de mémoire pour deux fois plus de temps donne autant. C'est le **classement principal** : classé et noté comme le temps (§10), avec son propre score, jamais mélangé au score du temps. |
| Programme vide | Un programme qui ne fait que sortir, dans chaque langage, compilé et mesuré comme les autres avec les threads du tableau : la part fixe de chaque mesure (démarrage du runtime, chargement, JIT, sortie). Publié dans chaque mesure, sans classement. |
| Part des bibliothèques étrangères | Part du temps CPU passée dans des bibliothèques écrites dans un autre langage que le programme (`make foreign`, avec `perf`). L'allocateur de la libc et le runtime du langage n'en font pas partie. |

### 9.4 Ce qui n'est pas mesuré

- **Le régime établi** : chaque mesure est un processus neuf, donc le démarrage et le
  préchauffage du JIT de Java et C# sont dans le temps. Un débit après stabilisation serait une
  autre mesure.
- **L'exécution à froid** : l'essai et l'échauffement réchauffent les caches du système.
- **La montée en charge** : les tailles single et multi diffèrent, ce n'est pas une courbe.
- **L'énergie, la taille des binaires, le temps de compilation.**

## 10. Classement et score

Le classement se fait **par tableau**, jamais entre tableaux ni entre catégories. Il porte d'abord
sur la mémoire × temps (§9.3), le classement principal, puis, à part, sur le temps réel : partout
où cette section dit « temps », le classement de la mémoire × temps lit « mémoire × temps ».

1. **Temps d'un programme** : la médiane de ses N manches, publiée avec son intervalle de confiance
   à 95 %. La médiane plutôt que le minimum : le ramasse-miettes et les threads donnent des
   distributions à plusieurs modes, où le minimum n'est qu'une exécution chanceuse. La
   distribution des N temps est publiée avec la médiane (Hoefler et Belli, SC15) : deux modes ne
   se voient pas dans un intervalle.
2. **Cellule** : pour chaque algorithme et chaque langage, le programme du langage dans le tableau,
   un seul par langage (§3), sauf en écosystème quand le §6.2 garde plusieurs bibliothèques : la
   cellule est alors la moyenne géométrique de leurs temps, à poids égaux, avec son intervalle par
   le même bootstrap (point 3). Elle n'existe que si chacun de ses programmes est classé, et le
   détail de la ligne les montre tous. Un programme proposé pour remplacer celui en place (§8) est départagé
   sur une série de manches à part, puis le tableau est remesuré : choisir et publier sur les
   mêmes manches avantagerait le programme qui a eu de la chance.
3. **Ratio** : le temps de la cellule divisé par celui du programme de référence du tableau (§2),
   avec son intervalle de confiance à 95 % par bootstrap : on tire les manches avec remise, les
   programmes d'une même manche restant ensemble. Une référence fixe garde les ratios stables quand
   un programme arrive ou change.
4. **Égalité** : deux cellules sont à égalité si l'intervalle de confiance de leur rapport contient
   1 ou si leur écart est sous 3 %, l'ordre de grandeur de l'effet de la disposition du code
   (§9.1).
5. **Rang** : les cellules d'une ligne sont classées par temps ; une cellule à égalité avec la
   précédente partage son rang (« 2e ex aequo »).
6. **Score d'un langage** : la moyenne géométrique de ses ratios sur les algorithmes du tableau.
   ×1 veut dire aussi rapide que le programme Rust de référence, ×0,8 20 % de temps en moins. Chaque algorithme pèse
   autant, quelle que soit sa durée. Le score est publié avec son intervalle de confiance à 95 %,
   par le même bootstrap (les manches de chaque algorithme tirées avec remise, la moyenne
   géométrique recalculée) ; deux scores sont à égalité selon la règle du point 4, appliquée à
   leur rapport.
7. **Programme écarté pour le temps** : au-delà de `MAX_TIME`, il compte pour `MAX_TIME`, soit un
   ratio de 30 (§9.1), et le score devient un minimum (≥). Sa mémoire n'est pas mesurée : dans le
   score de la mémoire × temps, la cellule est absente (point 8).
8. **Cellule absente** : aucun programme du langage n'est conforme, vérifié et classé (non écrit,
   non vérifié faute de toolchain, en échec, sortie fausse, hors classement, langage absent par
   l'échelle du §6.2). Le score est alors partiel et classé à part : une moyenne
   sur d'autres algorithmes ne se compare pas.

zstd n'entre dans aucun score : il compare des bibliothèques (annexe A.16). threadring et
virtualthreads n'entrent pas dans le score du langage pur : ils y mesurent le coût d'une tâche
légère, une primitive que C, Rust et Zig n'ont pas en langage pur (annexes A.14, A.15), et faute
de programme Rust ils n'y ont pas de ratio (§2) : leurs temps sont publiés tels quels. Le rapport
garde ces benchmarks dans la grille de leur tableau, à part : sous un intertitre « Hors score »,
après les benchmarks qui comptent.

Le tableau eco-multi, lui, a son score, sur threadring et virtualthreads : il compare la même chose
entre tous ses langages, les tâches légères que chacun utilise vraiment, avec un programme Rust
(tokio) pour référence (décision du 2026-12-20). Deux benchmarks seulement : ce score est celui des
tâches légères, pas une moyenne de l'écosystème, et ne se compare à aucun autre tableau.

Sont **hors classement** (visibles dans le détail de la ligne, mais jamais cellule de leur
langage) :

- les programmes listés dans `report-exclude.txt`, chacun avec sa raison sur sa ligne, publiée dans
  le rapport (SIMD non portable, par exemple) : une exclusion sans raison écrite n'est pas
  permise ;
- les programmes qui passent plus de 50 % de leur temps CPU dans des bibliothèques d'un autre
  langage.

Un programme qui utilise une bibliothèque hors de la bibliothèque standard de son langage porte
un « † » avec une note, déduite de ses fichiers de compilation. En langage pur, aucun programme ne
doit en porter.

## 11. Limites connues

- **L'écosystème mesure la bibliothèque autant que le langage.** C'est voulu, mais un écart y
  vient souvent de la conception de la bibliothèque (arbre JSON plat ou arbre d'objets, hachage
  par défaut, moteur regex), pas du compilateur.
- **Le langage pur impose une seule structure de données.** Elle peut avantager les langages dont
  le modèle mémoire lui ressemble (tableaux de valeurs contre objets alloués).
- **Le temps inclut le démarrage.** Les langages à JIT ou à gros runtime sont pénalisés sur les
  tailles courtes.
- **Plateforme.** La spécification vise Linux x86-64. Sur macOS ARM, le clang d'Apple fusionne
  multiplications et additions (FMA) par défaut, ce qui change la sortie de mandelbrot en C, et
  l'allocateur ou `strtod` de la libc limitent certains programmes multi-thread en C.
- **Taille des tâches.** Un tableau parallèle n'a de sens que si le travail se découpe ; pidigits,
  séquentiel, a un opt identique à son single.
- **Contrôles et jeu d'instructions.** Zig (`ReleaseSafe`) et Nim vérifient les débordements
  d'entiers, que Rust, Go, Java et C# ne vérifient pas en release. Les JIT de Java et C# visent le
  processeur de la machine (AVX2, voire AVX-512), les langages compilés d'avance la base
  x86-64-v1 (SSE2) : sur une boucle vectorisable, le JIT a des registres plus larges.
- **Un cœur en single.** Le JIT et le ramasse-miettes de Java, C# et Go partagent ce cœur avec le
  programme, et la JVM y choisit le Serial GC, son réglage par défaut sur une machine d'un cœur :
  chaque langage a la même ressource que C.
- **Couverture.** Aucun algorithme ne mesure l'appel dynamique (méthodes virtuelles, interfaces,
  fermetures) ni la manipulation de chaînes hors JSON et regex (découpage, concaténation,
  Unicode), qui pèsent dans les programmes réels ; Are We Fast Yet les couvre avec Richards et
  DeltaBlue. Le score n'en dit rien.
- **Conversions standard.** jsonparse et jsonserialize passent par la conversion standard entre
  réels et texte (`strtod`, `parseFloat`, `Double.toString`…), de la plomberie dont la vitesse
  varie d'un langage à l'autre : elle entre dans leur temps.
- **Entrée de knucleotide.** Elle vient de fasta, dont le générateur a une période de 139 968
  tirages : la séquence se répète, et une table ne dépasse pas 139 968 clés, quelle que soit la
  taille. Elle tient dans le cache : knucleotide mesure le hachage plus que l'accès à la mémoire.

### Biais connus par algorithme

Ces biais sont la raison de la séparation en deux catégories ; ils restent visibles dans
l'écosystème, où ils sont l'information mesurée.

| Algorithme | Ce qui décide surtout le résultat en écosystème |
|---|---|
| jsonparse, jsonserialize | La forme de l'arbre de la bibliothèque. Un document plat à index (`tenor.json`) évite une allocation par nœud et une table par objet ; un arbre d'objets (`serde_json::Value`, `map[string]any`, `JsonNode`) les paie. La désérialisation typée, permise en écosystème, réduit cet écart (ordre de grandeur attendu : ×1,5 à ×4 selon le langage, non mesuré ici). |
| bignums, pidigits | GMP (C) a des décennies d'assembleur ; `num-bigint` (Rust) est en Rust pur ; `BigInteger` de C# est réputé lent. |
| regexredux | Le moteur : automates finis (Rust `regex`) contre retour arrière (Java), interprété (C# sans `Compiled`) ou POSIX de la libc (C, Zig), souvent d'un ordre de grandeur plus lent. |
| knucleotide | Le hachage par défaut (SipHash en Rust, conçu contre les attaques plutôt que pour la vitesse) et le boxing (`HashMap<Long, Integer>` en Java). |
| zstd | L'implémentation : libzstd en C, Rust et Java ; la sienne en Go et en Tenor ; pour C#, selon la version de .NET (§6.4). Hors score (§10). |
| threadring, virtualthreads | L'ordonnanceur et la taille d'une tâche dans le runtime. Hors score en langage pur, score propre en eco-multi (§10). |

Une bibliothèque standard riche avantage structurellement son langage dans l'écosystème. Tenor,
dont la bibliothèque standard couvre toutes ces familles (JSON plat, zstd, regex, tâches légères,
régions), en profite : c'est à signaler à tout lecteur extérieur, et c'est l'une des raisons
d'exister du langage pur.

## 12. Choix de conception

Ces choix ont été discutés et tranchés ; ils expliquent la forme du modèle.

| Choix | Retenu | Écarté, et pourquoi |
|---|---|---|
| Unité de mesure | Des algorithmes courts, chacun dominé par un aspect | **Un cas réel unique** : il noie tout dans un seul chiffre et ne dit pas où un langage est fort ou faible. **Plusieurs petits cas réels** : plus coûteux (N cas × M langages), l'équivalence entre langages est difficile à garantir, et la part dominante du temps varie selon le langage, si bien qu'un même cas ne mesure pas la même chose partout. |
| Bibliothèques | Deux catégories : langage pur (cœur écrit à la main) et écosystème (bibliothèque réelle) | **Bibliothèque standard partout** : mesure surtout les choix de conception de chaque bibliothèque, et récompense paradoxalement les langages sans bibliothèque standard, qui se tournent vers la meilleure bibliothèque C (GMP, par exemple). |
| Nombre de cœurs | Axe distinct de la catégorie (single, multi, opt) | **Supprimer single et multi** : on perdrait la comparaison sur un cœur et la comparaison en parallèle, où les langages diffèrent beaucoup. L'accélération elle-même n'est pas mesurée : les tailles diffèrent (§9.4). |
| Tableau opt | Langage pur : features du langage, plus les pools, API parallèles et arènes de sa bibliothèque standard ou de son compilateur | **Les interdire comme bibliothèques** : le critère du §5.4 les admet (elles changent l'exécution, pas le travail), les threads de la même bibliothèque standard sont déjà permis, et l'interdiction pénalisait Java et C#, dont le pool est l'usage normal. Le parallélisme à code égal est déjà mesuré par le tableau multi. **Admettre la bibliothèque tierce dominante écrite dans le langage** (rayon, `bumpalo`) : opt garde les règles du langage pur, qui n'admettent aucune bibliothèque tierce ; Rust n'a donc ni pool ni arène en opt, comme il n'a pas de tâches légères en langage pur. |
| Langage pur | Bibliothèque standard pour la plomberie, cœur à la main | **Aucune bibliothèque standard** : impossible (pas d'entrées-sorties) et sans intérêt. **Réécrire zstd ou un moteur regex** : des milliers de lignes, on mesurerait la qualité de la réécriture ; ces algorithmes n'ont donc pas de langage pur. |
| Bibliothèque d'écosystème | La plus utilisée, par une échelle chiffrée | **La plus rapide** : chaque langage irait chercher sa variante la plus agressive (SIMD compris), et on retomberait sur un concours d'optimisation. Le SIMD d'une bibliothèque dominante reste permis : c'est ce que reçoit un développeur. |
| Pas de bibliothèque dominante | Toutes les bibliothèques qui ont au moins la moitié de l'usage de la première, un programme chacune, la cellule prenant la moyenne géométrique de leurs temps ; sans bibliothèque, la primitive standard avec une note, sinon absent | **La plus rapide des candidates** : un écosystème éclaté aurait plusieurs essais et un écosystème dominé un seul, et la règle « la plus utilisée » tomberait. C'est la méthode du Benchmarks Game, et le classement de Pereira, bâti sur ses programmes les plus rapides, mesurait surtout les implémentations (van Kempen et al., ASE 2025). **La première, même sans ×2** : Jackson (4 098 dépendants) devant Gson (3 828), la cellule tiendrait à un pile ou face sur les relevés. **Absent** : une case vide là où l'écosystème a des bibliothèques, et un score partiel. **Une bibliothèque de niche** : ce serait le benchmark qui choisit, pas l'écosystème. |
| Programme de référence | Rust, présent dans tous les tableaux sauf les tâches légères en langage pur | **C** : l'étalon habituel, mais absent des tableaux eco de JSON et des tâches légères, ce qui demandait des exceptions. Le choix ne change aucun rang : la référence s'annule dans la moyenne géométrique (§10). |
| JSON en écosystème | Chemin typé permis quand la bibliothèque le propose | **Arbre générique imposé** : pénalise Rust, Go et C#, dont le chemin habituel et optimisé est la désérialisation typée. |
| Contrôles de Zig | `ReleaseSafe`, son mode de production qui garde ses contrôles, comme Nim garde les siens en release | **`ReleaseFast`** : Zig perdrait les contrôles de bornes que Rust, Go, Java et C# gardent, et serait au niveau de C. Aucun mode de Zig ne garde les bornes sans les débordements (§7, §11). |
| Jeu d'instructions | La base x86-64-v1 (SSE2) pour les langages compilés d'avance (§7) | **x86-64-v3** (AVX2, FMA ; la base de RHEL 10) : plus proche des machines actuelles, mais tous les processeurs mesurés ne l'ont pas, et la FMA change les arrondis (§4, point 7). **`native`** : un binaire par machine, des résultats qui ne se comparent plus d'un rapport à l'autre. |
| Bibliothèque généraliste | Hors de la comparaison d'une famille qui n'est pas sa raison d'être | **La compter** : GLib gagnerait en C les tables de hachage et les boucles d'événements, alors que ses dépendants s'en servent pour autre chose. |
| Relecture | Par une autre personne que l'auteur ; un programme non relu est publié marqué | **Écarter les programmes non relus** : plus sûr, mais rien ne serait publié tant que personne ne relit. |

Projets de référence comparables : le Benchmarks Game (algorithmes, une bibliothèque standard
par langage), Are We Fast Yet (multi-langages, bibliothèque standard réduite à un noyau pour
isoler le compilateur), TechEmpower (petits cas web réels, classement par cas, sujet aux
implémentations taillées pour le benchmark).

## 13. Ajouter un algorithme ou un programme

Un **algorithme** doit avoir :

- un travail déterministe, dont la sortie se vérifie octet par octet ;
- un `args.txt` court pour `check` et une taille de mesure de l'ordre de 1 s ;
- ses tableaux choisis selon §3 : langage pur si le cœur tient en quelques centaines de lignes
  spécifiables, écosystème si une bibliothèque le fait couramment ;
- une section par tableau dans l'annexe A, qui impose l'algorithme, la structure de données (langage pur) ou
  la bibliothèque épinglée (écosystème), et liste les interdits ;
- un programme Rust `single` ou `eco-single`, qui sert de référence (§2) ;
- un oracle extérieur au banc pour `args.txt`, quand il en existe un (§8) ;
- sa ligne dans `bench-sizes.txt`, calibrée par `make calibrate`.

Un **programme** doit :

- respecter les §4 à §6 de son tableau ;
- passer `make check ALGO=…` à `args.txt` et à toutes les tailles de mesure ;
- en opt, être plus rapide que le meilleur single ou multi de son langage, sinon être
  retravaillé, ou le recopier si aucune famille ne gagne 3 % (§5.4) ;
- en écosystème, utiliser une bibliothèque du §6.4, un programme par bibliothèque quand la case en
  garde plusieurs ;
- être relu (§8).

## Annexe A. Spécification des algorithmes
Cette annexe contient, pour chaque algorithme et chaque tableau, l'algorithme exact, la structure
de données ou la bibliothèque imposée et les règles propres ; ses programmes sont les dossiers du tableau (§3).
Un programme se code à partir de cette annexe et des §4 à §6. Le tableau opt d'un algorithme
suit la spécification de son tableau single, avec les familles du §5.4. Les interdits du single qui
ne servent qu'à le garder séquentiel (image gardée en mémoire avant l'écriture en mandelbrot,
sortie préparée par blocs en fasta, lecture et traitement en parallèle en revcomp) tombent en opt
avec le parallélisme de la famille 1 ; les autres (algorithme, structure, générateur, sortie)
restent.

> Les bibliothèques des sections eco, leur niveau dans l'échelle et leurs chiffres d'usage sont
> au §6.4 (relevé du 2026-12-17).

### A.1 bignums

#### A.1 bignums — langage pur, single
Tous les programmes du tableau single de bignums suivent **exactement** l'algorithme naïf et
l'arithmétique multiprécision ci-dessous. Un nouveau programme de `single/` doit s'y conformer.
La version avec la bibliothèque d'entiers de chaque langage est dans `eco-single/` (écosystème).

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

Quatre calculs sur des entiers multiprécision, chacun converti en texte décimal (mêmes
opérations, dans le même ordre, que la section eco-single du même algorithme) :

```
factorielle : f = 1 ; pour k de 2 à 6000 : f = f * k
              ligne "6000!: {nombre de chiffres} digits, sum {somme des chiffres}"
fibonacci   : a = 0 ; b = 1 ; répéter 100000 fois : a = a + b puis échanger a et b
              ligne "fib(100000): {nombre de chiffres} digits, last {20 derniers chiffres}"
racine de 2 : s = 2 * 10^2000 ; x = 14 * 10^999 (1,4) ; répéter 12 fois : x = (x + s / x) / 2
              ligne "sqrt(2): {t[0]}.{10 chiffres suivants} ... {20 derniers chiffres}", t = texte de x
e           : term = 10^1010 ; e = term ; pour k de 1 à 459 : term = term / k ; e = e + term
              e = e / 10^10 ; ligne "e: …" comme la racine de 2
(divisions entières tronquées ; 10^n = 1 multiplié n fois par 10)

main(r) : répéter r fois les quatre calculs ; afficher les quatre lignes du dernier tour, puis
          "digits: {somme, sur les r tours, des longueurs des quatre textes décimaux}"
```

Arguments : `r` en premier argument (1 si absent). Le tableau single utilise la taille de
`bench-sizes.txt`.

##### Arithmétique multiprécision imposée

Écrite dans le programme, identique dans tous les langages :

- **Représentation** : un entier naturel est un tableau dynamique de chiffres (limbs) de
  **32 bits non signés**, en base 2^32, rangés du poids faible au poids fort, sans limb de poids
  fort nul (zéro = tableau vide). Le tableau grandit au moins du double quand il manque de place
  (`realloc` en C, `Vec` en Rust, `Array.Resize` en C#, `seq` en Nim…). Tous les nombres de
  bignums sont positifs : pas de signe.
- **Produits et retenues intermédiaires sur 64 bits** (`uint64_t`, `u64`, `long` masqué en
  Java…). Pas d'intrinsèque de retenue ni de produit 64 × 64 → 128 bits, pas d'assembleur.
- **Addition** `x = x + y` : une passe, retenue propagée.
- **Multiplication par un petit entier** (un limb) `x = a * m` : une passe, retenue sur 64 bits
  (factorielle, `2 *`, `14 *`, `* 10`).
- **Division par un petit entier** `x = x / m`, reste rendu : une passe du poids fort au poids
  faible, `(reste << 32 | limb) / m` sur 64 bits (`/ k`, `/ 2`, et toute division dont le
  diviseur n'a qu'un limb).
- **Division longue** `q = a / b` (`s / x`, `e / 10^10`) : l'algorithme D de Knuth (TAOCP vol. 2,
  4.3.1) en base 2^32 : normalisation des deux opérandes par un décalage qui met à 1 le bit fort
  du diviseur (copies allouées à chaque division), estimation de chaque limb du quotient à partir
  des deux limbs de tête et corrigée par le limb suivant du diviseur, multiplication-soustraction,
  rajout du diviseur si l'estimation était trop grande. Le reste n'est pas dénormalisé (inutile).
- **Comparaison** : nombre de limbs, puis limbs du poids fort au poids faible.
- **Texte décimal** : divisions répétées d'une copie par 10^9, avec la routine de division par un
  petit entier ci-dessus, 10^9 passé en argument : pas de routine écrite pour cette constante
  (multiplication par l'inverse, décalages), ce que le compilateur reste libre de faire ; les
  morceaux écrits du dernier au premier, sur 9 chiffres complétés par des zéros sauf le premier
  (conversion nombre ↔ texte de la bibliothèque standard pour chaque morceau).
- **Interdit** : toute bibliothèque d'entiers (GMP, `math/big`, `BigInteger`, `num-bigint`,
  `std.math.big`…), la multiplication de Karatsuba ou par FFT, la multiplication complète
  (inutile ici), toute conversion décimale sous-quadratique (diviser pour régner), et des limbs de
  64 bits.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Les opérations ci-dessus, dans cet ordre.** Fibonacci échange les deux tableaux sans les
  copier.
- **Interdit** : la factorielle par découpage binaire, le doublement rapide de Fibonacci, et le
  calcul fait une seule fois pour les r tours.
- La sortie doit être identique à `expected.txt` et à celle de `rust-single`
  (`make check ALGO=bignums`).

#### A.1 bignums — écosystème, eco-single
Tous les programmes du tableau eco-single de bignums suivent **exactement** l'algorithme naïf
ci-dessous. Un nouveau programme de `eco-single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-eco-single`).

##### Algorithme

Quatre calculs sur des entiers multiprécision, chacun converti en texte décimal :

```
factorielle : f = 1 ; pour k de 2 à 6000 : f = f * k
              ligne "6000!: {nombre de chiffres} digits, sum {somme des chiffres}"
fibonacci   : a = 0 ; b = 1 ; répéter 100000 fois : (a, b) = (b, a + b)
              ligne "fib(100000): {nombre de chiffres} digits, last {20 derniers chiffres}"
racine de 2 : s = 2 * 10^2000 ; x = 14 * 10^999 (1,4) ; répéter 12 fois : x = (x + s / x) / 2
              ligne "sqrt(2): {t[0]}.{10 chiffres suivants} ... {20 derniers chiffres}", t = texte de x
e           : term = 10^1010 ; e = term ; pour k de 1 à 459 : term = term / k ; e = e + term
              e = e / 10^10 ; ligne "e: …" comme la racine de 2
(divisions entières tronquées)

main(r) : répéter r fois les quatre calculs ; afficher les quatre lignes du dernier tour, puis
          "digits: {somme, sur les r tours, des longueurs des quatre textes décimaux}"
```

Arguments : `r` en premier argument (1 si absent). Le tableau eco-single utilise la taille de
`bench-sizes.txt`.

Les anciens programmes calculaient la racine de 2 et e en décimaux à 1010 chiffres
(`BigDecimal`) ; seuls Java et Tenor en ont dans leur bibliothèque standard. Les versions
entières ci-dessus donnent exactement la même sortie (`expected.txt`).

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Les entiers multiprécision standard du langage** : `tenor.math.BigInteger` en Tenor,
  `std.math.big.int.Managed` en Zig, `math/big` en Go, `java.math.BigInteger` en Java,
  `System.Numerics.BigInteger` en C#. C n'en a pas : il appelle GMP (`mpz_t`), sa bibliothèque
  dominante. Rust n'en a pas non plus : il utilise `num-bigint`. Nim non plus : il
  utilise `bigints` (`stint`, à largeur fixe, ne fait pas ce travail, §6.2).
- **Les opérations ci-dessus, dans cet ordre** ; une multiplication ou une division par un petit
  entier peut passer par la fonction de la bibliothèque prévue pour cela (`mpz_mul_ui`…).
- **Interdit** : la factorielle par découpage binaire, le doublement rapide de Fibonacci, la
  conversion décimale écrite à la main, et le calcul fait une seule fois pour les r tours.
- La sortie doit être identique à `expected.txt` et à celle de `rust-eco-single`
  (`make check ALGO=bignums`).

### A.2 binarytrees

#### A.2 binarytrees — langage pur, single
Tous les programmes du tableau single de binarytrees suivent **exactement** l'algorithme naïf
ci-dessous. Le tableau compare donc les langages, leurs compilateurs et leur gestion de la mémoire
par défaut, pas des stratégies d'allocation. Un nouveau programme de `single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

```
Node = { left, right }                         -- deux références, rien d'autre

make(d) :  n = nouveau Node (une allocation)
           si d > 0 : n.left = make(d-1) ; n.right = make(d-1)    -- gauche puis droite
           sinon    : n.left = n.right = vide
           renvoyer n

check(n) : 1 si n.left est vide, sinon 1 + check(n.left) + check(n.right)

main(n) :
    minD = 4 ; maxD = max(minD + 2, n) ; stretch = maxD + 1
    t = make(stretch) ; afficher "stretch tree of depth {stretch}\t check: {check(t)}" ; libérer t
    longLived = make(maxD)
    pour d = minD, minD+2, …, maxD :
        it = 2^(maxD - d + minD) ; c = 0
        répéter it fois :  t = make(d) ; c = c + check(t) ; libérer t
        afficher "{it}\t trees of depth {d}\t check: {c}"
    afficher "long lived tree of depth {maxD}\t check: {check(longLived)}"
```

Arguments : `n` en premier argument (21 si absent). Le tableau single utilise la taille de
`bench-sizes.txt`.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Une allocation par nœud, avec la gestion de la mémoire par défaut du langage** :
  `malloc`/`free` en C, `Box` (l'allocateur global par défaut, donc le `malloc` système) en Rust,
  `std.heap.c_allocator` en Zig (le même `malloc`), `new` (le comptage de références du runtime)
  en Tenor. Un langage à ramasse-miettes garde son GC par défaut, sans réglage.
- **Chaque arbre est libéré dès qu'il a été vérifié, nœud par nœud.** Ce sont les `free` explicites,
  le `drop` récursif, ou la fin de la dernière référence.
- **Interdit** : les pools, arènes, régions, magasins de nœuds (tableaux indexés), allocateurs
  bump ou maison, la réutilisation de la mémoire d'un arbre pour le suivant, et un allocateur
  autre que celui par défaut (jemalloc, mimalloc…).
- Un nœud ne contient que ses deux enfants (pas d'allocateur ni de valeur en plus).
- La sortie doit être identique octet par octet à celle de `rust-single` (`make check ALGO=binarytrees`).

##### Pourquoi pas les pools et les arènes

Les programmes les plus rapides du Benchmarks Game allouent chaque arbre dans un pool (APR en C,
bumpalo en Rust) et le libèrent d'un coup. Ça va 5 à 8 fois plus vite que l'allocation par nœud,
mais on mesure alors la stratégie d'allocation choisie, pas le langage. Chaque langage en a une
différente (pool maison, arène, régions Tenor, tableau de nœuds), qui ne se compare pas d'un
langage à l'autre. Ces variantes ont leur place hors du tableau single.

#### A.2 binarytrees — langage pur, multi
Tous les programmes du tableau multi de binarytrees suivent **exactement** l'algorithme naïf
ci-dessous : l'algorithme du tableau single (section single du même algorithme), dont les arbres de chaque
profondeur sont partagés entre des threads. Un nouveau programme de `multi/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust`).

##### Algorithme

```
T = BENCH_CPU s'il contient un entier positif, sinon le nombre de processeurs logiques

main(n) :
    arbre d'étirement, puis longLived : comme le single, sur le thread principal
    pour d = minD, minD+2, …, maxD :
        it = 2^(maxD - d + minD)
        pour t de 0 à T-1, dans un nouveau thread :
            répéter it*(t+1)/T - it*t/T fois :  a = make(d) ; c_t = c_t + check(a) ; libérer a
        attendre la fin des T threads ; c = c_0 + … + c_{T-1}
        afficher "{it}\t trees of depth {d}\t check: {c}"
    afficher la ligne de longLived, comme le single
```

`make`, `check` et la libération sont ceux du single. Arguments : `n` en premier argument (21 si
absent). Le tableau multi utilise la taille de `bench-sizes.txt`.

##### Règles

Les règles du single s'appliquent toutes : une allocation par nœud avec la gestion de la mémoire
par défaut du langage (`malloc`, `Box`, `c_allocator`, ramasse-miettes, ORC, comptage de
références), le nœud avant ses enfants, chaque arbre libéré nœud par nœud ou laissé au
ramasse-miettes ; pas de pool, d'arène ni de région. Chaque arbre est construit, vérifié et
libéré par le même thread. En plus :

- **Les threads de la bibliothèque standard du langage**, créés puis attendus à chaque
  profondeur : `pthread_create`/`pthread_join` en C, `std::thread::scope` en Rust,
  `std.Thread.spawn`/`join` en Zig, `Thread` en Tenor, Java et C#, des goroutines et un
  `sync.WaitGroup` en Go, `std/typedthreads` en Nim.
- **Interdit** : les pools de threads et les bibliothèques de parallélisme (rayon, OpenMP,
  `Parallel.For`, `ExecutorService`…), le découpage dynamique, un allocateur
  par thread choisi par le programme, et tout réglage du ramasse-miettes.
- La sortie doit être identique à `expected.txt` et à celle de `rust-single`, pour toute valeur de
  BENCH_CPU (`make check ALGO=binarytrees`).

### A.3 fannkuchredux

#### A.3 fannkuchredux — langage pur, single
Tous les programmes du tableau single de fannkuchredux suivent **exactement** l'algorithme naïf
ci-dessous. Le tableau compare donc les langages et leurs compilateurs, pas des astuces
d'implémentation. Un nouveau programme de `single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

```
perm, perm1, count : tableaux de 16 entiers ; maxFlips = checksum = permCount = 0 ; r = n
perm1[i] = i pour i < n

boucle :
    tant que r != 1 :  count[r-1] = r ; r = r - 1
    perm = copie de perm1 (n éléments)

    flips = 0                                   -- retournements de la permutation
    tant que (k = perm[0]) != 0 :
        échanger perm[i] et perm[k-i] pour i de 0 à (k+1)/2 - 1
        flips = flips + 1
    maxFlips = max(maxFlips, flips)
    checksum = checksum + (flips si permCount est pair, sinon -flips)

    boucle :                                    -- permutation suivante (ordre de comptage)
        si r == n : afficher "{checksum}\nPfannkuchen({n}) = {maxFlips}\n" et terminer
        p0 = perm1[0] ; perm1[i] = perm1[i+1] pour i < r ; perm1[r] = p0
        count[r] = count[r] - 1
        si count[r] > 0 : sortir de cette boucle
        r = r + 1
    permCount = permCount + 1
```

Arguments : `n` en premier argument (11 si absent). Le tableau single utilise la taille de
`bench-sizes.txt`.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`, pas de découpage en blocs.
- **Toutes les permutations sont parcourues dans l'ordre de comptage ci-dessus**, une par une, y
  compris celles qui commencent par 0 (elles comptent 0 retournement).
- **Les retournements se font élément par élément** dans un tableau d'entiers (des `int`/`int32`).
- **Interdit** : les vecteurs explicites et les shuffles (SIMD, `@Vector`, `vector<…>`,
  intrinsics `pshufb`), une permutation rangée dans un entier (`u64`/`u128` par quartets ou
  octets), les tables de masques précalculées, le déroulement par cycles de permutations
  (paires ou groupes de 6), le calcul sans branche du signe ou de l'avancement, et le saut du
  premier retournement.
- Le compilateur garde les options communes du §7 (`-O3` sur la base x86-64, sans LTO)
  et peut vectoriser de lui-même ce qu'il veut.
- La sortie doit être identique octet par octet à celle de `rust-single` (`make check ALGO=fannkuchredux`).

##### Pourquoi pas les astuces

Les programmes rapides (C #6, Rust #6, Zig 2m, `src/` Tenor) rangent la permutation dans un
registre vectoriel et la retournent avec un `pshufb` et une table de masques. Certains déroulent
en plus les permutations par cycles de 6. Le gain va de 2 à 7 fois, mais chaque programme a ses
propres astuces : le tableau mesurerait le travail fourni pour chaque programme, pas les langages.
Ces variantes n'ont de place dans aucun tableau : le SIMD écrit à la main est interdit en langage
pur (§4) et le déroulage manuel n'est pas une feature du §5.4.

#### A.3 fannkuchredux — langage pur, multi
Tous les programmes du tableau multi de fannkuchredux suivent **exactement** l'algorithme naïf
ci-dessous : l'algorithme du tableau single (section single du même algorithme), dont les n! permutations sont
partagées entre des threads. Un nouveau programme de `multi/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust`).

##### Algorithme

Les permutations sont numérotées de 0 à n!-1 dans l'ordre où le générateur du single les produit.

```
T = BENCH_CPU s'il contient un entier positif, sinon le nombre de processeurs logiques

bloc(first, last) :                         -- permutations d'indice first … last-1
    si first >= last : renvoyer (0, 0)
    état du générateur à l'indice first (système factoriel) :
        perm1[i] = i pour i < n ; idx = first ; f = (n-1)!
        pour i de n-1 à 1 :
            d = idx / f ; idx = idx mod f
            count[i] = i + 1 - d
            répéter d fois : p0 = perm1[0] ; perm1[j] = perm1[j+1] pour j < i ; perm1[i] = p0
            f = f / i
        r = 1
    pour p de first à last-1 :
        flips de perm1, comme le single (copie dans perm, retournements élément par élément)
        maxFlips = max(maxFlips, flips)
        checksum = checksum + (flips si p est pair, sinon -flips)      -- p : indice global
        si p + 1 == last : renvoyer (checksum, maxFlips)
        permutation suivante : la boucle du single (rotation, count[r] - 1, r + 1)
        tant que r != 1 : count[r-1] = r ; r = r - 1

main(n) :
    pour t de 0 à T-1, dans un nouveau thread : bloc(n!*t/T, n!*(t+1)/T)
    attendre la fin des T threads
    checksum = somme des checksums ; maxFlips = maximum des maxFlips
    afficher "{checksum}\nPfannkuchen({n}) = {maxFlips}\n"
```

Arguments : `n` en premier argument (11 si absent). Le tableau multi utilise la taille de
`bench-sizes.txt`. Le checksum et les bornes des blocs sont calculés sur 64 bits : `n!*t`
dépasse un entier 32 bits signé dès n = 12 et t = 5.

##### Règles

Les règles de calcul du single s'appliquent toutes : la permutation copiée puis retournée élément
par élément, pas de vecteur, de table de mélange, d'entier compacté ni de déroulage. En plus :

- **Les threads de la bibliothèque standard du langage**, créés une fois puis attendus :
  `pthread_create`/`pthread_join` en C, `std::thread::scope` en Rust, `std.Thread.spawn`/`join`
  en Zig, `Thread` en Tenor, Java et C#, des goroutines et un `sync.WaitGroup` en Go,
  `std/typedthreads` en Nim.
- **Interdit** : les pools de threads et les bibliothèques de parallélisme (rayon, OpenMP,
  `Parallel.For`, `ExecutorService`…), le découpage dynamique (compteur
  atomique de blocs) et tout autre découpage que les T blocs contigus d'indices ci-dessus.
- La sortie doit être identique à `expected.txt` et à celle de `rust-single`, pour toute valeur de
  BENCH_CPU (`make check ALGO=fannkuchredux`).

### A.4 fasta

#### A.4 fasta — langage pur, single
Tous les programmes du tableau single de fasta suivent **exactement** l'algorithme naïf
ci-dessous. Le tableau compare donc les langages, leurs compilateurs et leur bibliothèque
d'entrées-sorties, pas des astuces d'implémentation. Un nouveau programme `-single` doit s'y
conformer.

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

```
IM = 139968, IA = 3877, IC = 29573, seed = 42 (entiers non signés 32 bits)

random() :  seed = (seed * IA + IC) % IM ; renvoyer seed / IM      -- division en flottant 64 bits

repeat(en-tête, count) :              -- la séquence ALU répétée, en lignes de 60
    écrire l'en-tête ; pos = 0
    tant que count > 0 :
        n = min(count, 60)
        ligne[i] = ALU[pos], pos = pos + 1 (revient à 0 au bout de ALU), pour i < n
        ligne[n] = '\n' ; écrire les n + 1 octets de la ligne ; count = count - n

random_fasta(en-tête, symboles, probabilités, count) :
    cumul[i] = p[0] + … + p[i]         -- sommés dans l'ordre, en flottant 64 bits
    écrire l'en-tête
    tant que count > 0 :
        n = min(count, 60)
        pour i < n :
            r = random() ; j = 0
            tant que j < k-1 et r >= cumul[j] : j = j + 1
            ligne[i] = symboles[j]
        ligne[n] = '\n' ; écrire les n + 1 octets de la ligne ; count = count - n

main(n) :
    repeat(">ONE Homo sapiens alu\n", 2n)
    random_fasta(">TWO IUB ambiguity codes\n", "acgtBDHKMNRSVWY", IUB, 3n)
    random_fasta(">THREE Homo sapiens frequency\n", "acgt", HOMO, 5n)   -- même générateur, qui continue
```

Les données, identiques dans tous les langages (ALU : ces lignes mises bout à bout, 287
nucléotides) :

```
ALU  = GGCCGGGCGCGGTGGCTCACGCCTGTAATCCCAGCACTTTGG
       GAGGCCGAGGCGGGCGGATCACCTGAGGTCAGGAGTTCGAGA
       CCAGCCTGGCCAACATGGTGAAACCCCGTCTCTACTAAAAAT
       ACAAAAATTAGCCGGGCGTGGTGGCGCGCGCCTGTAATCCCA
       GCTACTCGGGAGGCTGAGGCAGGAGAATCGCTTGAACCCGGG
       AGGCGGAGGTTGCAGTGAGCCGAGATCGCGCCACTGCACTCC
       AGCCTGGGCGACAGAGCGAGACTCCGTCTCAAAAA
IUB  = 0.27, 0.12, 0.12, 0.27, puis 0.02 onze fois       -- pour "acgtBDHKMNRSVWY"
HOMO = 0.3029549426680, 0.1979883004921, 0.1975473066391, 0.3015094502008   -- pour "acgt"
```

Arguments : `n` en premier argument (1000 si absent). Le tableau single utilise la taille de `bench-sizes.txt`.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Un seul générateur, avancé d'un pas par nucléotide**, dans l'ordre de la sortie.
- **La recherche du symbole est linéaire et s'arrête au premier cumul qui dépasse `r`.**
- **La sortie passe par l'écrivain tamponné standard du langage, avec sa taille par défaut, et
  une écriture par ligne** : `stdout` de la libc en C et en Nim, `BufWriter` en Rust,
  `bufio.Writer` en Go, `BufferedOutputStream` en Java, `BufferedStream` en C#, `System.out` en
  Tenor. Zig n'a pas de taille par défaut : il utilise le tampon de 64 KiB du bloc de
  compatibilité Zig 0.17.
- **Interdit** : les tables de sélection précalculées (une entrée par valeur du générateur), les
  seuils entiers à la place des comparaisons flottantes, le générateur sur plusieurs voies ou avec
  saut en avant (jump-ahead), la recherche sans branche, le déroulement de la ligne, la sortie
  préparée par gros blocs, et les écritures directes sur le descripteur sans tampon standard.
- La sortie doit être identique octet par octet à celle de `rust-single` (`make check ALGO=fasta`).

##### Pourquoi pas les astuces

Les programmes rapides précalculent le symbole de chacune des 139 968 valeurs du générateur (C #3),
ou font avancer 12 générateurs en parallèle avec un saut en avant exact (les variantes « jump »).
Ils sont plusieurs fois plus rapides, mais ils mesurent ces astuces et pas les langages. Ces
variantes, multithread comprises (`*-jump`, `tenor-threads*`, `rust-7`, `rust-9`…), n'ont de place
dans aucun tableau : la table précalculée et le saut en avant changent le travail (§5.4).

#### A.4 fasta — langage pur, multi
Tous les programmes du tableau multi de fasta suivent **exactement** l'algorithme naïf ci-dessous :
l'algorithme du tableau single (section single du même algorithme), dont le choix des nucléotides est partagé
entre des threads, bloc par bloc. Un nouveau programme de `multi/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust`).

##### Algorithme

Le générateur pseudo-aléatoire est séquentiel : chaque valeur dépend de la précédente. Seul le
choix des nucléotides (la recherche linéaire dans les probabilités cumulées) est donc partagé.

```
T = BENCH_CPU s'il contient un entier positif, sinon le nombre de processeurs logiques
B = 16384 lignes de 60 nucléotides par bloc     -- environ 200 blocs à la taille du tableau : la
                                                 -- création des threads reste petite devant un bloc

repeat(en-tête, count) : comme le single, sur le thread principal

random_fasta(en-tête, symboles, probabilités, count) :
    cumul et en-tête : comme le single
    tant que count > 0 :
        m = min(count, 60 * B) ; L = (m + 59) / 60 lignes
        r[i] = random() pour i < m                       -- thread principal, dans l'ordre
        pour t de 0 à T-1, dans un nouveau thread :
            lignes l de L*t/T (inclus) à L*(t+1)/T (exclu) :
                ses nucléotides (60, ou moins pour la dernière) : recherche linéaire du single sur r
                rangés dans le tampon du bloc à l'octet 61*l, suivis de '\n'
        attendre la fin des T threads
        écrire les m + L octets du bloc ; count = count - m

main(n) : comme le single
```

Arguments : `n` en premier argument (1000 si absent). Le tableau multi utilise la taille de
`bench-sizes.txt`.

##### Règles

Les règles de calcul du single s'appliquent toutes : un pas du générateur par nucléotide, une
recherche linéaire par nucléotide dans les probabilités cumulées, pas de table précalculée des
139 968 valeurs, pas de saut en avant du générateur. La sortie passe par l'écrivain tamponné du
single, avec une écriture par bloc (ses m + L octets) au lieu d'une par ligne. En plus :

- **Les threads de la bibliothèque standard du langage**, créés puis attendus à chaque bloc :
  `pthread_create`/`pthread_join` en C, `std::thread::scope` en Rust, `std.Thread.spawn`/`join`
  en Zig, `Thread` en Tenor, Java et C#, des goroutines et un `sync.WaitGroup` en Go,
  `std/typedthreads` en Nim.
- **Interdit** : les pools de threads et les bibliothèques de parallélisme, plusieurs générateurs
  (un par thread, avec saut en avant), un pipeline (générateur, convertisseurs et écrivain qui
  tournent en même temps) et tout autre découpage que les T blocs contigus de lignes ci-dessus.
- La sortie doit être identique à `expected.txt` et à celle de `rust-single`, pour toute valeur de
  BENCH_CPU (`make check ALGO=fasta`).

### A.5 jsonparse

#### A.5 jsonparse — langage pur, single
Tous les programmes du tableau single de jsonparse suivent **exactement** l'algorithme naïf
ci-dessous, en langage pur : le texte JSON est écrit par le programme et analysé par un analyseur
écrit à la main, sans bibliothèque JSON. Un nouveau programme de `single/` doit s'y conformer.
La version avec la bibliothèque JSON de chaque langage est dans `eco-single/`.

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

```
texte = écrire(n)                                  -- une fois, JSON compact UTF-8
répéter 10 fois :
    arbre = analyser(texte)                        -- arbre de nœuds, voir « Structure imposée »
    parcours récursif de l'arbre :
        objet  : objects + 1 ; pour chaque membre : stringBytes + octets de la clé ; visiter la valeur
        tableau: arrays + 1 ; visiter chaque élément
        chaîne : strings + 1 ; stringBytes + octets
        entier : integers + valeur
        réel   : quarters + tronqué(valeur * 4)
        true   : trues + 1
    libérer l'arbre                                -- free nœud par nœud, drop, ou ramasse-miettes
afficher "bytes=… objects=… arrays=… strings=… stringBytes=… trues=… integers=… quarters=…"
(compteurs cumulés sur les 10 parcours, bytes compris : octets des 10 analyses)
```

Le document de n enregistrements est celui de `eco-single/` :

```
{"count": n, "records": [record(0), …, record(n-1)]}
record(i) = {"active": r % 2 == 0, "big": (r % 1000000007) * 1000, "id": i,
             "name": "user-" + r % 1000000, "nested": {"depth": {"value": i % 1000}},
             "note": i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i,
             "scores": [(2 * (r % 200000) + 1) / 4.0, quatre fois],
             "tags": ["t" + r % 50, (r % 4) fois]}
```

Chaque r est un nouveau tirage, dans l'ordre d'écriture (le nombre de tags avant les tags), du générateur
`état = état × 6364136223846793005 + 1442695040888963407` (mod 2^64, état initial 42),
`r = état >> 33`.

Le programme écrit lui-même ce document en JSON compact, dans l'ordre ci-dessus (membres dans
l'ordre alphabétique, aucun espace), dans un tampon d'octets : ce sont exactement les octets
qu'écrivent les bibliothèques de `eco-single/` (`bytes=` identique). Les chaînes passent par une
fonction d'échappement (`\"`, `\\`, `\n`, `\r`, `\t`, `\u00XX` pour les autres caractères de
contrôle). La conversion nombre → texte est de la plomberie (bibliothèque standard), sous la
forme la plus courte : les réels sont des quarts exacts jamais entiers (`12345.75`).

Arguments : `n` en premier argument (1000 si absent). Le tableau single utilise la taille de
`bench-sizes.txt`.

##### Structure imposée

- **Un analyseur à descente récursive écrit à la main**, sur les octets UTF-8 du texte : une
  fonction par valeur (objet, tableau, chaîne, nombre, littéral), blancs JSON sautés. Une erreur
  de syntaxe, un entier hors de l'int64 ou une demi-paire de substitution isolée arrête le
  programme, avec un message sur la sortie d'erreur et un code de sortie non nul. Le document n'en
  contient pas, mais ces contrôles font partie du travail.
- **Un arbre de nœuds alloués un par un** avec l'allocation par défaut du langage (`malloc` en C,
  `Box` en Rust, `std.heap.c_allocator` en Zig, `ref object` en Nim, un objet par nœud ailleurs).
  Un nœud porte son genre : objet, tableau, chaîne, entier, réel, true, false, null (union
  étiquetée : `union` + genre en C, `enum` en Rust, `union(enum)` en Zig, objet à variantes en
  Nim ; type dynamique du nœud en Go ; classe de base avec un champ genre en Java et C#).
- **Objet** : liste ordonnée de paires (clé, nœud valeur), dans l'ordre du texte, **sans table
  de hachage**. **Tableau** : liste dynamique de nœuds. Ces listes sont le tableau dynamique de
  base du langage (`realloc` doublé en C, `Vec`, `std.ArrayList`, `seq`, slice, `ArrayList`,
  `List<T>`).
- **Paire** : seuls les nœuds sont alloués un par un. La paire (clé, nœud) est une valeur rangée
  dans la liste elle-même, comme le tuple d'un `Vec` en Rust : `struct` en C, Zig, Go, C# et
  Tenor, `object` en Nim. Java, sans type valeur, en fait un objet (`record`). Ce `struct` fait
  partie de la structure imposée, pas de la famille 3 du §5.4.
- **Chaîne** (et clé) : décodée dans un tampon propre au nœud (octets UTF-8), échappements
  compris : `\" \\ \/ \b \f \n \r \t` et `\uXXXX`, paires de substitution réunies, encodé en
  UTF-8. Le tampon est alloué à la longueur brute (le décodé n'est jamais plus long).
- **Nombre** : sans `.`, `e` ni `E`, un entier int64 accumulé chiffre par chiffre ; sinon un réel
  converti par la fonction standard texte → double (`strtod`, `str::parse::<f64>`,
  `std.fmt.parseFloat`, `strconv.ParseFloat`, `Double.parseDouble`, `double.Parse`,
  `parseFloat`), qui est de la plomberie.
- Le parcours est celui de `eco-single/`, récursif, sur l'arbre complet.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Pas de bibliothèque JSON** ni de bibliothèque tierce.
- **Interdit** : l'analyse paresseuse ou à la demande (chaînes ou nombres laissés bruts dans le
  texte, nœuds qui pointent dans le texte), le parcours pendant l'analyse, la réutilisation de
  l'arbre ou de ses nœuds d'un tour au suivant, le SIMD écrit à la main, les arènes, pools,
  régions et nœuds rangés dans un tableau désignés par des indices (allocation par défaut du
  langage seulement).
- La sortie doit être identique à `expected.txt` et à celle de `rust-single`
  (`make check ALGO=jsonparse`).

#### A.5 jsonparse — écosystème, eco-single
Tous les programmes du tableau eco-single de jsonparse suivent **exactement** l'algorithme naïf
ci-dessous. Un nouveau programme de `eco-single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-eco-single`).

##### Algorithme

```
texte = écrire(construire(n))                     -- une fois, forme compacte UTF-8
répéter 10 fois :
    arbre = analyser(texte)                        -- arbre générique, ou valeurs typées (§6.1)
    parcours récursif de l'arbre :
        objet  : objects + 1 ; pour chaque membre : stringBytes + octets du nom ; visiter la valeur
        tableau: arrays + 1 ; visiter chaque élément
        chaîne : strings + 1 ; stringBytes + octets
        entier : integers + valeur
        réel   : quarters + tronqué(valeur * 4)
        true   : trues + 1
afficher "bytes=… objects=… arrays=… strings=… stringBytes=… trues=… integers=… quarters=…"
(compteurs cumulés sur les 10 parcours, bytes compris : octets des 10 analyses)
```

Le document de n enregistrements est le même dans tous les langages :

```
{"count": n, "records": [record(0), …, record(n-1)]}
record(i) = {"active": r % 2 == 0, "big": (r % 1000000007) * 1000, "id": i,
             "name": "user-" + r % 1000000, "nested": {"depth": {"value": i % 1000}},
             "note": i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i,
             "scores": [(2 * (r % 200000) + 1) / 4.0, quatre fois],
             "tags": ["t" + r % 50, (r % 4) fois]}
```

Chaque r est un nouveau tirage, dans l'ordre d'écriture (le nombre de tags avant les tags), du générateur
`état = état × 6364136223846793005 + 1442695040888963407` (mod 2^64, état initial 42),
`r = état >> 33`. Les membres sont insérés dans l'ordre alphabétique et les fractions ne sont
jamais entières : toutes les bibliothèques écrivent le même texte compact. C# y passe l'encodeur
`JavaScriptEncoder.UnsafeRelaxedJsonEscaping`, seule option permise hors des valeurs par défaut
(§6.1) : par défaut, `System.Text.Json` écrit un guillemet `\u0022`, et le texte changerait.

Arguments : `n` en premier argument (1000 si absent). Le tableau eco-single utilise la taille de
`bench-sizes.txt`.

##### Règles

- **La bibliothèque JSON de l'échelle du §6.2, avec son API habituelle** : un arbre générique
  ou, quand la bibliothèque la propose, la désérialisation typée vers des types qui reproduisent
  le document (§6.1) ; le parcours visite alors les champs dans l'ordre du document, et le nom
  d'un membre est celui de son champ. Les chaînes y sont possédées, copiées hors du texte comme
  dans un arbre générique : pas de `&str` ni de `Cow<str>` en Rust, `.allocate = .alloc_always`
  en Zig. Bibliothèques : `tenor.json` en
  Tenor, `std.json` en Zig, `encoding/json` en Go, `System.Text.Json` en C#, `std/json` en Nim,
  `serde_json` en Rust. C et Java, sans bibliothèque JSON dominante, ont un programme par
  bibliothèque (§6.2) : json-glib, Jansson et json-c en C, avec leur arbre générique, Jackson et
  Gson en Java ; leur cellule est la moyenne géométrique de leurs temps (§10).
- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Interdit** : l'analyse paresseuse ou à la demande (SAX, pull, `RawMessage`), le parcours
  pendant l'analyse, la réutilisation de l'arbre d'un tour au suivant, les analyseurs SIMD hors
  de la bibliothèque standard, et la génération de code par un outil à part (`go generate`). Les
  générateurs de source de C# (`JsonSerializerContext`) tournent dans le compilateur, comme la
  dérivation de serde en Rust : ils sont permis.
- La sortie doit être identique à `expected.txt` et à celle de `rust-eco-single`
  (`make check ALGO=jsonparse`).

### A.6 jsonserialize

#### A.6 jsonserialize — langage pur, single
Tous les programmes du tableau single de jsonserialize suivent **exactement** l'algorithme naïf
ci-dessous, avec l'arbre, le sérialiseur et le CRC-32 **écrits dans le programme**. Un nouveau
programme de `single/` doit s'y conformer. La version avec la bibliothèque JSON du langage est
dans `eco-single/`.

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

```
répéter 10 fois :
    arbre = construire(n)                          -- arbre de nœuds écrit dans le programme
    texte = écrire(arbre)                          -- sérialiseur récursif, forme compacte UTF-8
afficher "bytes={octets des 10 textes} crc32={CRC-32 IEEE du dernier texte}"
```

Le document de n enregistrements est celui de l'eco-single, le même dans tous les langages :

```
{"count": n, "records": [record(0), …, record(n-1)]}
record(i) = {"active": r % 2 == 0, "big": (r % 1000000007) * 1000, "id": i,
             "name": "user-" + r % 1000000, "nested": {"depth": {"value": i % 1000}},
             "note": i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i,
             "scores": [(2 * (r % 200000) + 1) / 4.0, quatre fois],
             "tags": ["t" + r % 50, (r % 4) fois]}
```

Chaque r est un nouveau tirage, dans l'ordre d'écriture (le nombre de tags avant les tags), du générateur
`état = état × 6364136223846793005 + 1442695040888963407` (mod 2^64, état initial 42 à chaque
construction), `r = état >> 33`. Les membres sont insérés dans l'ordre alphabétique.

Arguments : `n` en premier argument (1000 si absent). Le tableau single utilise la taille de
`bench-sizes.txt`.

##### Structure imposée (identique dans tous les langages)

- **L'arbre** : un type nœud qui porte son genre (booléen, entier 64 bits, flottant 64 bits,
  chaîne, tableau, objet) ; **chaque nœud est alloué un par un** par l'allocation par défaut du
  langage (`malloc`, `Box`, `new`, `allocator.create`, le ramasse-miettes).
  - Un **objet** est une liste dynamique ordonnée de paires (clé, nœud), dans l'ordre
    d'insertion, **sans table de hachage**. Les clés sont les chaînes constantes du programme.
    La paire est une valeur rangée dans la liste, pas un nœud : `struct` en C, Zig, Go, C# et
    Tenor, tuple en Rust, `object` en Nim ; Java, sans type valeur, en fait un objet. Comme pour
    jsonparse (A.5), ce `struct` fait partie de la structure imposée, pas de la famille 3 du §5.4.
  - Un **tableau** est une liste dynamique de nœuds.
  - Les listes dynamiques (du langage ou de sa bibliothèque standard : `Vec`, `ArrayList`,
    `List`, `seq`, slice, ou `realloc` doublé) naissent vides et grandissent à l'ajout.
  - Les chaînes construites (`"user-…"`, `"note …"`, `"t…"`) sont des chaînes du langage créées
    pour le nœud ; la note constante peut être le littéral du programme.
- **Le sérialiseur** : une fonction récursive écrite à la main qui parcourt l'arbre et écrit
  dans un **tampon d'octets qui grandit** (créé vide à chaque round), sans espace : `{`, `}`,
  `[`, `]`, `,`, `:`, `true`/`false`.
  - L'**échappement des chaînes** est écrit à la main : `"` → `\"`, `\` → `\\`, saut de ligne
    → `\n`, retour chariot → `\r`, tabulation → `\t`, autre octet sous 0x20 → `\u00xx`
    (minuscules), le reste tel quel. Ce sont les octets de l'eco-single.
  - La **conversion nombre → texte** passe par la fonction générale de la bibliothèque standard
    (plomberie) et donne exactement les octets de l'eco-single : un entier en décimal, un
    flottant par son texte le plus court qui relit le même double, sans exposant (les fractions
    sont des multiples impairs de 0,25 sous 100 000 : `12345.75`, `0.25`). C, sans fonction du
    texte le plus court, prend `%.17g`, qui donne ici les mêmes octets. Un formateur écrit pour
    ces valeurs (partie entière, puis `.25`, `.5` ou `.75`) est interdit : il ferait moins de
    travail que la conversion générale des autres langages.
- **Le CRC-32 (IEEE)** est le cœur au même titre : une table de 256 entrées calculée dans le
  programme (polynôme réfléchi `0xEDB88320`), puis la même boucle partout :

  ```
  crc = 0xFFFFFFFF
  pour chaque octet o : crc = table[(crc ^ o) & 0xFF] ^ (crc >> 8)
  crc32 = crc ^ 0xFFFFFFFF
  ```

##### Règles

- **Langage pur** : pas de bibliothèque JSON, pas de CRC de la bibliothèque standard
  (`hash/crc32`, `java.util.zip`, `std.hash.Crc32`…), aucune bibliothèque tierce.
- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Interdit** : l'écriture directe du texte sans arbre, les sérialiseurs générés à la
  compilation ou par réflexion, la réutilisation de l'arbre ou du texte d'un round au suivant,
  une arène ou un pool (nœuds rangés dans un tableau et désignés par des indices compris), une
  capacité réservée d'avance (listes ou tampon dimensionnés d'après n).
- La sortie doit être identique à `expected.txt` et à celle de `rust-single`
  (`make check ALGO=jsonserialize`).

#### A.6 jsonserialize — écosystème, eco-single
Tous les programmes du tableau eco-single de jsonserialize suivent **exactement** l'algorithme naïf
ci-dessous. Un nouveau programme de `eco-single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-eco-single`).

##### Algorithme

```
répéter 10 fois :
    arbre = construire(n)                          -- arbre générique, ou valeurs typées (§6.1)
    texte = écrire(arbre)                          -- forme compacte UTF-8
afficher "bytes={octets des 10 textes} crc32={CRC-32 IEEE du dernier texte}"
```

Le document de n enregistrements est le même dans tous les langages :

```
{"count": n, "records": [record(0), …, record(n-1)]}
record(i) = {"active": r % 2 == 0, "big": (r % 1000000007) * 1000, "id": i,
             "name": "user-" + r % 1000000, "nested": {"depth": {"value": i % 1000}},
             "note": i % 16 == 0 ? "line\n\"quoted\"\\end" : "note " + i,
             "scores": [(2 * (r % 200000) + 1) / 4.0, quatre fois],
             "tags": ["t" + r % 50, (r % 4) fois]}
```

Chaque r est un nouveau tirage, dans l'ordre d'écriture (le nombre de tags avant les tags), du générateur
`état = état × 6364136223846793005 + 1442695040888963407` (mod 2^64, état initial 42 à chaque
construction), `r = état >> 33`. Les membres sont insérés dans l'ordre alphabétique et les fractions ne sont
jamais entières : toutes les bibliothèques écrivent le même texte compact. C# y passe l'encodeur
`JavaScriptEncoder.UnsafeRelaxedJsonEscaping`, seule option permise hors des valeurs par défaut
(§6.1) : par défaut, `System.Text.Json` écrit un guillemet `\u0022`, et le texte changerait.

Arguments : `n` en premier argument (1000 si absent). Le tableau eco-single utilise la taille de
`bench-sizes.txt`.

##### Règles

- **La bibliothèque JSON de l'échelle du §6.2, avec son API habituelle** : un arbre générique
  ou, quand la bibliothèque la propose, la sérialisation de valeurs typées qui reproduisent le
  document (§6.1), champs déclarés dans l'ordre alphabétique. Bibliothèques : `tenor.json` en
  Tenor, `std.json` en Zig, `encoding/json` en Go, `System.Text.Json` en C#, `std/json` en Nim,
  `serde_json` en Rust. C et Java, sans bibliothèque JSON dominante, ont un programme par
  bibliothèque (§6.2) : json-glib, Jansson et json-c en C, avec leur arbre générique, Jackson et
  Gson en Java ; leur cellule est la moyenne géométrique de leurs temps (§10).
- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Le CRC-32 du single**, dans tous les langages : la table de 256 entrées calculée dans le
  programme, puis la même boucle. Il vérifie la sortie et n'est pas du JSON ; celui des
  bibliothèques standard va d'une boucle simple à des instructions dédiées, un écart sans rapport
  avec la bibliothèque JSON.
- **Interdit** : l'écriture du texte sans la bibliothèque, la génération de code par un outil à
  part (`go generate`), la réutilisation de l'arbre, des valeurs ou du texte d'un tour au suivant.
  Les générateurs de source de C# (`JsonSerializerContext`) tournent dans le compilateur, comme la
  dérivation de serde en Rust : ils sont permis, comme en jsonparse.
- La sortie doit être identique à `expected.txt` et à celle de `rust-eco-single`
  (`make check ALGO=jsonserialize`).

### A.7 knucleotide

#### A.7 knucleotide — langage pur, single
Tous les programmes du tableau single de knucleotide suivent **exactement** l'algorithme naïf
ci-dessous, avec la table de hachage décrite plus bas, écrite dans le programme. Un nouveau
programme de `single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

```
code(A) = 0, code(C) = 1, code(G) = 2, code(T) = 3

compter(seq, k, first, last, table) :           -- positions first … last-1
    pour i de first à last-1 :
        clé = 0 ; pour j de 0 à k-1 : clé = clé * 4 + seq[i+j]           -- entier 64 bits
        ajouter(table, clé, 1)

table_de(seq, k) : table vide ; compter(seq, k, 0, len - k + 1, table)

fréquences(k) :
    table = table_de(seq, k) ; total = len - k + 1
    entrées triées par compte décroissant, puis par clé croissante (= ordre alphabétique)
    pour chacune : "{k-mer} {(100 * compte) / total, en flottant 64 bits, %.3f}\n"
    puis "\n"

main :
    lire toute l'entrée standard ; seq = les lignes qui suivent la ligne commençant par ">THREE",
    jusqu'à la ligne suivante commençant par '>' ou la fin, sans '\n', chaque lettre convertie une
    seule fois par code(), minuscule ou majuscule : seq est un tableau d'octets 0 à 3
    fréquences(1) ; fréquences(2)
    pour m dans GGT, GGTA, GGTATT, GGTATTTTAATT, GGTATTTTAATTTATAGT :
        table = table_de(seq, longueur de m) ; afficher "{chercher(table, clé de m)}\t{m}\t{nombre de clés de table}\n"
```

##### Structure de données imposée : la table de hachage

Identique dans tous les langages, écrite dans le programme :

```
table : clés[]  (entiers 64 bits non signés), comptes[] (entiers 32 bits non signés),
        deux tableaux de même capacité C = 2^bits ; une case est vide quand son compte est 0
        capacité initiale : 1024 (bits = 10) ; taille = nombre de cases occupées

case(clé) = (clé * 0x9E3779B97F4A7C15) >> (64 - bits)        -- produit modulo 2^64

ajouter(table, clé, n) :
    i = case(clé)
    tant que comptes[i] ≠ 0 :
        si clés[i] = clé : comptes[i] += n ; fin
        i = (i + 1) mod C                                       -- sondage linéaire
    clés[i] = clé ; comptes[i] = n ; taille += 1
    si 2 * taille > C :                                         -- plus qu'à moitié pleine
        nouvelle table de capacité 2C ; y ajouter chaque case occupée de l'ancienne, dans l'ordre
        des cases ; l'ancienne est libérée

chercher(table, clé) : même sondage depuis case(clé) ; le compte trouvé, ou 0 à la première
case vide

entrées : les cases occupées, dans l'ordre des cases (puis triées, voir fréquences)
```

Java n'a pas d'entier non signé : `long` et `int` (les clés tiennent sur 36 bits, les comptes
restent sous 2^31).

Entrée : la sortie de fasta, sur l'entrée standard. Le tableau single utilise la taille de
`bench-sizes.txt`.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **La table ci-dessus**, écrite dans le programme : ni la table de hachage de la bibliothèque
  standard, ni une bibliothèque tierce.
- **Une table complète par longueur k**, y compris pour les cinq motifs (on ne compte pas
  seulement le motif cherché), et **la clé recalculée par une boucle de k** à chaque position,
  sur les codes déjà convertis : la conversion d'une lettre (`switch`, comparaisons ou table) n'est
  faite qu'une fois, à la lecture, pour que la boucle de k ne mesure pas sa forme.
- **Interdit** : la clé glissante (décalage et masque), les tableaux de comptes indexés
  directement par la clé à la place de la table, toute autre fonction de hachage, une autre
  capacité initiale, un autre seuil d'agrandissement ou un autre sondage.
- La bibliothèque standard reste permise pour la plomberie : lecture, écriture tamponnée,
  allocation, tri des entrées, conversion nombre ↔ texte.
- La sortie doit être identique à `expected.txt` et à celle de `rust-single`
  (`make check ALGO=knucleotide`).

#### A.7 knucleotide — langage pur, multi
Tous les programmes du tableau multi de knucleotide suivent **exactement** l'algorithme naïf
ci-dessous : l'algorithme du tableau single (section single du même algorithme), avec sa table de hachage
écrite dans le programme, dont le comptage de chaque longueur k est partagé entre des threads.
Un nouveau programme de `multi/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust`).

##### Algorithme

```
T = BENCH_CPU s'il contient un entier positif, sinon le nombre de processeurs logiques

table_de(seq, k) :
    P = len - k + 1 positions
    pour t de 0 à T-1, dans un nouveau thread :
        table[t] = table vide (capacité 1024) ; compter(seq, k, P*t/T, P*(t+1)/T, table[t])
    attendre la fin des T threads
    pour t de 1 à T-1 : pour chaque case occupée de table[t], dans l'ordre des cases :
        ajouter(table[0], clé, compte)
    renvoyer table[0]

compter, ajouter, chercher, fréquences, main : comme le single
```

Entrée : la sortie de fasta, sur l'entrée standard. Le tableau multi utilise la taille de
`bench-sizes.txt`.

##### Règles

Les règles du single s'appliquent toutes : une table par thread, celle qu'impose
la section single du même algorithme (adressage ouvert, clés 64 bits et comptes 32 bits dans deux tableaux,
capacité initiale 1024, hachage multiplicatif, sondage linéaire, doublée quand elle est plus qu'à
moitié pleine). En plus :

- **Les threads de la bibliothèque standard du langage**, créés puis attendus pour chaque
  longueur k : `pthread_create`/`pthread_join` en C, `std::thread::scope` en Rust,
  `std.Thread.spawn`/`join` en Zig, `Thread` en Tenor, Java et C#, des goroutines et un
  `sync.WaitGroup` en Go, `std/typedthreads` en Nim.
- **Interdit** : les pools de threads, les tables partagées ou concurrentes, une longueur k par
  thread, et tout autre découpage que les T blocs contigus de positions ci-dessus.
- La sortie doit être identique à `expected.txt` et à celle de `rust-single`, pour toute valeur de
  BENCH_CPU (`make check ALGO=knucleotide`).

#### A.7 knucleotide — écosystème, eco-single
Tous les programmes du tableau eco-single de knucleotide suivent **exactement** l'algorithme naïf
ci-dessous. Un nouveau programme de `eco-single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-eco-single`).

##### Algorithme

```
code(A) = 0, code(C) = 1, code(G) = 2, code(T) = 3

compter(seq, k, first, last, table) :           -- positions first … last-1
    pour i de first à last-1 :
        clé = 0 ; pour j de 0 à k-1 : clé = clé * 4 + seq[i+j]           -- entier 64 bits
        table[clé] = table[clé] + 1                                        -- 0 si absente

table_de(seq, k) : table vide ; compter(seq, k, 0, len - k + 1, table)

fréquences(k) :
    table = table_de(seq, k) ; total = len - k + 1
    entrées triées par compte décroissant, puis par clé croissante (= ordre alphabétique)
    pour chacune : "{k-mer} {(100 * compte) / total, en flottant 64 bits, %.3f}\n"
    puis "\n"

main :
    lire toute l'entrée standard ; seq = les lignes qui suivent la ligne commençant par ">THREE",
    jusqu'à la ligne suivante commençant par '>' ou la fin, sans '\n', chaque lettre convertie une
    seule fois par code(), minuscule ou majuscule : seq est un tableau d'octets 0 à 3
    fréquences(1) ; fréquences(2)
    pour m dans GGT, GGTA, GGTATT, GGTATTTTAATT, GGTATTTTAATTTATAGT :
        table = table_de(seq, longueur de m) ; afficher "{table[clé de m] ou 0}\t{m}\t{nombre de clés de table}\n"
```

Entrée : la sortie de fasta, sur l'entrée standard. Le tableau eco-single utilise la taille de
`bench-sizes.txt`.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **La table de hachage standard du langage**, avec son hachage par défaut :
  `std::collections::HashMap` en Rust, `std.AutoHashMap` en Zig, `tenor.util.HashMap` en Tenor,
  `map` en Go, `HashMap<Long, Integer>` en Java, `Dictionary<long, int>` en C# et `Table` en Nim.
  C n'en a pas (`hsearch` de POSIX ne garde qu'une table, sans parcours) : uthash, sa table
  dominante (§6.4), avec son hachage par défaut et une clé de 64 bits (`HASH_ADD`, `HASH_FIND`,
  `HASH_ITER`), en-tête `uthash.h`.
- **Une table complète par longueur k**, y compris pour les cinq motifs (on ne compte pas
  seulement le motif cherché), et **la clé recalculée par une boucle de k** à chaque position,
  sur les codes déjà convertis : la conversion d'une lettre (`switch`, comparaisons ou table) n'est
  faite qu'une fois, à la lecture, pour que la boucle de k ne mesure pas sa forme.
- **Interdit** : la clé glissante (décalage et masque), les tableaux de comptes indexés
  directement par la clé à la place de la table de hachage, les tables spécialisées ou les
  fonctions de hachage choisies pour le benchmark.
- La sortie doit être identique à `expected.txt` et à celle de `rust-eco-single`
  (`make check ALGO=knucleotide`).

### A.8 mandelbrot

#### A.8 mandelbrot — langage pur, single
Tous les programmes du tableau single de mandelbrot suivent **exactement** l'algorithme naïf
ci-dessous. Le tableau compare donc les langages et leurs compilateurs, pas des astuces
d'implémentation. Un nouveau programme de `single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

```
n = taille de l'image ; octets par ligne = (n + 7) / 8 ; inv = 2.0 / n
écrire "P4\n{n} {n}\n"
pour y de 0 à n-1 :
    ci = y * inv - 1.0
    ligne = octets à 0
    pour x de 0 à n-1 :
        cr = x * inv - 1.5
        zr = zi = tr = ti = 0.0 ; i = 0
        tant que i < 50 et tr + ti <= 4.0 :
            zi = 2.0 * zr * zi + ci
            zr = tr - ti + cr
            tr = zr * zr
            ti = zi * zi
            i = i + 1
        si tr + ti <= 4.0 : mettre à 1 le bit 7 - (x mod 8) de ligne[x / 8]   -- pixel le plus à gauche = bit de poids fort
    écrire la ligne
```

Arguments : `n` en premier argument (200 si absent). Le tableau single utilise la taille de
`bench-sizes.txt`. `n` n'a pas besoin d'être un multiple de 8 : les bits restants du
dernier octet d'une ligne valent 0.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Chaque pixel est calculé seul, en flottant 64 bits scalaire, avec le test d'échappement après
  chaque itération.** Les coordonnées sont `x * inv - 1.5` et `y * inv - 1.0`, et pas
  `2x/n - 1.5` : l'arrondi n'est pas le même.
- **Calcul flottant IEEE strict**, sans FMA (sinon la sortie change : `-ffp-contract=off` en C)
  et sans fast-math.
- **La sortie passe par l'écrivain tamponné standard du langage, avec sa taille par défaut, et
  une écriture par ligne** : `stdout` de la libc en C, `BufWriter` en Rust, `System.out` en
  Tenor. Zig utilise le tampon de 64 KiB de son bloc de compatibilité Zig 0.17.
- **Interdit** : les vecteurs explicites (SIMD, `@Vector`, `vector<…>`, intrinsics), le calcul
  de 8 pixels ensemble, le test d'échappement espacé (toutes les 4 ou 8 itérations), le saut du
  test quand l'octet précédent était non nul, les tables de coordonnées précalculées et l'image
  entière gardée en mémoire avant l'écriture.
- La sortie doit être identique octet par octet à `expected.bin` et à celle de `rust-single`
  (`make check ALGO=mandelbrot`).

Comment vérifier : relire le source, qui n'a ni type ni intrinsèque SIMD (§4, point 4). Des
opérations groupées dans le binaire (`mulpd`, `vmulpd`…) ne rendent pas un programme non conforme
quand le compilateur les a produites de lui-même (vectorisation automatique, permise au §4) et que
la sortie est identique ; une FMA (`vfmadd`…) le rend non conforme (§4, point 7).

##### Pourquoi pas les astuces

Les programmes rapides (C #9, Rust #4, Zig 1, `src/` Tenor) calculent 8 pixels à la fois dans des
registres vectoriels. Ils ne testent l'échappement que toutes les quelques itérations, et sautent
ce test quand l'octet précédent contenait déjà un pixel de l'ensemble. Ils mesurent ces astuces et
la largeur SIMD du CPU, pas les langages. Ces variantes n'ont de place dans aucun
tableau : le SIMD écrit à la main est interdit en langage pur (§4), et espacer ou sauter le test
d'échappement change le travail (§5.4).

#### A.8 mandelbrot — langage pur, multi
Tous les programmes du tableau multi de mandelbrot suivent **exactement** l'algorithme naïf
ci-dessous : l'algorithme du tableau single (section single du même algorithme), dont les lignes de l'image
sont partagées entre des threads. Un nouveau programme de `multi/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust`).

##### Algorithme

```
T = BENCH_CPU s'il contient un entier positif, sinon le nombre de processeurs logiques
image = n * ((n + 7) / 8) octets à 0

pour t de 0 à T-1, dans un nouveau thread :
    lignes y de n*t/T (inclus) à n*(t+1)/T (exclu), division entière :
        chaque pixel de la ligne y calculé comme dans le single, son bit mis dans l'image
attendre la fin des T threads
écrire "P4\n{n} {n}\n" puis l'image entière
```

Arguments : `n` en premier argument (200 si absent). Le tableau multi utilise la taille de
`bench-sizes.txt`.

##### Règles

Les règles de calcul du single s'appliquent toutes : chaque pixel seul, en flottant 64 bits
scalaire, test d'échappement après chaque itération, pas de FMA, pas de SIMD explicite. En plus :

- **Les threads de la bibliothèque standard du langage**, créés une fois puis attendus :
  `pthread_create`/`pthread_join` en C, `std::thread::scope` en Rust, `std.Thread.spawn`/`join`
  en Zig, `Thread` en Tenor, Java et C#, des goroutines et un `sync.WaitGroup` en Go,
  `std/typedthreads` en Nim.
- **Interdit** : les pools de threads et les bibliothèques de parallélisme (rayon, OpenMP,
  `Parallel.For`, `ExecutorService`…), le découpage dynamique (compteur
  atomique de lignes) et tout autre découpage que les T blocs contigus ci-dessus.
- **L'image entière est gardée en mémoire** puis écrite en une fois, par le thread principal.
- La sortie doit être identique octet par octet à `expected.bin` et à celle de `rust-single`, pour
  toute valeur de BENCH_CPU (`make check ALGO=mandelbrot`).

### A.9 nbody

#### A.9 nbody — langage pur, single
Tous les programmes du tableau single de nbody suivent **exactement** l'algorithme naïf
ci-dessous. Un nouveau programme de `single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

```
PI = 3.141592653589793 ; SOLAR_MASS = 4 * PI * PI ; DAYS_PER_YEAR = 365.24
corps : un tableau de 5 enregistrements (x, y, z, vx, vy, vz, masse), flottants 64 bits :
    le Soleil (0, 0, 0, 0, 0, 0, SOLAR_MASS), puis Jupiter, Saturne, Uranus et Neptune ci-dessous
    (vitesses multipliées par DAYS_PER_YEAR, masses par SOLAR_MASS, au chargement) :
    Jupiter  x, y, z    =  4.84143144246472090e+00, -1.16032004402742839e+00, -1.03622044471123109e-01
             vx, vy, vz =  1.66007664274403694e-03,  7.69901118419740425e-03, -6.90460016972063023e-05
             masse      =  9.54791938424326609e-04
    Saturne  x, y, z    =  8.34336671824457987e+00,  4.12479856412430479e+00, -4.03523417114321381e-01
             vx, vy, vz = -2.76742510726862411e-03,  4.99852801234917238e-03,  2.30417297573763929e-05
             masse      =  2.85885980666130812e-04
    Uranus   x, y, z    =  1.28943695621391310e+01, -1.51111514016986312e+01, -2.23307578892655734e-01
             vx, vy, vz =  2.96460137564761618e-03,  2.37847173959480950e-03, -2.96589568540237556e-05
             masse      =  4.36624404335156298e-05
    Neptune  x, y, z    =  1.53796971148509165e+01, -2.59193146099879641e+01,  1.79258772950371181e-01
             vx, vy, vz =  2.68067772490389322e-03,  1.62824170038242295e-03, -9.51592254519715870e-05
             masse      =  5.15138902046611451e-05

advance(dt) :
    pour i de 0 à 4, pour j de i+1 à 4 :
        dx, dy, dz = position(i) - position(j)
        d2 = (dx*dx + dy*dy) + dz*dz
        mag = dt / (d2 * sqrt(d2))
        vitesse(i) -= ((dx, dy, dz) * masse(j)) * mag      -- masse(j) * mag n'est pas calculé à part
        vitesse(j) += ((dx, dy, dz) * masse(i)) * mag
    pour chaque corps : position += dt * vitesse

energy() :
    e = 0
    pour i de 0 à 4 :
        e += (0.5 * masse(i)) * ((vx² + vy²) + vz²)
        pour j de i+1 à 4 : e -= (masse(i) * masse(j)) / sqrt((dx² + dy²) + dz²)

main(n) :
    p = somme, dans l'ordre des corps, des vitesse(i) * masse(i) ; vitesse(Soleil) = -p / SOLAR_MASS
    afficher energy() avec 9 décimales
    répéter n fois : advance(0.01)
    afficher energy() avec 9 décimales
```

Arguments : `n` en premier argument (1000 si absent). Le tableau single utilise la taille de
`bench-sizes.txt`.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Les corps sont des enregistrements** : `struct` en C, Rust, Zig et Go, qui n'ont pas d'autre
  forme ; objets d'une classe en Tenor, Java et C#, `ref object` en Nim. Les types valeur de C#,
  de Tenor et de Nim sont une feature d'opt (§5.4, famille 3). Pas de tableaux séparés par
  coordonnée.
- **Une racine carrée exacte par paire** (`sqrt` de la bibliothèque standard), dans l'ordre des
  opérations ci-dessus. En Go, les conversions `float64()` empêchent les multiplications-additions
  fusionnées (FMA).
- **Interdit** : les vecteurs SIMD, la racine carrée inverse approchée (`rsqrt`, Newton), le
  précalcul des paires, le déroulage manuel des boucles et les flags de calcul flottant rapide.
- La sortie doit être identique à `expected.txt` et à celle de `rust-single`
  (`make check ALGO=nbody`).

### A.10 pidigits

#### A.10 pidigits — langage pur, single
Tous les programmes du tableau single de pidigits suivent **exactement** l'algorithme naïf et
l'arithmétique multiprécision ci-dessous. Un nouveau programme de `single/` doit s'y conformer.
La version avec la bibliothèque d'entiers de chaque langage est dans `eco-single/` (écosystème).

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

Le compte-gouttes (spigot) de Gibbons, mêmes opérations dans le même ordre que
la section eco-single du même algorithme :

```
num = 1 ; acc = 0 ; den = 1 ; k = 0 ; i = 0
tant que i < n :
    k = k + 1 ; k2 = 2k + 1
    t = num * 2 ; acc = acc + t ; acc = acc * k2     -- acc = (acc + 2 * num) * k2
    den = den * k2
    num = num * k
    si num > acc : continuer                         -- vrai aussi quand acc < 0
    d3 = num * 3 ; d3 = d3 + acc ; d3 = d3 / den     -- quotients de nombres positifs
    d4 = num * 4 ; d4 = d4 + acc ; d4 = d4 / den
    si d3 != d4 : continuer
    écrire le chiffre d3 ; i = i + 1
    toutes les 10 décimales : écrire "\t:{i}\n"
    t = den * d3 ; acc = acc - t ; acc = acc * 10    -- acc = (acc - d3 * den) * 10
    num = num * 10
si i n'est pas multiple de 10 : compléter la ligne à 10 caractères par des espaces et écrire "\t:{i}\n"
```

Arguments : `n` en premier argument (27 si absent). Le tableau single utilise la taille de
`bench-sizes.txt`.

##### Arithmétique multiprécision imposée

Écrite dans le programme, identique dans tous les langages :

- **Représentation** : la valeur absolue est un tableau dynamique de chiffres (limbs) de
  **32 bits non signés**, en base 2^32, rangés du poids faible au poids fort, sans limb de poids
  fort nul (zéro = tableau vide). Le tableau grandit au moins du double quand il manque de place.
  **acc a en plus un signe** : il devient négatif après `acc - t` (plus de 8 000 fois pour
  n = 10 000) ; num, den, d3, d4 et t restent positifs.
- **Six tableaux réutilisés** : acc, num, den, t, d3 et d4 sont créés au départ ; chaque opération
  écrit son résultat dans le tableau de sa variable (`t = num * 2` écrit dans t), qui ne grandit
  que s'il manque de place. Pas de nouveau tableau par opération, dans aucun langage : seules les
  copies normalisées de la division longue sont allouées à chaque division.
- **Produits et retenues intermédiaires sur 64 bits** (`uint64_t`, `u64`, `long` masqué en
  Java…). Pas d'intrinsèque de retenue ni de produit 64 × 64 → 128 bits, pas d'assembleur.
- **Addition et soustraction de valeurs absolues** avec retenue, une passe : `x = x + y`,
  `x = x - y` (x ≥ y) et `x = y - x` (y ≥ x).
- **Addition signée** `acc = acc ± t` : signes égaux, addition des valeurs absolues ; sinon
  comparaison des valeurs absolues et soustraction de la plus petite à la plus grande, qui donne
  son signe ; zéro est positif.
- **Multiplication par un petit entier** (un limb) `x = a * m` : une passe, retenue sur 64 bits
  (`* 2`, `* k2`, `* k`, `* 3`, `* 4`, `* d3`, `* 10`) ; elle garde le signe.
- **Division longue** `q = a / b` (`d3 / den`, `d4 / den`) : l'algorithme D de Knuth (TAOCP
  vol. 2, 4.3.1) en base 2^32 : normalisation des deux opérandes par un décalage qui met à 1 le
  bit fort du diviseur (copies allouées à chaque division), estimation de chaque limb du quotient
  à partir des deux limbs de tête et corrigée par le limb suivant du diviseur,
  multiplication-soustraction, rajout du diviseur si l'estimation était trop grande. Quotient 0
  si a < b ; division par un petit entier (une passe du poids fort au poids faible) si le
  diviseur n'a qu'un limb.
- **Comparaison** : signe, puis nombre de limbs, puis limbs du poids fort au poids faible.
- **Interdit** : toute bibliothèque d'entiers (GMP, `math/big`, `BigInteger`, `num-bigint`,
  `std.math.big`…), la multiplication de Karatsuba ou par FFT, la multiplication complète
  (inutile ici), des limbs de 64 bits, et une division qui ne calcule que le limb de tête du
  quotient.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Toutes les opérations ci-dessus, dans cet ordre.**
- **Interdit** : le test du chiffre sur les mots de poids fort (sans division multiprécision),
  la sortie par lots de chiffres calculés d'avance, et les autres formules de π.
- La sortie doit être identique à `expected.txt` et à celle de `rust-single`
  (`make check ALGO=pidigits`).

#### A.10 pidigits — écosystème, eco-single
Tous les programmes du tableau eco-single de pidigits suivent **exactement** l'algorithme naïf
ci-dessous. Un nouveau programme de `eco-single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-eco-single`).

##### Algorithme

Le compte-gouttes (spigot) de Gibbons, sur des entiers multiprécision signés :

```
num = 1 ; acc = 0 ; den = 1 ; k = 0 ; i = 0
tant que i < n :
    k = k + 1 ; k2 = 2k + 1
    acc = (acc + 2 * num) * k2
    den = den * k2
    num = num * k
    si num > acc : continuer
    d3 = (3 * num + acc) / den          -- divisions entières (quotients de nombres positifs)
    d4 = (4 * num + acc) / den
    si d3 != d4 : continuer
    écrire le chiffre d3 ; i = i + 1
    toutes les 10 décimales : écrire "\t:{i}\n"
    acc = (acc - d3 * den) * 10
    num = num * 10
si i n'est pas multiple de 10 : compléter la ligne à 10 caractères par des espaces et écrire "\t:{i}\n"
```

Arguments : `n` en premier argument (27 si absent). Le tableau eco-single utilise la taille de
`bench-sizes.txt`.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Les entiers multiprécision standard du langage** : `tenor.math.BigInteger` en Tenor,
  `std.math.big.int.Managed` en Zig, `math/big` en Go, `java.math.BigInteger` en Java,
  `System.Numerics.BigInteger` en C#. C n'en a pas : il appelle GMP (`mpz_t`), sa bibliothèque
  dominante. Rust n'en a pas non plus : il utilise `num-bigint`. Nim non plus : il
  utilise `bigints` (`stint`, à largeur fixe, ne fait pas ce travail, §6.2).
- **Toutes les opérations ci-dessus, dans cet ordre**, avec les multiplications par un petit
  entier que la bibliothèque propose (`mpz_mul_ui`, `multiply(long)`…) ou, à défaut, par un grand
  entier construit à partir de lui.
- **Interdit** : le test du chiffre sur les mots de poids fort (sans division multiprécision),
  la sortie par lots de chiffres calculés d'avance, et les autres formules de π.
- La sortie doit être identique à `expected.txt` et à celle de `rust-eco-single`
  (`make check ALGO=pidigits`).

### A.11 regexredux

#### A.11 regexredux — écosystème, eco-single
Tous les programmes du tableau eco-single de regexredux suivent **exactement** l'algorithme naïf
ci-dessous. Un nouveau programme de `eco-single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-eco-single`).

##### Algorithme

```
VARIANTES = agggtaaa|tttaccct, [cgt]gggtaaa|tttaccc[acg], a[act]ggtaaa|tttacc[agt]t,
            ag[act]gtaaa|tttac[agt]ct, agg[act]taaa|ttta[agt]cct, aggg[acg]aaa|ttt[cgt]ccct,
            agggt[cgt]aa|tt[acg]accct, agggta[cgt]a|t[acg]taccct, agggtaa[cgt]|[acg]ttaccct
IUB = tHa[Nt] -> <4>, aND|caN|Ha[DS]|WaS -> <3>, a[NSt]|BY -> <2>, <[^>]*> -> |, \|[^|][^|]*\| -> -

compter(motif, s)          : nombre de correspondances disjointes de motif dans s, de gauche à droite
remplacer(motif, r, s)     : s où chaque correspondance disjointe de motif est remplacée par r
                             (chaque motif est compilé à son utilisation)

tâche(0, seq) : s = seq ; pour (motif, r) dans IUB, dans l'ordre : s = remplacer(motif, r, s)
                renvoyer longueur(s)
tâche(i, seq) : compter(VARIANTES[i-1], seq)               -- i de 1 à 9

main :
    entrée = toute l'entrée standard
    seq = remplacer(">.*\n|\n", "", entrée)                 -- en-têtes et retours à la ligne
    résultats[i] = tâche(i, seq) pour i de 1 à 9, puis résultats[0] = tâche(0, seq)
    afficher "{VARIANTES[i-1]} {résultats[i]}\n" pour i de 1 à 9
    afficher "\n{longueur(entrée)}\n{longueur(seq)}\n{résultats[0]}\n"
```

Depuis une position donnée, toutes les correspondances possibles d'un motif ont la même longueur
(alternatives de même longueur, répétitions arrêtées par leur délimiteur) : que le moteur prenne
la première alternative qui correspond ou la plus longue (POSIX, en C et en Zig), les résultats
sont les mêmes. Un motif modifié doit garder cette propriété.

Entrée : la sortie de fasta, sur l'entrée standard. Le tableau eco-single utilise la taille de
`bench-sizes.txt`.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **La bibliothèque d'expressions régulières standard du langage, avec ses options par défaut** :
  `regex` (bibliothèque du projet Rust, API `bytes`) en Rust, `tenor.util.regex` en Tenor,
  `regexp` en Go, `java.util.regex` en Java, `System.Text.RegularExpressions` en C# (sans
  `RegexOptions.Compiled`) et `regex` (nim-regex, §6.4) en Nim. C et Zig n'en ont pas dans leur
  bibliothèque standard : ils appellent `regex.h` (POSIX, syntaxe étendue) de la libc, où le motif
  de nettoyage s'écrit `>[^\n]*\n|\n` (le `.` POSIX accepte le retour à la ligne). Ils passent
  `REG_STARTEND` (extension de la glibc et des BSD) à chaque appel de `regexec`, avec la fin du
  texte : sans lui, `regexec` mesure le reste du texte (`strlen`) à chaque correspondance, un
  travail quadratique que les autres moteurs ne font pas.
- **Interdit** : PCRE et sa compilation JIT ailleurs que dans la bibliothèque standard, les
  automates écrits à la main, le remplacement des motifs par des recherches de chaînes, le
  découpage de la séquence en morceaux, le partage d'un motif compilé entre les tâches, et la
  compilation des motifs à la construction du programme (`[GeneratedRegex]` en C#, motifs de
  nim-regex évalués à la compilation) : Rust, Go et Java compilent les leurs à l'exécution.
- La sortie doit être identique à `expected.txt` et à celle de `rust-eco-single`
  (`make check ALGO=regexredux`).

### A.12 revcomp

#### A.12 revcomp — langage pur, single
Tous les programmes du tableau single de revcomp suivent **exactement** l'algorithme naïf
ci-dessous. Un nouveau programme de `single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

```
COMP[b] = b pour tout octet, sauf :
    ACBDGHKMNSRUTWVY et acbdghkmnsrutwvy  ->  TGVHCDMKNSYAAWBR (majuscules dans les deux cas)

remplir(seq, len, out, first, last) :            -- lignes de sortie first … last-1
    pour l de first à last-1 :
        fin = min(60 * (l+1), len)
        pour i de 60*l à fin-1 : out[i + l] = COMP[seq[len-1-i]]
        out[fin + l] = '\n'

vider(seq, len) :
    L = (len + 59) / 60 ; out = tableau de len + L octets
    remplir(seq, len, out, 0, L)
    écrire out en une fois

main :
    lire toute l'entrée standard dans un tableau d'octets
    pour chaque ligne :
        si elle commence par '>' : vider la séquence précédente s'il y en a une,
                                   puis écrire la ligne telle quelle (avec son '\n')
        sinon : recopier ses octets, sans le '\n', à la suite de la séquence en cours, sur
                place dans le tampon d'entrée (la séquence commence après sa ligne d'en-tête)
    vider la dernière séquence
```

Entrée : la sortie de fasta, sur l'entrée standard. Le tableau single utilise la taille de
`bench-sizes.txt`.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Une recherche dans la table COMP par nucléotide**, en lisant la séquence à l'envers.
- **L'entrée est lue en entier par la fonction ou la boucle de lecture standard** du langage,
  puis découpée en lignes ; la sortie d'une séquence est écrite en une seule écriture.
- **La séquence est compactée sur place dans le tampon d'entrée**, ses lignes recopiées bout à
  bout sans les '\n' : pas de second tableau qui grandit, dont la croissance (×2 en Rust, ×1,25 en
  Go) déciderait du nombre de copies.
- **Interdit** : les instructions vectorielles, la table de deux octets à la fois, le
  retournement sur place en partant des deux bouts, la lecture et le traitement en parallèle,
  `mmap`, et les sorties par morceaux en ordre inverse.
- La sortie doit être identique octet par octet à `expected.txt` et à celle de `rust-single`
  (`make check ALGO=revcomp`).

#### A.12 revcomp — langage pur, multi
Tous les programmes du tableau multi de revcomp suivent **exactement** l'algorithme naïf
ci-dessous : l'algorithme du tableau single (section single du même algorithme), dont le remplissage de la
sortie de chaque séquence est partagé entre des threads. Un nouveau programme de `multi/` doit s'y
conformer.

Programme de référence : `rust/src/main.rs` (label `rust`).

##### Algorithme

```
T = BENCH_CPU s'il contient un entier positif, sinon le nombre de processeurs logiques

vider(seq, len) :
    L = (len + 59) / 60 ; out = tableau de len + L octets
    pour t de 0 à T-1, dans un nouveau thread : remplir(seq, len, out, L*t/T, L*(t+1)/T)
    attendre la fin des T threads
    écrire out en une fois

remplir, main : comme le single (lecture, découpage en lignes et écriture sur le thread principal)
```

Entrée : la sortie de fasta, sur l'entrée standard. Le tableau multi utilise la taille de
`bench-sizes.txt`.

##### Règles

Les règles du single s'appliquent toutes. En plus :

- **Les threads de la bibliothèque standard du langage**, créés puis attendus pour chaque
  séquence : `pthread_create`/`pthread_join` en C, `std::thread::scope` en Rust,
  `std.Thread.spawn`/`join` en Zig, `Thread` en Tenor, Java et C#, des goroutines et un
  `sync.WaitGroup` en Go, `std/typedthreads` en Nim.
- **Interdit** : les pools de threads et les bibliothèques de parallélisme, la lecture ou
  l'écriture recouvertes par le calcul, une séquence par thread, et tout autre découpage que les
  T blocs contigus de lignes de sortie ci-dessus.
- La sortie doit être identique à `expected.txt` et à celle de `rust-single`, pour toute valeur de
  BENCH_CPU (`make check ALGO=revcomp`).

### A.13 spectralnorm

#### A.13 spectralnorm — langage pur, single
Tous les programmes du tableau single de spectralnorm (labels `*-single`) suivent **exactement**
l'algorithme naïf ci-dessous. Le tableau compare donc les langages et leurs compilateurs, pas des
astuces d'implémentation. Un nouveau programme de `single/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust-single`).

##### Algorithme

```
A(i, j) = 1.0 / ((i + j) * (i + j + 1) / 2 + i + 1)     -- dénominateur en entiers, puis converti en flottant

Av(v) -> out :  pour i de 0 à n-1 :
                    s = 0.0
                    pour j de 0 à n-1 :  s = s + A(i, j) * v[j]
                    out[i] = s

Atv(v) -> out : pareil avec A(j, i)

AtAv(v) -> out : tmp = Av(v) ; out = Atv(tmp)

main(n) :
    u = [1.0] * n ; v = [0.0] * n ; tmp = [0.0] * n
    répéter 10 fois :
        v = AtAv(u)
        u = AtAv(v)
    vBv = somme sur i de u[i] * v[i]      -- une seule somme, dans l'ordre i = 0, 1, …, n-1
    vv  = somme sur i de v[i] * v[i]
    afficher sqrt(vBv / vv) avec 9 décimales, puis un saut de ligne
```

Arguments : `n` en premier argument (5500 si absent). Le tableau single utilise la taille de
`bench-sizes.txt`.

##### Règles

- **Un seul thread.** Pas de pool de threads, pas de `BENCH_CPU`.
- **Une division `1.0 / dénominateur` par élément de la matrice.** Interdit : l'inverse approché
  (`rcp`, `rsqrt` + Newton), la réduction de plusieurs colonnes au même dénominateur (la variante
  « rows »), le dénominateur calculé de proche en proche et la mise en cache de la matrice.
- **Une somme scalaire par ligne, dans l'ordre j = 0 … n-1.** Pas de vecteurs explicites (SIMD,
  `@Vector`, `vector<…>`, intrinsics), pas de plusieurs accumulateurs, pas de traitement de
  plusieurs lignes à la fois.
- **Calcul flottant IEEE strict.** Pas de fast-math, pas de réassociation, pas de
  `@setFloatMode(.optimized)`. Le compilateur ne peut donc pas vectoriser la somme. Il garde ses
  options communes du §7 (`-O3` sur la base x86-64, sans LTO).
- La sortie doit être identique octet par octet à celle de `rust-single` (`make check ALGO=spectralnorm`).

Comment vérifier : relire le source (ni SIMD écrit à la main, ni somme réordonnée). Dans le
binaire, `rcpps`/`rsqrtps` (inverses approchés) rendent un programme non conforme ; des divisions
groupées (`divpd`/`vdivpd`) que le compilateur a produites de lui-même sont permises (§4) si la
somme reste dans l'ordre et la sortie identique.

##### Pourquoi pas les astuces

L'astuce « aucune division » (inverse approché en fp32 puis affiné par Newton, programmes C #6 et
Nim #2 du Benchmarks Game, `src/` Tenor) n'est rentable que sur les CPU où `vdivpd` est très lent,
comme l'Ivy Bridge du Benchmarks Game. Sur un Zen 2, elle est 1,7 à 2 fois plus lente que la
division directe. Une astuce qui dépend du CPU fausserait la comparaison, donc aucune n'est
utilisée dans ce tableau. Les variantes optimisées n'ont de place dans aucun tableau :
l'inverse approché change le calcul (§5.4).

#### A.13 spectralnorm — langage pur, multi
Tous les programmes du tableau multi de spectralnorm suivent **exactement** l'algorithme naïf
ci-dessous : l'algorithme du tableau single (section single du même algorithme), dont chaque produit
matrice-vecteur est partagé entre des threads. Le tableau compare donc les langages, leurs
compilateurs et leurs threads, pas des astuces d'implémentation. Un nouveau programme de
`multi/` doit s'y conformer.

Programme de référence : `rust/src/main.rs` (label `rust`).

##### Algorithme

```
T = BENCH_CPU s'il contient un entier positif, sinon le nombre de processeurs logiques

produit(v, out, transposé) :                      -- Av si transposé = faux, Atv sinon
    pour t de 0 à T-1, dans un nouveau thread :
        lignes de n*t/T (inclus) à n*(t+1)/T (exclu), division entière :
            pour chaque ligne i :
                s = 0.0
                pour j de 0 à n-1 :  s = s + A(i, j) * v[j]     (A(j, i) si transposé)
                out[i] = s
    attendre la fin des T threads

main(n) :
    u = [1.0] * n ; v = [0.0] * n ; tmp = [0.0] * n
    répéter 10 fois :
        produit(u, tmp, faux) ; produit(tmp, v, vrai)
        produit(v, tmp, faux) ; produit(tmp, u, vrai)
    vBv, vv et l'affichage : comme le single, sur le thread principal
```

`A(i, j)` est celle du single. Arguments : `n` en premier argument (5500 si absent). Le tableau
multi utilise la taille de `bench-sizes.txt`.

##### Règles

Les règles de calcul du single s'appliquent toutes : une division par élément, une somme scalaire
par ligne dans l'ordre j = 0 … n-1, calcul flottant IEEE strict, pas de SIMD explicite. Le
résultat est donc identique à celui du single, quel que soit T. En plus :

- **Les threads de la bibliothèque standard du langage**, créés puis attendus à chaque produit
  (un fork-join par produit) : `pthread_create`/`pthread_join` en C, `std::thread::scope` en Rust,
  `std.Thread.spawn`/`join` en Zig, `Thread` en Tenor, Java et C#, des goroutines et un
  `sync.WaitGroup` en Go, `std/typedthreads` en Nim.
- **Interdit** : les pools de threads et les bibliothèques de parallélisme (rayon, OpenMP,
  `Parallel.For`, `ExecutorService`…), les barrières ou synchronisations écrites
  à la main, le découpage dynamique (compteur atomique de lignes) et tout autre découpage que les
  T blocs contigus ci-dessus.
- La sortie doit être identique octet par octet à `expected.txt` et à celle de `rust-single`, pour
  toute valeur de BENCH_CPU (`make check ALGO=spectralnorm`).

### A.14 threadring

#### A.14 threadring — langage pur, multi
Tous les programmes du tableau multi de threadring suivent **exactement** l'algorithme naïf
ci-dessous (celui du Benchmarks Game). Un nouveau programme de `multi/` doit s'y conformer.
Ce tableau mesure le coût d'un passage d'une tâche légère à l'autre, pas un algorithme : il
est mesuré sur un cœur et compte dans le seul score du tableau eco-multi, celui des tâches légères
(§10).

Pas de programme de référence : aucun programme Rust (§2) ; les temps sont publiés sans ratio.

##### Algorithme

```
503 tâches légères, numérotées de 1 à 503, reliées en anneau par 503 canaux de capacité 1
(la tâche i lit le canal i et écrit dans le canal i+1, la dernière dans le premier)
tâche i : boucle : jeton = lire(entrée) ; si jeton == 0 : signaler i et finir ; écrire(sortie, jeton - 1)
main(n) : écrire n dans le premier canal ; afficher le numéro signalé
```

Arguments : `n` en premier argument. Le tableau multi utilise la taille de `bench-sizes.txt`.

##### Règles

- **Langage pur : les tâches légères et les canaux du langage ou de son runtime, avec la
  configuration par défaut** : `VirtualThread` et `BlockingQueue` en Tenor, goroutines et canaux
  en Go, threads virtuels et `ArrayBlockingQueue` en Java, tâches `async` et
  `System.Threading.Channels` en C#. Aucune bibliothèque tierce : tokio est dans le tableau
  écosystème (section eco-multi du même algorithme). Pas de boucle d'événements (§5.1).
- **C, Rust, Zig et Nim sont absents** : ils n'ont pas de tâches légères standard (Nim n'a que
  la boucle d'événements `asyncdispatch`, §5.1), et un thread du noyau par tâche mesurerait un
  changement de contexte du noyau, pas une tâche légère.
- **Un cœur** : pas de `BENCH_CPU` dans le programme ; le tableau est mesuré avec `BENCH_CPU=1`
  (§9.2), et le runtime en déduit un seul thread porteur. Une seule tâche est active à la fois :
  sur plusieurs cœurs, le résultat dépendrait surtout de l'ordonnanceur (garder la tâche
  réveillée sur son cœur ou la laisser prendre par un autre), pas du coût d'un passage.
- **Preuve du travail** : la sortie, `(n mod 503) + 1`, se calcule sans lancer de tâche ; c'est
  le temps à n/2 qui prouve les passages (§9.1).
- **Chaque passage du jeton passe par un canal** : interdit de passer la main directement à la
  tâche suivante, ou de remplacer l'anneau par une boucle.
- La sortie doit être identique à `expected.txt` (`make check ALGO=threadring`).

#### A.14 threadring — écosystème, eco-multi
Tous les programmes du tableau eco-multi de threadring suivent **exactement** l'algorithme naïf
ci-dessous (celui du Benchmarks Game). Un nouveau programme de `eco-multi/` doit s'y conformer.
Ce tableau mesure le coût d'un passage d'une tâche légère à l'autre, pas un algorithme : il
est mesuré sur un cœur et compte dans le seul score du tableau eco-multi, celui des tâches
légères (§10).

Programme de référence : `rust/src/main.rs` (label `rust-eco`).

##### Algorithme

```
503 tâches légères, numérotées de 1 à 503, reliées en anneau par 503 canaux de capacité 1
(la tâche i lit le canal i et écrit dans le canal i+1, la dernière dans le premier)
tâche i : boucle : jeton = lire(entrée) ; si jeton == 0 : signaler i et finir ; écrire(sortie, jeton - 1)
main(n) : écrire n dans le premier canal ; afficher le numéro signalé
```

Arguments : `n` en premier argument. Le tableau eco-multi utilise la taille de `bench-sizes.txt`.

##### Règles

- **Les tâches légères et les canaux de la bibliothèque standard du langage, avec la
  configuration par défaut de leur runtime** : `VirtualThread` et `BlockingQueue` en Tenor,
  goroutines et canaux en Go, threads virtuels et `ArrayBlockingQueue` en Java, tâches `async` et
  `System.Threading.Channels` en C#. Rust n'a pas de tâches légères standard : il utilise tokio
  (`#[tokio::main]`, runtime par défaut) et ses canaux `tokio::sync::mpsc` de capacité 1. Pas de
  boucle d'événements (§5.1).
- **C est absent** (§6.4) : ses bibliothèques de tâches légères les plus utilisées sont des boucles
  d'événements (§5.1), et aucune bibliothèque de coroutines à pile n'a d'usage mesurable.
- **Nim est absent** : `asyncdispatch` est une boucle d'événements (§5.1).
- **Zig est absent** (§6.4) : `std.Io.Evented` ne compile pas en 0.17.1 ; il est à reprendre quand
  il compilera.
- **Un cœur** : pas de `BENCH_CPU` dans le programme ; le tableau est mesuré avec `BENCH_CPU=1`
  (§9.2), et le runtime en déduit un seul thread porteur. Une seule tâche est active à la fois :
  sur plusieurs cœurs, le résultat dépendrait surtout de l'ordonnanceur (garder la tâche
  réveillée sur son cœur ou la laisser prendre par un autre), pas du coût d'un passage.
- **Preuve du travail** : la sortie, `(n mod 503) + 1`, se calcule sans lancer de tâche ; c'est
  le temps à n/2 qui prouve les passages (§9.1).
- **Chaque passage du jeton passe par un canal** : interdit de passer la main directement à la
  tâche suivante, ou de remplacer l'anneau par une boucle.
- La sortie doit être identique à `expected.txt` (`make check ALGO=threadring`).

### A.15 virtualthreads

#### A.15 virtualthreads — langage pur, multi
Tous les programmes du tableau multi de virtualthreads suivent **exactement** l'algorithme naïf
ci-dessous. Un nouveau programme de `multi/` doit s'y conformer.
Ce tableau mesure le coût d'une tâche légère (la lancer, la garder en vie, la réveiller), pas
un algorithme : il n'entre dans aucun score (§10).

Pas de programme de référence : aucun programme Rust (§2) ; les temps sont publiés sans ratio.

##### Algorithme

```
main(n) :
    créer un verrou fermé
    lancer n tâches légères ; la tâche i (0 ≤ i < n) :
        attend l'ouverture du verrou
        ajoute i à une somme partagée (atomique ou équivalent)
    ouvrir le verrou, une fois les n tâches lancées
    attendre les n tâches
    afficher "virtual threads: {n}, sum: {somme}"
```

Arguments : `n` en premier argument. Le tableau multi utilise la taille de `bench-sizes.txt`.

##### Règles

- **Langage pur : les tâches légères et les canaux du langage ou de son runtime, avec la
  configuration par défaut** : `VirtualThread` et `BlockingQueue` en Tenor, goroutines et canaux
  en Go, threads virtuels et `ArrayBlockingQueue` en Java, tâches `async` et
  `System.Threading.Channels` en C#. Aucune bibliothèque tierce : tokio est dans le tableau
  écosystème (section eco-multi du même algorithme). Pas de boucle d'événements (§5.1).
- **C, Rust, Zig et Nim sont absents** : ils n'ont pas de tâches légères standard (Nim n'a que
  la boucle d'événements `asyncdispatch`, §5.1), et un million de threads du noyau vivants
  ensemble dépassent les limites par défaut de Linux (`vm.max_map_count`, `kernel.threads-max`).
- **Pas de `BENCH_CPU` dans le programme** : le tableau est mesuré avec le `BENCH_CPU` des
  tableaux multi (§9.2), et le runtime en déduit lui-même son nombre de threads porteurs.
- **Une tâche par i, toutes vivantes ensemble** : aucune ne passe le verrou avant que la
  dernière soit lancée ; pas de lots, pas de pool limité. Le verrou est la primitive du runtime
  ou de sa bibliothèque standard qui libère d'un coup toutes les tâches qui l'attendent. Les
  appels sont fixés, pour que deux programmes d'un même langage paient le même coût par tâche :
  - Go : `go f(i)`, un canal fermé par `close` pour verrou, un `sync.WaitGroup` pour l'attente ;
  - Java : `Thread.ofVirtual().start(…)`, un `CompletableFuture` commun attendu par `get` et
    complété une fois par `complete` (un `CountDownLatch` réveille ses attentes l'une après
    l'autre, chaque tâche réveillée réveillant la suivante : il ne libère pas tout d'un coup), puis
    `join` de chaque thread, gardé dans un tableau ;
  - C# : l'appel direct d'une méthode `async` (pas de `Task.Run`), qui attend la tâche d'un
    `TaskCompletionSource` créé avec `TaskCreationOptions.RunContinuationsAsynchronously`, puis
    `Task.WhenAll` ;
  - Rust (eco-multi) : `tokio::spawn`, un canal `tokio::sync::watch` (`send(true)`, les tâches
    attendent `wait_for`), puis chaque `JoinHandle` attendu dans l'ordre ;
  - Tenor : `VirtualThread.spawn(…)`, un `CompletableFuture` commun (`tenor.util.concurrent`,
    qui n'a ni `CountDownLatch` ni barrière) attendu par `get` dans chaque tâche et complété une
    fois par `complete`, puis `join` de chaque thread, gardé dans un tableau.
- **Chiffre principal : la mémoire par tâche**, (pic de RSS à n − pic de RSS à n/2) / (n/2), avec
  les deux exécutions du §9.1 (essai à n, contrôle à n/2), publiée à côté du temps. La différence
  retire ce que le runtime occupe quel que soit n (tas réservé de la JVM ou de .NET, threads du
  runtime) ; le pic divisé par n le compterait comme de la mémoire de tâche.
- **Preuve du travail** : la sortie, `n(n−1)/2`, se calcule sans lancer de tâche ; c'est le
  temps à n/2 qui prouve les tâches (§9.1).
- La sortie doit être identique à `expected.txt` (`make check ALGO=virtualthreads`).

#### A.15 virtualthreads — écosystème, eco-multi
Tous les programmes du tableau eco-multi de virtualthreads suivent **exactement** l'algorithme naïf
ci-dessous. Un nouveau programme de `eco-multi/` doit s'y conformer.
Ce tableau mesure le coût d'une tâche légère (la lancer, la garder en vie, la réveiller), pas
un algorithme : il compte dans le seul score du tableau eco-multi, celui des tâches légères
(§10).

Programme de référence : `rust/src/main.rs` (label `rust-eco`).

##### Algorithme

```
main(n) :
    créer un verrou fermé
    lancer n tâches légères ; la tâche i (0 ≤ i < n) :
        attend l'ouverture du verrou
        ajoute i à une somme partagée (atomique ou équivalent)
    ouvrir le verrou, une fois les n tâches lancées
    attendre les n tâches
    afficher "virtual threads: {n}, sum: {somme}"
```

Arguments : `n` en premier argument. Le tableau eco-multi utilise la taille de `bench-sizes.txt`.

##### Règles

- **Les tâches légères et les canaux de la bibliothèque standard du langage, avec la
  configuration par défaut de leur runtime** : `VirtualThread` et `BlockingQueue` en Tenor,
  goroutines et canaux en Go, threads virtuels et `ArrayBlockingQueue` en Java, tâches `async` et
  `System.Threading.Channels` en C#. Rust n'a pas de tâches légères standard : il utilise tokio
  (`#[tokio::main]`, runtime par défaut). Pas de boucle d'événements (§5.1).
- **C est absent** (§6.4) : ses bibliothèques de tâches légères les plus utilisées sont des boucles
  d'événements (§5.1), et aucune bibliothèque de coroutines à pile n'a d'usage mesurable.
- **Nim est absent** : `asyncdispatch` est une boucle d'événements (§5.1).
- **Zig est absent** (§6.4) : `std.Io.Evented` ne compile pas en 0.17.1 ; il est à reprendre quand
  il compilera.
- **Pas de `BENCH_CPU` dans le programme** : le tableau est mesuré avec le `BENCH_CPU` des
  tableaux multi (§9.2), et le runtime en déduit lui-même son nombre de threads porteurs.
- **Une tâche par i, toutes vivantes ensemble** : aucune ne passe le verrou avant que la
  dernière soit lancée ; pas de lots, pas de pool limité. Le verrou est la primitive du runtime
  ou de sa bibliothèque standard qui libère d'un coup toutes les tâches qui l'attendent. Les
  appels sont fixés, pour que deux programmes d'un même langage paient le même coût par tâche :
  - Go : `go f(i)`, un canal fermé par `close` pour verrou, un `sync.WaitGroup` pour l'attente ;
  - Java : `Thread.ofVirtual().start(…)`, un `CompletableFuture` commun attendu par `get` et
    complété une fois par `complete` (un `CountDownLatch` réveille ses attentes l'une après
    l'autre, chaque tâche réveillée réveillant la suivante : il ne libère pas tout d'un coup), puis
    `join` de chaque thread, gardé dans un tableau ;
  - C# : l'appel direct d'une méthode `async` (pas de `Task.Run`), qui attend la tâche d'un
    `TaskCompletionSource` créé avec `TaskCreationOptions.RunContinuationsAsynchronously`, puis
    `Task.WhenAll` ;
  - Rust (eco-multi) : `tokio::spawn`, un canal `tokio::sync::watch` (`send(true)`, les tâches
    attendent `wait_for`), puis chaque `JoinHandle` attendu dans l'ordre ;
  - Tenor : `VirtualThread.spawn(…)`, un `CompletableFuture` commun (`tenor.util.concurrent`,
    qui n'a ni `CountDownLatch` ni barrière) attendu par `get` dans chaque tâche et complété une
    fois par `complete`, puis `join` de chaque thread, gardé dans un tableau.
- **Chiffre principal : la mémoire par tâche**, (pic de RSS à n − pic de RSS à n/2) / (n/2), avec
  les deux exécutions du §9.1 (essai à n, contrôle à n/2), publiée à côté du temps. La différence
  retire ce que le runtime occupe quel que soit n (tas réservé de la JVM ou de .NET, threads du
  runtime) ; le pic divisé par n le compterait comme de la mémoire de tâche.
- **Preuve du travail** : la sortie, `n(n−1)/2`, se calcule sans lancer de tâche ; c'est le
  temps à n/2 qui prouve les tâches (§9.1).
- La sortie doit être identique à `expected.txt` (`make check ALGO=virtualthreads`).

### A.16 zstd

#### A.16 zstd — écosystème, eco-single
Tous les programmes du tableau eco-single de zstd font **exactement** le travail ci-dessous. Ce
benchmark compare des bibliothèques Zstandard plus que des langages : C, Rust, Java et Nim
appellent libzstd, l'implémentation de référence ; Go et Tenor ont la leur, C# selon sa version
(§6.4). Un programme qui passe l'essentiel de son temps dans libzstd est hors classement (§10),
et zstd n'entre dans aucun score.

Programme de référence : `rust/src/main.rs` (label `rust-eco-single`).

##### Algorithme

```
taille = m × 1 048 576 octets ; un seul générateur, pour text puis pour binary :
    état = 0x9E3779B97F4A7C15 ; suivant() : état = état × 6364136223846793005 + 1442695040888963407
    (mod 2^64), puis renvoyer état >> 33

text : p = 0 ; colonne = 0 ; reste = 0 ; tant que p < taille :
    si reste = 0 : reste = 4 + suivant() % 16 ; majuscule = vrai
    x = suivant() ; mot = MOTS[((x & 63) × ((x >> 6) & 63)) >> 6]
    si (x >> 12) % 16 = 0 : mot = le texte décimal de (x >> 16) % 100000
    écrire les octets du mot tant que p < taille, le premier moins 32 si majuscule et s'il vaut
        au moins 97 ; majuscule = faux ; colonne = colonne + longueur du mot ; reste = reste - 1
    si reste = 0 et p < taille : écrire '.' ; colonne = colonne + 1
    si p < taille : si colonne ≥ 72 : écrire '\n' ; colonne = 0
                    sinon : écrire ' ' ; colonne = colonne + 1
MOTS = the of and to in a is that for it as was with be by on not he this are or his from at
       which but have an had they you were their one all we can her has there been if more when
       will would who so no compression stream window literal sequence offset entropy table
       state decoder encoder frame block Huffman checksum

binary : taille / 32 enregistrements de 32 octets, nuls au départ ; t = 1 700 000 000 ; v = 2^31
    pour l'enregistrement i, à l'octet 32 i :
        x = suivant() ; t = t + x % 1000 ; v = v + (x >> 10) % 201 - 100        -- mod 2^64
        en little-endian, tronqués à leur largeur : octets 0-3 i, 4-7 t, 8-11 v,
            12-13 ((x >> 18) % 8) × 257, 14-15 1 << ((x >> 21) % 4)
        octets 16-23 : ÉTIQUETTES[(x >> 23) % 16], 8 octets au plus
        si (x >> 27) % 2 = 0 : octets 24-27 suivant(), puis 28-31 suivant()
ÉTIQUETTES = alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi

fnv(corpus) : h = 0xCBF29CE484222325 ; pour chaque octet o : h = (h ^ o) × 0x100000001B3 (mod 2^64)

pour chaque corpus, text puis binary :
    afficher "{nom}: {octets} bytes, fnv {fnv en 16 chiffres hexadécimaux minuscules}"
    un contexte de décompression, réutilisé pour les deux niveaux
    pour le niveau 1 puis le niveau 3 :
        un contexte de compression (niveau, somme de contrôle)
        compresser une fois, puis r fois (chronométré), chaque fois en une seule trame, gardée
        décompresser la première trame, puis chacune des r trames (chronométré), dans un tableau
            préalloué ; après chaque décompression, hors chrono, comparer la sortie au corpus
        afficher "  level {niveau}: round trip ok" si toutes les sorties sont égales au corpus et
            si chaque trame déclare dans son descripteur (5e octet, RFC 8878) la somme de contrôle
            (bit 2) et la taille du contenu (bits 7-6 non nuls, ou bit 5) ; sinon
            "  level {niveau}: round trip FAILED"
    (débits de la plus rapide des r exécutions sur la sortie d'erreur, non comparés)
```

Arguments : taille des corpus en Mio (m) et nombre d'exécutions chronométrées (r). Le tableau eco-single
utilise la taille de `bench-sizes.txt`.

##### Règles

- **Un seul thread.** Pas de compression multithread de libzstd (`ZSTD_c_nbWorkers` à 0).
- **Le codec Zstandard de la bibliothèque standard** quand il existe : `tenor.util.zstd` en Tenor,
  `System.IO.Compression.ZstandardStream` en C# à partir de .NET 11. Sinon **la bibliothèque
  dominante de l'écosystème** (§6.4) : libzstd du système en C, la crate `zstd` en Rust,
  `github.com/klauspost/compress/zstd` en Go, `zstd-jni` en Java, ZstdSharp.Port en C# avant
  .NET 11. Zig, dont la bibliothèque standard ne fait que décompresser, est absent, et Nim, dont le
  paquet `zstd` n'active pas la somme de contrôle, aussi (§6.2, §6.4).
- **Paramètres par défaut du niveau**, somme de contrôle et taille du contenu dans la trame.
- **La version de la bibliothèque** réellement appelée est écrite sur la sortie d'erreur
  (`ZSTD_versionNumber()` pour libzstd, la version du module en Go et en C#) et archivée avec les
  résultats (§9.1) : C appelle la libzstd du système, la crate `zstd` compile la sienne
  (`zstd-sys`), `zstd-jni` embarque la sienne. Un écart entre ces builds n'est pas un écart entre
  langages.
- **Interdit** : les dictionnaires, le réglage fin des paramètres, les implémentations écrites pour
  le benchmark.
- La sortie standard doit être identique à `expected.txt` et à celle de `rust-eco-single`
  (`make check ALGO=zstd`).
