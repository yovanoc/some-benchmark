# Journal du benchmark

Historique des mesures et des optimisations, sorti de `SPEC.md` : il n'impose aucune règle.
Les renvois (§…, annexe A) visent `SPEC.md`.

## zstd : notes et mesures d'origine
> Les programmes du tableau sont dans `single/` ; leurs règles sont dans la section single du même algorithme. Le Java
> mesuré ci-dessous (aircompressor) a été remplacé par un appel de libzstd via `java.lang.foreign`.

Compression et décompression Zstandard par l’implémentation en Tenor de `tenor.util.zstd`, comparées à la
bibliothèque de référence libzstd 1.5.7 appelée depuis C et Rust, et à une implémentation en Java pur.

### Travail mesuré

`single/tenor/ZstdBench.tenor` génère deux corpus déterministes de même taille (8 Mio par défaut) :

* `text` : mots d’un petit vocabulaire tirés selon une distribution biaisée, nombres, phrases et lignes de
  72 colonnes au plus ;
* `binary` : enregistrements de 32 octets little-endian (compteur, horodatage à petits écarts, marche
  aléatoire, catégories, étiquettes, octets aléatoires une fois sur deux).

Chaque corpus est compressé aux niveaux 1 et 3 en une seule trame (taille du contenu et somme de contrôle
XXH64 comprises), puis décompressé dans un tableau préalloué ; compresseur et décompresseur sont réutilisés.
Chaque aller-retour est vérifié. Le programme affiche sur la sortie standard les sommes FNV-1a des corpus et
les vérifications (sortie identique pour tous les programmes sauf Java, voir plus bas ; `expected.txt` pour `1 1`) et sur la sortie
d’erreur les tailles, les taux et le meilleur débit de N exécutions (Mo = 10^6 octets).

Arguments : taille des corpus en Mio (8 par défaut), nombre d’exécutions chronométrées (10 par défaut).

```sh
tools/tenorc.sh -o zstd.exe examples/algos/zstd/single/tenor && ./zstd.exe 8 10
clang -O3 examples/algos/zstd/single/c/main.c -lzstd -o zstd-c.exe && ./zstd-c.exe 8 10
cargo build --release --manifest-path examples/algos/zstd/single/rust/Cargo.toml   # puis zstd-rust 8 10
javac -cp aircompressor-0.27.jar -d jz examples/algos/zstd/multi/java/ZstdBench.java
java --sun-misc-unsafe-memory-access=allow -cp "jz;aircompressor-0.27.jar" ZstdBench 8 10
```

* C : libzstd 1.5.7 du paquet MSYS2 mingw64 (décodeur Huffman en assembleur et chemins BMI2 choisis à
  l’exécution), `ZSTD_compress2` avec somme de contrôle et `ZSTD_decompressDCtx`.
* Rust : crate `zstd-sys` 2.0.16 (la liaison utilisée par la crate `zstd`), qui compile les sources C de
  libzstd 1.5.7 (MSVC, sans assembleur). Aucune implémentation en Rust pur n’était disponible hors ligne.
* Java : aircompressor 0.27 (`io.airlift:aircompressor`, du dépôt Maven local), implémentation en Java pur (accès
  mémoire par `sun.misc.Unsafe`, sans code natif), Temurin 25.0.4. Elle ne compresse qu’au niveau 3 : son
  compresseur réalise la stratégie « double fast » du niveau 3 mais pas la stratégie « fast » des niveaux 1 et 2
  (`UnsupportedOperationException`) ; le programme écrit « level 1: unsupported » à la place des deux vérifications
  du niveau 1. Compresseur et décompresseur réutilisés, décompression dans un tableau préalloué.

### Mesures

23 octobre 2026, Intel Core i9-12900K, Windows 10, clang/LLVM 23.1.3, Tenor par le générateur LLVM par
défaut (cible `x86-64-v2` ; « native » : `--target-cpu native`), après les optimisations du générateur et
l’adoption de `tenor.util.Bytes` par `tenor.util.zstd` ([llvm-backend.md](../../docs/llvm-backend.md)). Cinq manches
alternant les cinq programmes, chacune donnant le meilleur de 10 exécutions ; médiane des manches [minimum, maximum],
en Mo/s. Sortie standard identique d’une manche à l’autre pour chaque programme, et identique à celle de Tenor pour C
et Rust. D’autres sessions tournaient sur la machine pendant la série (la série précédente du même jour donnait
3 à 4 % de plus à C comme à Tenor).

| Corpus, niveau | Implémentation | Taux | Compression | Décompression |
| --- | --- | --- | --- | --- |
| text, 1 | Tenor | 2,633 | 256 [249, 257] | 723 [714, 740] |
| text, 1 | Tenor native | 2,633 | 275 [274, 275] | 768 [766, 769] |
| text, 1 | C (libzstd) | 2,636 | 374 [372, 374] | 1364 [1348, 1387] |
| text, 1 | Rust (zstd-sys) | 2,636 | 348 [341, 349] | 1294 [1284, 1306] |
| text, 1 | Java (aircompressor) | — | non disponible ¹ | — |
| text, 3 | Tenor | 2,848 | 187 [182, 188] | 669 [645, 685] |
| text, 3 | Tenor native | 2,848 | 184 [180, 193] | 699 [684, 708] |
| text, 3 | C (libzstd) | 2,851 | 254 [252, 255] | 1244 [1228, 1253] |
| text, 3 | Rust (zstd-sys) | 2,851 | 251 [250, 252] | 1179 [1141, 1198] |
| text, 3 | Java (aircompressor) | 2,833 | 176 [172, 177] | 841 [778, 851] |
| binary, 1 | Tenor | 1,982 | 331 [325, 334] | 737 [716, 739] |
| binary, 1 | Tenor native | 1,982 | 364 [356, 365] | 763 [745, 765] |
| binary, 1 | C (libzstd) | 1,983 | 564 [563, 568] | 1220 [1195, 1221] |
| binary, 1 | Rust (zstd-sys) | 1,983 | 490 [481, 491] | 1065 [1040, 1066] |
| binary, 1 | Java (aircompressor) | — | non disponible ¹ | — |
| binary, 3 | Tenor | 2,017 | 202 [198, 218] | 810 [797, 828] |
| binary, 3 | Tenor native | 2,017 | 203 [202, 213] | 839 [827, 840] |
| binary, 3 | C (libzstd) | 2,018 | 348 [342, 349] | 1345 [1338, 1347] |
| binary, 3 | Rust (zstd-sys) | 2,018 | 323 [312, 327] | 1133 [1107, 1134] |
| binary, 3 | Java (aircompressor) | 2,015 | 172 [169, 178] | 758 [751, 769] |

¹ aircompressor ne réalise pas la stratégie des niveaux 1 et 2.

Tenor atteint 58 à 74 % du débit de compression de libzstd (C) et 53 à 60 % de son débit de décompression, avec des
taux de compression égaux à 0,1 % près (mêmes stratégies et paramètres que la référence). Face à Java pur au niveau 3, Tenor compresse plus vite (106 et 117 %) et décompresse moins vite le
texte (80 %) mais plus vite le binaire (107 %). La cible `native` (BMI2, AVX2) donne +7 à +10 % en compression au
niveau 1 et +3 à +6 % en décompression, et reste neutre au niveau 3. Les trames produites par Tenor sont décodées par
libzstd aussi vite que les siennes. Le tableau ci-dessus précède les optimisations suivantes du même jour.

### Écart avec libzstd

Mesures du 23 octobre 2026 au soir, chaque exécution fixée sur le même cœur performance (processeur logique 6 de
l’i9-12900K, priorité haute ; les cœurs efficaces 16 à 23 faussaient les comparaisons), 9 manches alternées, Tenor
après la fusion du décodage et de l’exécution des séquences, `@NoVectorize` sur ses copies, le nombre premier de
hachage pré-décalé et l’écriture conditionnelle du flux des séquences (+3,8 à +11,6 % sur la version précédente) :

| Corpus, niveau | Compression C → Tenor | Tenor / C | Décompression C → Tenor | Tenor / C |
| --- | --- | --- | --- | --- |
| text, 1 | 376 → 276 Mo/s | 73 % | 1367 → 823 Mo/s | 60 % |
| text, 3 | 258 → 206 Mo/s | 80 % | 1246 → 764 Mo/s | 61 % |
| binary, 1 | 569 → 359 Mo/s | 63 % | 1226 → 790 Mo/s | 64 % |
| binary, 3 | 350 → 233 Mo/s | 67 % | 1353 → 864 Mo/s | 64 % |

Le 24 octobre, Tenor compilé pour `x86-64-v3` (BMI2 et AVX2 ; la cible par défaut de `tenorc` depuis le
24 octobre, D-361), après le tableau de séquences unique (un mot par séquence, comme le `seqStore` de
libzstd : compression +0,9 à +2,9 %) et les copies de 16 octets du décodeur en une lecture et une écriture
`vector<16, uint8>` (décompression +0,5 à +2,4 %), puis leur première copie hors de la boucle comme
`ZSTD_execSequence` (décompression +0,9 à +2,4 %, médianes de deux séries de 21 manches), 15 manches sur le cœur
fixé :

| Corpus, niveau | Compression C → Tenor v3 | Tenor / C | Décompression C → Tenor v3 | Tenor / C |
| --- | --- | --- | --- | --- |
| text, 1 | 370 → 296 Mo/s | 80 % | 1345 → 881 Mo/s | 66 % |
| text, 3 | 259 → 224 Mo/s | 86 % | 1231 → 806 Mo/s | 66 % |
| binary, 1 | 568 → 400 Mo/s | 70 % | 1227 → 841 Mo/s | 69 % |
| binary, 3 | 343 → 249 Mo/s | 73 % | 1329 → 918 Mo/s | 69 % |

Le 25 octobre, après la table de hachage unique, la preuve des index décalés (`findFast`) et l’agrandissement de la
sortie sur le chemin lent du décodeur, 11 manches alternées sur le cœur fixé (processeur logique 14) :

| Corpus, niveau | Compression C → Tenor | Tenor / C | Décompression C → Tenor | Tenor / C |
| --- | --- | --- | --- | --- |
| text, 1 | 377 → 304 Mo/s | 81 % | 1362 → 933 Mo/s | 68 % |
| text, 3 | 257 → 225 Mo/s | 87 % | 1236 → 862 Mo/s | 70 % |
| binary, 1 | 562 → 403 Mo/s | 72 % | 1220 → 865 Mo/s | 71 % |
| binary, 3 | 344 → 255 Mo/s | 74 % | 1350 → 951 Mo/s | 70 % |

Sur `x86-64-v2`, les mêmes changements donnent +1,8 à +3,5 % en compression ; en décompression, −1,4 à +1,1 % selon
les séries, sans écart significatif (bruit d’environ 1 à 2 % dû aux autres compilations de la machine).

Temps par phase pour `8 20` (part de chaque fonction dans un profil par échantillonnage, multipliée par le temps total
mesuré sur le cœur fixé : Tenor 3,77 s, C 2,65 s ; les fonctions statiques de libzstd, inlinées, sont comptées avec
la phase qui les appelle) :

| Phase | Tenor | C | Écart |
| --- | --- | --- | --- |
| Recherche « double fast » (niveau 3, `count` compris) | 1,30 s | 1,05 s | +24 % |
| Recherche « fast » (niveau 1) | 0,69 s | 0,55 s | +25 % |
| Codage entropique de la compression (séquences, Huffman, histogrammes) | 0,74 s | 0,49 s | +50 % |
| Décompression (séquences, copies, Huffman, tables) | 0,85 s | 0,42 s | ×2 |

Causes établies sur le code machine des boucles chaudes :

* **Décalages variables sans BMI2** (réglé depuis par le passage de la cible par défaut à `x86-64-v3`). La cible
  `x86-64-v2` n’a pas `shrx`/`shlx`/`bzhi` : tout décalage d’un
  nombre de bits variable passe par `%cl`, ce qui ajoute des déplacements et des sauvegardes de registres dans les
  boucles d’extraction et d’écriture de bits (décodage des séquences, Huffman, flux des séquences). libzstd choisit à
  l’exécution des versions BMI2 du décodeur et son décodeur Huffman est écrit en assembleur x86-64 (4 flux). La cible
  `native` donne +3 à +6 % en décompression et +7 à +10 % en compression de niveau 1.
* **Pression sur les registres.** Les boucles de Tenor manipulent davantage de tableaux distincts (tables FSE,
  codes, bits supplémentaires, tampons de séquences : 9 dans le flux des séquences) que libzstd, qui passe des
  pointeurs dans des structures : tableaux et longueurs sont relus depuis la pile à chaque itération. Les deux tables
  de hachage de la stratégie « double fast » (niveau 3) forment depuis le 25 octobre un seul tableau (table courte à
  `1 << hashLog`) : un pointeur et une longueur de moins dans la boucle de recherche, compression de niveau 3 +1,6 à
  +2,1 % (texte) et +0,4 à +0,7 % (binaire). Le niveau 1 perd 0,5 à 0,7 % alors que le code machine de `findFast`
  est identique octet pour octet : seule son adresse change (`-falign-loops=32` ne corrige pas l’effet). Le
  décodeur des séquences garde plus de seize valeurs vivantes (environ six passages par la pile par séquence) ;
  libzstd y passe aussi par la mémoire (`seq_t`), et son point le plus chaud reste la copie de 16 octets d’une
  correspondance, qui lit la sortie qu’elle vient d’écrire.
* **Tables de décodage** (corrigé depuis) : chaque entrée occupait deux mots de 8 octets (valeur et masques), soit six
  lectures par séquence. Une entrée de 8 octets comme `ZSTD_seqSymbol` (base, bits supplémentaires, bits d’état et
  leur masque, état suivant ; trois lectures) donne +1,4 à +1,8 % en décompression (médianes de deux séries de 21 et
  31 manches, cœur fixé). Les longueurs et le décalage y sont lus sans masque, comme `BIT_lookBits` ; lire aussi les
  états ainsi (sans masque) perdait 0,7 % sur le binaire de niveau 1 (t = −2,9) : la mise à jour des états, qui mène à
  l’entrée suivante, garde un décalage et un masque.
* **Table Huffman à résolution fixe** (corrigé depuis) : indexée par les 11 bits suivants quelle que soit la longueur du
  plus long code, son index est un décalage constant (53) au lieu d’un décalage variable par symbole : décompression
  +0,5 à +0,9 % (médianes de 21 manches).
* **Part de BMI2 mesurée** : la même version compilée pour `x86-64-v3` (BMI2, AVX2) gagne +5,2 à +8,8 % en compression
  et +2,0 à +3,7 % en décompression sur `x86-64-v2` ; C reste devant de 25 à 63 %. Le multiversionnement des boucles
  chaudes n’effacerait donc qu’une partie de l’écart.
* **Spécialisation.** libzstd compile une fonction de recherche par longueur minimale de correspondance (modèles
  de fonctions) ; Tenor n’en a qu’une, paramétrée. Le pré-décalage du nombre premier a retiré l’un des deux décalages
  variables du hachage ; il reste celui du `hashLog`, comme dans libzstd. Borne mesurée de la spécialisation (les
  multiplicateurs fixés en constantes) : +0,4 % sur un cas, −0,4 à +0,2 % ailleurs ; un multiplicateur de 64 bits
  occupe de toute façon un registre sur x86-64. Non retenue.
* **Points de sûreté.** Les boucles de recherche, qui appellent `count`, testent une demande de point de sûreté à
  chaque itération ; libzstd n’en a pas.

Contrôles d’indices des tables de hachage prouvés sans masque (25 octobre) : l’analyse des plages de `LRange`
reconnaît `x >> (64 - k)` sous un test `t.length >= (1 << k)` et garde les faits des indices reportés d’une itération
à l’autre (`hash0 = hash1`) ; `findFast` passe de 9 à 4 sites de contrôle, compression de niveau 1 +0,8 à +1,5 %
(deux séries de 21 manches, cœur fixé). Le même test placé dans `findDoubleFast` y retire 4 contrôles mais ralentit
le niveau 3 de 5 à 8 % : n’importe quelle condition ajoutée avant sa boucle (bornes des logarithmes seules, ou
longueurs seules) suffit à déplacer l’allocation des registres de LLVM (davantage de passages par la pile, une chaîne
de copies entre registres à chaque itération) ; non retenu. Hypothèses écartées par mesure : les contrôles d’indices
des tables de hachage masqués par `& (length - 1)` (prouvés : aucun gain) et des tables de symboles FSE (gain de 0,2 à 0,8 % mais décompression −0,8 % par effet de
placement), le coût des appels à `count` et `copyLiterals` (inlining forcé : −2,3 à +1,1 %), un test de plage unique
avant les copies de 16 octets ou la sortie de leur première copie hors de la boucle (décompression −2 à −6 %). Essais
du même soir, non retenus : appels aux intrinsèques et aux naturels purs comptés comme des feuilles pour les sondes de
pile (compression +0,3 %, décompression −0,6 à −1,3 %), test de plage unique des copies de 16 octets sous
`@NoVectorize` (neutre à −0,5 %). Le 24 octobre, non retenus : les six tables de l’encodeur des séquences réunies en deux tableaux
(paramètres passés sur la pile ; neutre), et les opérations vectorielles comptées comme sans point de sûreté dans
`LPoll` (les copies deviennent des boucles quiescentes, dont l’entrée et la sortie coûtent plus qu’un poll pour une
ou deux itérations : décompression −1,4 à −2,3 %). Le 24 octobre, non retenus non plus : le rechargement conditionnel du
milieu de séquence de `ZSTD_decodeSequence` (binaire de niveau 1 +1,1 %, texte de niveau 1 −0,3 à −0,4 %), et la
comparaison exacte signé/non signé émise en ligne au lieu de `tn_ir_cmp_su` (déjà inlinée depuis l’unité de support :
compression binaire de niveau 3 −1,1 à −1,9 %). Le 25 octobre, non retenus : la borne inférieure d’une longueur (`dt.length >= 2048`) utilisée dans la
preuve des accès (décodeur Huffman à quatre flux : 20 contrôles à 0, temps inchangés, |t| < 1,1), `-O3` au lieu de
`-O2` pour le code généré (décompression du texte −1,2 à −1,7 %), et les copies du décodeur par 32 octets par
itération comme `ZSTD_wildcopy` (décompression −2,7 à −4,7 % : la plupart des copies sont courtes). Retenu le même jour : dans
`decodeExecute`, l’agrandissement de la sortie passe sur le chemin lent (le chemin rapide implique déjà la place,
`fastEnd <= o.length - 32`) ; le chemin chaud perd un test et un appel possible : décompression +1,3 à +2,7 % (trois
séries de 15 à 21 manches). Non retenus : ne pas mettre à jour les états après la dernière séquence comme
`ZSTD_decodeSequence` (texte −0,4 à −0,8 %), sortir de la boucle de `findDoubleFast` la mesure et l’écriture des
correspondances (dans le bruit). La fragilité de l’allocation des registres reste forte : retirer du décodeur une
variable locale inutilisée (`litLast`) y coûtait 3 %, sans autre changement du code source. Essais suivants, non retenus : PGO
(`--profile-generate` / `--profile-use`, même entraîné sur la charge mesurée : compression de niveau 3 −7 à −13 %),
décodeur Huffman à deux symboles par lecture comme `HUF_decompress4X2` (binaire −6 %), boucles de copie vectorielles
en strip-mining (un poll toutes les 1024 itérations : décompression −7 à −14 %, le compteur coûte plus qu’un poll pour
une ou deux itérations). Les polls pèsent pourtant : sans aucun poll (exécutable d’essai, non livrable), la
décompression gagne 5,5 à 13,8 % ; marquer le chemin lent `cold` ou restreindre ses effets mémoire ne change rien,
le coût est le poll lui-même dans des boucles de quelques instructions. Retenu ensuite (D-365) : les boucles dont
l’analyse des plages prouve au plus 1024 itérations, de corps sans point de sûreté (opérations vectorielles comprises),
n’ont plus de poll — la latence garantie est celle d’une boucle strip-minée — et le chemin rapide du décodeur se limite
aux longueurs de 8192 octets (au-delà, `System.arraycopy`) : décompression +5,7 % (text1), +6,8 % (text3), +2,0 %
(binary1), +0,8 % (binary3, dans le bruit), compression inchangée ; suite Benchmarks Game neutre (k-nucléotide et
revcomp : IR identiques, bruit).

## Journal du tableau opt

Features gardées par algorithme et par langage, et portages essayés d'un langage à l'autre avec
leurs mesures. Ce journal n'ajoute aucune règle (voir §5.4).

> Les programmes opt qui recopient leur single ou leur multi sont listés dans `opt-copies.txt` ;
> le §5.4 ne les admet que si aucune famille ne gagne 3 %, essais et mesures consignés ici (état
> du tableau ci-dessous : 2026-12-21).

### Ce que chaque benchmark exploite

« Pris un par un » : chaque thread prend la tâche suivante à un compteur atomique (ou le pool la lui
donne), si bien que les threads libres prennent le reste quand une tâche est longue.

| Benchmark | Features utilisées |
|---|---|
| binarytrees | blocs d'environ it / 8T arbres de chaque profondeur pris un par un, les plus profonds d'abord, l'arbre d'étirement parmi les tâches, l'arbre de longue durée fait d'abord par le thread principal : C, Nim, Tenor et Zig. Avec une région par arbre en Tenor, un `FixedBufferAllocator` par thread vidé après chaque arbre en Zig (l'`ArenaAllocator`, protégé par des atomiques, est environ 4 fois plus lent), un `obstack` par thread en C, `{.acyclic.}` sur le nœud en Nim (ORC ne cherche pas de cycle dans un arbre, -10 %). Copies du multi : Rust, Go et Java (pas d'arène standard ; blocs dynamiques de 0,98 à 1,07 × le multi, `sync.Pool` +64 % en Go) ; copie du single : C# (le ramasse-miettes par défaut arrête tous les threads) |
| fannkuchredux | `256 × BENCH_CPU` blocs de permutations pris un par un : C#, Java et Zig (Java non conforme, voir « fannkuchredux après Tenor 2026.12.41 »). Copies du multi : C, Rust, Go, Nim et Tenor (les blocs dynamiques y font de 0,98 à 1,02 × le multi : chaque permutation coûte à peu près autant, le découpage statique est déjà équilibré) |
| fasta | les séquences aléatoires par blocs de 16 384 lignes, en pipeline à trois étages simultanés : un thread tire le bloc k+1, le thread principal écrit le bloc k-1, et les threads libres choisissent les nucléotides du bloc k par séries de 256 lignes prises à un compteur atomique ; la répétition ALU reste sur le thread principal. En C#, `RandomNext()` est inliné sur demande (`AggressiveInlining`, -3 %). L'alphabet en tableau de structs n'est plus gardé nulle part. Une table indexée par l'état du générateur (139 968 entrées) remplacerait la recherche linéaire : elle change le travail, interdite pour tous (voir le critère) |
| knucleotide | la table de la section single de son algorithme (annexe A) dans tous les langages. « Blocs » : les positions de chacune des 7 tâches (2 tables de fréquences, 5 motifs) coupées en `BENCH_CPU` blocs comptés chacun dans sa propre table, tous pris un par un dans une même file, les plus grands k d'abord ; le thread qui finit le dernier bloc d'une table additionne ses blocs et écrit ses lignes dans son propre tampon, affiché dans l'ordre : C, Rust, Zig, Java et Nim. En plus, k constant à la compilation dans la boucle de comptage (famille 2) : `always_inline` à un appel par k en C, générique sur k en Rust, `comptime` en Zig, paramètre `static` en Nim. Copies du multi : C#, Go et Tenor (les blocs : de 0,99 à 1,00 × le multi). « Une tâche par k » (chaque tâche comptant sa table entière) essayé en C : plus lent que le multi, la table k = 18 comptée sur un seul thread |
| mandelbrot | `64 × BENCH_CPU` blocs de lignes pris un par un |
| revcomp | recouvrement : dès qu'une séquence est complète, des threads la remplissent et l'écrivent pendant que le thread principal compacte la suivante, attendus avant la séquence d'après : C, Rust et Java. Copies du multi : C#, Tenor, Go, Nim et Zig (le recouvrement y fait de 0,98 à 1,03 × le multi : trois séquences et un temps dominé par les entrées-sorties) |
| spectralnorm | aucune : les 8 programmes sont des copies du multi. Threads créés une fois avec une barrière (C : `pthread_barrier` puis OpenMP, Rust, Java avec un `Phaser`, C#), pool de `std.Io.Threaded` en Zig, lignes prises à un compteur atomique en Go : de 0,98 à 1,08 × le multi ; Nim et Tenor n'ont pas de barrière standard (pool de Tenor : 1,21 s contre 1,17 s) ; `AggressiveInlining` sur `A(i, j)` en C# : sans gain, avec les threads créés une fois |
| bignums | les répétitions l'une après l'autre ; dans chacune, ses 4 calculs indépendants sur les threads standard (goroutines en Go), chacun avec ses propres entiers ; les lignes de la dernière répétition sont affichées ; l'arithmétique multiprécision reste celle du single |
| jsonparse | les 10 tours l'un après l'autre (§5.4) ; dans chacun, l'analyse reste séquentielle et le parcours du tableau des enregistrements est coupé en `BENCH_CPU` blocs, chacun sur son thread : C, Rust, Nim (avec `{.acyclic.}` sur le nœud) et Zig (avec un `FixedBufferAllocator` pour l'arbre, vidé après chaque tour : 0,449 × le single, contre 0,97 avec le parcours seul). Copies du single : C#, Go et Java (le parcours parallèle : de 0,99 à 1,00 × le single, l'analyse domine ; la paralléliser demanderait une passe de plus sur le texte), Tenor (parcours parallèle et régions plus lents) |
| jsonserialize | les 10 tours l'un après l'autre (§5.4) ; dans chacun, le générateur tourne sur le thread principal et garde ses tirages, `BENCH_CPU` threads construisent chacun un bloc contigu d'enregistrements, et le sérialiseur écrit un tableau d'au moins PAR_MIN éléments par blocs, chacun dans son propre tampon, mis bout à bout dans l'ordre : C, Rust, Zig, Go, Java et C#. Nim : un thread par bloc construit, écrit puis libère son bloc (libérer un nœud depuis un autre thread passe par le chemin lent de l'allocateur de Nim). Tenor : l'arbre de chaque tour dans une région, libérée d'un coup après l'écriture (famille 7) |
| nbody | disposition mémoire : `struct Body` dans le tableau en Tenor (-5 % ; `new<aos>` et `new<stack>` identiques, `new<soa>` 2,3 fois plus lent), `object` au lieu de `ref object` en Nim, structure de tableaux de `double` en Java (-9 %). Copies du single : C, Rust, Zig, Go et C# (types valeur déjà présents ou sans gain : `struct Body` en C# 0,994 × le single ; la structure de tableaux essayée sans gain : Go et C# dans le bruit, C +28 %, Rust +73 %, Zig 2,1 fois plus lent : un struct laisse le compilateur traiter vx, vy, vz ensemble ; Nim +5 %) |
| pidigits | aucune : calcul séquentiel sur les entiers multiprécision écrits à la main, programme identique au single |
| threadring, virtualthreads | pas de tableau optimisé : ce sont déjà des benchmarks de concurrence |

### Portages d'un langage à l'autre

Chaque optimisation gardée dans un langage a été essayée dans les autres langages qui ont la même
feature. Protocole : même sortie à l'octet près, hyperfine avec `BENCH_CPU=3` sur les cœurs 1 à 3
à la taille du tableau optimisé, et une seconde mesure à l'ordre inversé quand l'écart est proche
du bruit. Un changement n'est gardé que s'il gagne.

Gardés :

| Portage | D'où | Vers | Gain |
|---|---|---|---|
| alphabet de fasta en tableau de `struct Symbol` | Tenor | C | -3,8 % (2,99 → 2,88 s) |
| `AggressiveInlining` sur `RandomNext()` de fasta | C# spectralnorm | C# fasta | -3 % (deux mesures, deux ordres) |
| une région ou arène par tâche | Tenor, Zig, C binarytrees | Nim binarytrees, par `{.acyclic.}` | -10,2 % (4,21 → 3,78 s) |

Essayés puis retirés :

| Portage | Vers | Résultat |
|---|---|---|
| alphabet de fasta en tableau de structs | Go, C# | Go +8,3 % ; C# -1,7 %, dans le bruit |
| `AggressiveInlining` sur `Code(byte)` de knucleotide | C# | -0,4 % : le JIT l'inlinait déjà |
| structure de tableaux de nbody (Java, -9 %) | C, Rust, Zig, Go, C#, Nim | Go -0,7 % et C# +0,5 % (bruit) ; Nim +5 %, C +28 %, Rust +73 %, Zig 2,1 fois plus lent : un struct laisse le compilateur traiter vx, vy, vz ensemble |
| `sync.Pool` pour les nœuds, à défaut d'arène | Go binarytrees | +64 % (9,98 → 16,3 s) : chaque `Get` et `Put` coûte plus qu'une allocation du runtime, et le ramasse-miettes vide le pool à chaque cycle |
| `restrict` sur les boucles qui écrivent des `char` | C fasta, revcomp | +1,0 % et -0,5 % |
| threads virtuels (un par tâche) au lieu du pool fixe | Java, 12 programmes | de -4,8 % à +4,1 %, rien qui tienne à l'ordre inversé (au mieux -1,4 %) |
| `VirtualThread.spawn` et `TaskScope` au lieu de `Thread` et `ThreadPool` | Tenor, 12 programmes | aucun gain (zstd -2,4 %, puis -1,3 % à l'ordre inversé) ; fasta +16 %, knucleotide +30 %, revcomp +13 % |

Les threads légers ne gagnent rien ici : ces programmes ont autant de tâches de calcul que de
cœurs, alors qu'un thread léger sert quand des milliers de tâches attendent des entrées-sorties.

Non portés, avec la raison :

- **Le pool persistant** (des threads créés une fois et réutilisés, au lieu de threads créés
  puis détruits à chaque produit ou séquence) en revcomp (Rust, Zig, Nim, Go, Tenor) : 9
  créations de thread ; gain attendu sous 1 %, non codé par décision. En spectralnorm (environ
  120 créations pour une seconde de calcul), il a été codé puis mesuré le 2026-12-21 : Rust
  0,998 et Zig 0,994 × le multi, sans gain (section « Opt sans gain » plus bas) ; Go garde déjà
  ses threads d'un produit à l'autre, et Nim n'a pas de barrière standard.
- **L'arène réutilisée en Zig bignums** : les grands entiers sont réécrits en place et
  réalloués seulement quand ils grandissent ; gain attendu sous 1 %.
- **Les arènes** en Rust, Go, Java et C# : aucune dans la bibliothèque standard. Java et
  C# en ont l'équivalent automatique : la jeune génération de leur ramasse-miettes alloue par
  incrément d'un pointeur dans une zone réutilisée.
- **Les régions de Tenor hors de binarytrees** : une région ne reçoit que les objets créés par
  `new<region(r)>`, pas ceux du parseur JSON de la bibliothèque standard.
- **`{.acyclic.}` ailleurs en Nim** : les autres types `ref` de ses programmes viennent de la
  bibliothèque standard (`JsonNode`).
- **L'inlining forcé en C, Rust, Zig et Nim** : les binaires n'ont plus de symbole pour
  `A(i, j)` de spectralnorm, le compilateur l'a déjà inliné.
- **`@Align(CacheLine)` de Tenor contre le faux partage**, ou un bourrage équivalent ailleurs :
  les résultats par thread ne sont écrits qu'une fois par bloc.
- **La monomorphisation** : Rust, Zig, C#, Nim et Tenor ne boxent déjà pas ; la table de
  knucleotide imposée par la section single de son algorithme (annexe A) range déjà clés et
  comptes dans des tableaux primitifs, sans boxing, y compris en Java.
- **`new<soa>` de Tenor** : plus lent partout où il a été essayé (nbody 2,3 fois, fasta +9 %), à
  cause d'un bug du compilateur. Dès qu'un programme crée un tableau `new<soa>` d'un struct,
  chaque accès `t[i].f` teste à l'exécution la disposition du tableau, et LLVM ne sort ce test
  que des boucles simples. À reprendre quand le compilateur sera corrigé.

Tenor n'offre ni contrôle de l'inlining ni annotation d'aliasing.

Seule différence de style restante, sans effet mesurable : Rust mandelbrot distribue ses 192
blocs de lignes par un itérateur protégé par un `Mutex`, les autres langages par un compteur
atomique.

### Programmes Rust réécrits selon SPEC.md (2026-12-17)

Les programmes d'avant SPEC.md, toutes langues, sont dans `algos-old/` : ce sont eux que décrivent
les lignes ci-dessus. Rust, programme de référence de chaque tableau, a été réécrit le premier.
Mesure indicative, à refaire sur la machine du banc selon le §9.1 : Mac arm64 (8 cœurs
performance), `BENCH_CPU=8` sans épinglage, hyperfine avec 2 manches de chauffe et 10 mesurées,
rapport des médianes et son intervalle à 95 % par bootstrap.

| Algorithme | Features de l'opt Rust | Contre | Opt / meilleur |
|---|---|---|---|
| bignums | les quatre calculs d'un tour pris un par un, au plus min(`BENCH_CPU`, 4) threads ; les tours l'un après l'autre | single | 0,900 [0,896 ; 0,903] |
| binarytrees | blocs d'arbres pris un par un, les plus profonds d'abord, arbres d'étirement et de longue durée compris | multi | 0,588 [0,568 ; 0,619] |
| fannkuchredux | `256 × BENCH_CPU` blocs de permutations pris un par un | multi | 0,958 [0,947 ; 0,971] |
| fasta | en chaîne : tirage du bloc k+1, recherche du bloc k par lots de 256 lignes pris un par un, écriture du bloc k-1 | multi | 0,805 [0,763 ; 0,813] |
| jsonparse | parcours de l'arbre en `BENCH_CPU` blocs contigus ; l'analyse reste séquentielle | single | 0,976 [0,969 ; 0,982] |
| jsonserialize | tirages dans l'ordre sur le thread principal ; construction, écriture et libération en blocs parallèles ; CRC à la fin | single | 0,270 [0,263 ; 0,276] |
| knucleotide | `7 × BENCH_CPU` blocs pris un par un, les plus grands k d'abord, fusion par le thread du dernier bloc ; comptage générique sur `const K` | multi | 0,772 [0,756 ; 0,787] |
| mandelbrot | `64 × BENCH_CPU` blocs de lignes pris un par un | multi | 0,698 [0,665 ; 0,720] |
| revcomp | lecture et traitement en recouvrement : une séquence complète est remplie et écrite pendant que la suivante est compactée | multi | 0,962 [0,928 ; 0,984] |
| spectralnorm | threads créés une fois, une `Barrier` entre les 40 produits, les blocs du multi | multi | 0,987 [0,971 ; 1,009] |
| nbody | aucune : le programme single | single | 1,016 [0,998 ; 1,045] |
| pidigits | aucune : le programme single | single | 0,988 [0,974 ; 0,995] |

- **nbody et pidigits** sont des copies du single, le cas que prévoit le §5.4. nbody : chaque pas
  dépend du précédent et n'a que 10 paires ; la structure de tableaux a déjà coûté +73 % en Rust
  (plus haut). L'ordre des champs et `#[repr(align)]` n'ont pas été essayés. pidigits : le seul
  travail indépendant d'un pas, les divisions de d3 et d4, dure quelques microsecondes.
- **spectralnorm** gagnait 2,7 % à la première mesure (0,973 [0,935 ; 1,002]). Remesuré en deux
  séries de 10 manches, multi puis opt (0,980), puis opt puis multi (0,989) : les deux réunies
  donnent 0,987 [0,971 ; 1,009], et l'intervalle touche 1. Une manche ne dure ici que 136 ms à la
  taille 5500, ce qui élargit l'intervalle. Sous le seuil du §5.4 : à trancher sur la machine du
  banc ; s'il n'y gagne pas 3 %, l'opt redevient une copie du multi.
- **jsonparse** gagnait 3,5 % (0,965 [0,937 ; 0,976]) avant les contrôles d'erreur d'A.5
  (dépassement de l'int64, demi-paire de substitution isolée), ajoutés au single comme à l'opt.
  Remesuré ensuite en deux séries de 10 manches, single puis opt (0,985), puis opt puis single
  (0,968) : le programme passé en second perd environ 1 %. Les deux séries réunies donnent
  0,976 [0,969 ; 0,982], sous le seuil du §5.4. À trancher sur la machine du banc, comme
  spectralnorm : s'il n'y gagne pas 3 %, l'opt redevient une copie du single.
- mandelbrot et fasta partagent leurs blocs par un itérateur protégé par un `Mutex`, pas par un
  compteur atomique : Rust sûr ne donne pas de `&mut` disjoints depuis un indice atomique.

### Décisions du 2026-12-18 (SPEC.md)

- **zstd, Nim absent** (§6.2, §6.4, A.16) : le paquet `zstd` 0.9.0 compresse par
  `ZSTD_compressCCtx`, qui ignore tout paramètre sauf le niveau, et ne peut donc pas activer la
  somme de contrôle qu'exige A.16. Le programme la réglait par deux `importc` déclarés par lui
  (`ZSTD_CCtx_setParameter`, `ZSTD_compress2`) : une liaison écrite pour le benchmark, que le §6.2
  refuse. Programme `algos/zstd/eco-single/nim` retiré, jamais compilé ni mesuré.
- **spectralnorm opt, Nim : copie du multi.** Le seul gain de la famille 1 ouvert à cet opt, des
  threads créés une fois et une barrière entre les 40 produits (le gain cherché en Rust, voir plus
  haut), demande une barrière de la bibliothèque standard ; celle de Nim n'en a pas, et une
  barrière faite d'un `Lock` et d'une `Cond` de `std/locks` est écrite à la main. L'inlining de
  `A(i, j)` (famille 4) n'apporte rien : le compilateur l'inline déjà (plus haut). Aucune mesure :
  Nim n'a pas encore été compilé sur la machine du banc.
- **spectralnorm opt, C** : la barrière faite main (mutex, variable de condition, compteur de
  phase), écrite parce que macOS n'a pas `pthread_barrier_t`, est remplacée par `pthread_barrier_t`
  de POSIX. Seule la machine du banc, sous Linux, compte. Sortie identique au multi à la taille
  1000 avec `BENCH_CPU` = 1, 3 et 8 ; pas encore chronométré.
- **binarytrees opt, C** : le repli sur `malloc` pour les systèmes sans `obstack` (macOS) est
  retiré. La première zone de l'obstack, dimensionnée pour un arbre d'étirement et vidée après
  chaque arbre, est une arène réutilisée, que la famille 7 du §5.4 permet. Sortie identique au
  single à la profondeur 12 avec `BENCH_CPU` = 1 et 4.
- **virtualthreads, Nim** (A.15) : le verrou imposé, un `Future[void]` commun, coûte O(n²) en Nim
  2.4. Le temps de Nim n'est pas publié, sa mémoire par tâche l'est.
- **virtualthreads, Tenor** (A.15) : verrou `CompletableFuture` (complété une fois, attendu par
  `get`), `join` de chaque thread. `tenor.util.concurrent` n'a ni `CountDownLatch` ni barrière
  (vérifié avec `tenorc` 2026.12.27).
- **Boucles d'événements C** (A.14, A.15) : appels fixés tels que les programmes les utilisent ;
  libuv utilise `uv_idle_t` en threadring et `uv_async_t` en virtualthreads, raison écrite dans
  A.14.

### Programmes Tenor du 2026-12-18

Les 44 programmes Tenor manquants sont écrits selon SPEC.md (annexe A), avec le Java du même
tableau pour modèle. Tous compilent (`tenorc` 2026.12.27, LLVM, `-O3`, x86-64) et passent
`make check`, y compris à la taille du banc ; ceux qui lisent `BENCH_CPU` ont été vérifiés avec
1, 3 et 8. Aucun n'est encore chronométré : les choix d'opt ci-dessous restent à confirmer sur la
machine du banc (seuil de 3 % du §5.4).

- **Opt, famille 1** (threads standard `Thread`, compteur `AtomicInt64`), comme les opt Java :
  knucleotide (`7 × BENCH_CPU` blocs pris un par un, les plus grands k d'abord, fusion par le
  thread du dernier bloc), bignums (les quatre calculs d'un tour, au plus min(`BENCH_CPU`, 4)
  threads), jsonparse (parcours d'un tableau d'au moins 256 éléments en `BENCH_CPU` blocs ;
  analyse séquentielle), jsonserialize (tirages gardés par le thread principal, construction et
  écriture en `BENCH_CPU` blocs). Mêmes répartitions qu'en Java, mais un `Thread` créé par bloc au
  lieu d'un pool.
- **Opt, copies** : pidigits Tenor est une copie du single (calcul séquentiel, comme en Rust) ;
  spectralnorm Tenor est une copie du multi (pas de barrière dans `tenor.util.concurrent` ; le pool
  était plus lent : 1,21 s contre 1,17 s, plus haut).
- **zstd, Tenor** : `tenor.util.zstd` écrit par défaut la somme de contrôle et la taille du contenu
  (descripteur de trame 0xA4, vérifié aux niveaux 1 et 3) ; il n'a ni réglage de la somme de
  contrôle ni appel qui donne sa version : la sortie d'erreur nomme la bibliothèque standard, dont
  la version est celle de la chaîne Tenor archivée avec les résultats.
- **bignums eco-single, Tenor** : `BigInteger.divide` n'accepte qu'un `BigInteger` ; les divisions
  par un petit entier passent par `BigInteger.fromExact(k)`, ce qu'A.1 permet.
- **Pièges du langage rencontrés** : `mask` est un mot réservé ; un `char` ne se compare qu'à un
  `char` (l'analyseur de jsonparse compare les octets à leurs codes ASCII).

### BENCH_CPU de référence : 3 (2026-12-19)

Le PC du banc (i7-8550U) a 4 cœurs physiques, 8 avec le SMT. `BENCH_CPU=8` épinglait donc les
deux CPU logiques de chaque cœur, contre le §7 (un CPU logique par cœur). La référence passe à
`BENCH_CPU=3` pour multi, opt et eco-multi, sur les cœurs 1 à 3, le cœur 0 laissé au système
(SPEC §7, défaut du Makefile, README). single, eco-single et threadring restent à 1. Les mesures
à 8 des 18 et 19/12 (fichiers `results-*-cpu8`) ne servent pas au rapport v1.8.

### Opt Tenor : régions, et coût d'AtomicInt64 (2026-12-19)

Mesures indicatives sur le PC du banc (tenorc 2026.12.40, 2 ou 3 exécutions chacune, sans
hyperfine ; single sur le cœur 1, opt avec `BENCH_CPU=3` sur les cœurs 1 à 3), taille du banc.

- **AtomicInt64** : sa seule présence dans le programme ralentit l'arithmétique de bignums de 40 %
  (single 5,9 s ; single plus un `Thread` jamais lancé 6,2 s ; plus un `AtomicInt64` 8,4 s). Ce
  n'est pas un coût général : le même ajout aux single de fasta, knucleotide, mandelbrot,
  fannkuchredux et binarytrees ne change rien (±3 %, single seul et single plus `AtomicInt64`,
  3 exécutions alternées). Cause non trouvée, propre à bignums (peut-être une décision du
  compilateur sur les champs de `Big`). À 1 thread, les opt de fasta (+55 %) et knucleotide (+57 %)
  sont plus lents que le single, mais leurs multi, sans atomique, le sont plus encore (+63 %, +80 %).
  Ce n'est pas le découpage en blocs (corrigé le 2026-12-20, voir « Tenor : le code d'un `Thread`
  est plus lent »).
- **bignums** (famille 1) : les quatre calculs d'un tour répartis à l'avance sur min(T, 4) threads,
  sans compteur atomique : 4,93 s contre 5,92 s en single (−17 %). L'ancienne version, au compteur
  atomique, prenait 7,3 s. Les régions n'ont pas été essayées : l'arithmétique alloue peu (des
  tableaux de limbs qui doublent).
- **jsonserialize** (famille 7) : l'arbre de chaque tour dans une région, les listes en tableaux
  doublés dans la région (une `ArrayList` garde son tableau dans le tas, refusé par REG020) :
  5,25 s contre 6,9 s en single (−24 %). Il faut 768 octets de région par enregistrement (512
  manquent) ; 1024 réservés.
- **jsonparse** : aucune famille ne gagne 3 %, le programme opt est la copie du single. Régions
  (famille 7, mêmes listes) : 5,54 s contre 5,40 s (+2,6 %) ; l'analyse séquentielle prend 4,1 s
  des 5,7 s, et réserver une région plus grande coûte du temps (8 octets de région par octet de
  texte : 5,6 s ; 16 : 6,6 s). Parcours parallèle (famille 1, ancien opt) : 15,6 s, et avec les
  régions il est impossible (REG020 : un nœud de région ne passe pas à un autre thread). Les tours
  en parallèle sont interdits par le §5.4.
- **Régions, limites rencontrées** : une méthode qui range un objet de région dans un tableau reçu
  en paramètre est refusée (REG025) : l'ajout aux listes est écrit en ligne ; un tableau de `struct`
  demande un constructeur sans argument ; la syntaxe de remise à zéro d'une région n'a pas été
  trouvée (`r.reset()`, `reset(r)` refusés).

### Boucles d'événements exclues de threadring et virtualthreads (2026-12-19)

Décision : une boucle d'événements n'est pas une tâche légère (SPEC §5.1). Elle n'appelle que des
rappels, sur un seul thread ; une tâche légère est suspendue et reprise par un ordonnanceur, avec sa
pile ou son état. Elle est exclue des deux algorithmes, aux tableaux langage pur comme écosystème.

- **Nim** : absent de threadring et virtualthreads (multi et eco-multi). Sa bibliothèque standard
  n'a que `asyncdispatch` (boucle d'événements) et `std/coro` (coroutines à pile, mais « API
  instable », à activer par `-d:nimCoroutines`, sans canaux) ; un thread du noyau par tâche reste
  exclu (§5.1). Les quatre programmes Nim sont supprimés.
- **C, eco-multi** : libevent, libev et libuv (6 programmes) supprimés. libdill 2.14 (coroutines à
  pile) a été essayé le 2026-12-19 puis retiré le 2026-12-20 : il n'est pas dans Debian sid, donc
  sans usage mesurable (§6.2), comme libmill, libco, libaco, libtask et GNU Pth ; npth (7 dépendants,
  tous de GnuPG) repose sur les threads du noyau. Décompte fait sur l'index `Packages` de sid main
  amd64 du 2026-12-19, qui redonne les chiffres de libevent (67), libev (47) et libuv (43). C est
  absent des deux algorithmes (niveau 4 : `ucontext` demanderait un ordonnanceur écrit à la main).
  Mesures de l'essai libdill, pour mémoire : virtualthreads à n = 1 000 000, 4,5 s et 4 Gio de pic
  RSS (une page touchée par coroutine), les piles découpées dans un seul `mmap` car une projection
  par coroutine dépasse `vm.max_map_count` ; libdill 2.14 ne compile qu'avec clang et `-std=gnu17`.
- **Restent** : C# (`async`, ordonnancé sur le pool de threads) et tokio (runtime multithread) :
  des tâches sans pile propre, mais réparties par le runtime sur ses threads porteurs, pas une
  boucle d'événements sur un thread.

### Revue des résultats anormaux (2026-12-20)

Relevé sur le run cpu8 du 2026-12-19, puis mesuré à nouveau à BENCH_CPU=3 sur le PC du banc
(`taskset`, une mesure ou deux, hors hyperfine).

- **nbody, C 1,7× plus lent que Zig et Rust** (même LLVM, même code) : avec des indices `int`, clang
  laisse rouler la boucle des dix paires ; en `size_t`, comme Rust et Zig, il la déroule. single
  1,37 s → 0,98 s (Zig 0,82 s). `-fno-math-errno` ne change rien (1,39 s). Corrigé dans single et opt.
- **virtualthreads, Java 45 s** : le `CountDownLatch` réveille ses attentes l'une après l'autre,
  chaque tâche réveillée réveillant la suivante. Avec un `CompletableFuture` complété une fois,
  25,5 s → 13 s à n = 1 000 000 (3 cœurs). Reste 11,5 s dans les `join` : coût du runtime des threads
  virtuels (montage et démontage des piles), pas du programme. Corrigé dans multi et eco-multi,
  appels de A.15 mis à jour.
- **binarytrees multi, C/Rust/Zig plus lents que leur single** : artefact de 8 threads sur 4 cœurs
  SMT. À 3 cœurs, n = 19 : C single 9,6 s, multi 4,8 s ; Rust 6,3 s, Zig 5,1 s, Go 4,8 s, Java 1,4 s.
  L'écart avec Java est celui de `malloc`/`free` nœud par nœud contre un ramasse-miettes, voulu par
  A.2. `MALLOC_ARENA_MAX=1` : 50 s (les arènes par thread de glibc font déjà le travail). Pas de
  changement.
- **Tenor 2 à 2,5× plus rapide que C, Rust, Zig et Go** (fasta, mandelbrot, fannkuchredux) : le temps
  croît avec n comme celui du C (fasta ×4, mandelbrot ×4, fannkuchredux ×11), la sortie est
  identique, et le binaire n'embarque pas de table précalculée (`.rodata` de 22 Kio). tenorc
  vectorise en SSE2 des boucles que clang laisse scalaires (mandelbrot : 94 instructions `pd`
  contre 0) et garde la division exacte (`divsd`). Optimisation du compilateur, permise par §7.
  Pas de changement.
- **regexredux eco-multi, Rust et Tenor sans gain** : la tâche 0 (les cinq remplacements en chaîne)
  prend 1,86 s sur 2,3 s en Rust ; à T = 3 elle est dans le premier bloc, et le découpage statique
  de A.11 ne la sépare qu'à T ≥ 6. Le C gagne parce que ses comptages PCRE2 dominent. Pas de
  changement.
- **regexredux eco, Tenor 2× plus rapide que Rust** : les deux programmes sont idiomatiques
  (`replace_all` de `regex` 1.11.1, sans `$` donc sans expansion) ; écart de moteur. Pas de changement.
- **spectralnorm, Zig 2,5× plus lent que C** : ce sont les vérifications de `ReleaseSafe`. Avec
  `+%`/`*%` (diagnostic seulement), 2,07 s → 1,06 s : les débordements comptent pour 1 s, les bornes
  pour le reste (C 0,84 s). C'est le coût que §7 veut mesurer. Pas de changement.

### eco-multi réduit aux tâches légères (2026-12-20)

- **knucleotide et regexredux retirés d'eco-multi** (16 programmes). Le tableau n'avait que deux
  benchmarks pouvant compter, trop peu pour un score ; knucleotide y refaisait le découpage du multi
  avec la table standard, et regexredux n'y mesurait guère le parallélisme : sa tâche 0 (les cinq
  remplacements) prend 1,86 s sur 2,3 s en Rust et reste sur un thread jusqu'à T = 6. Leurs
  tableaux eco-single restent. eco-multi ne garde que threadring et virtualthreads, hors score, la
  seule mesure des tâches légères de Rust (tokio).
- **Résultats périmés** : le rapport lisait encore les résultats multi, single et opt de regexredux
  et single et opt de zstd, du 2026-12-15, d'avant la suppression de ces tableaux (Nim et Zig y
  devenaient partiels, par un programme regexredux multi disparu). Il ignore désormais les
  résultats d'un tableau dont le dossier n'existe plus.
- **Score du tableau eco-multi** (même jour, demande explicite) : threadring et virtualthreads, hors
  score en langage pur, font le score d'eco-multi. Le tableau compare la même chose entre ses
  langages (les tâches légères que chacun utilise vraiment) et a une référence, tokio. Deux
  benchmarks seulement : un score des tâches légères, à ne comparer à aucun autre tableau.

### Tenor : le code d'un `Thread` est plus lent (2026-12-20)

knucleotide multi, Tenor 2,0× Rust (single : 1,4×). Mesures à la taille du multi (fasta 2 500 000),
deux exécutions alternées, sans hyperfine :

| Variante (Tenor) | 1 cœur |
|---|---|
| single | 2,87 s |
| single plus un `Thread` jamais lancé | 2,80 s |
| multi, `run()` des blocs appelé sur le thread principal | 2,87 s |
| multi, un `Thread` (`BENCH_CPU=1`) | 4,60 s (+60 %) |
| multi, table créée dans `run()` | 4,64 s |
| multi, séquence copiée dans le thread | 4,77 s |

Rust : single 2,00 s, multi à un thread 1,94 s. Le découpage en blocs ne coûte rien ; ni la table
créée par le thread principal, ni la séquence partagée n'expliquent l'écart : c'est le même code,
exécuté hors du thread principal. Même surcoût ailleurs : mandelbrot +31 % (1,26 s → 1,66 s,
n = 4000), fasta +60 % (1,06 s → 1,69 s, n = 10 000 000). Profil (`perf`, sans symboles) : dans le
thread, 23 % des échantillons sur un `xchg` (prise de verrou, suivie d'un `pthread_mutex_lock`)
d'une fonction du runtime appelée depuis la boucle de comptage, avec des `lock inc`/`lock dec` de
compteurs de références et des écritures d'un état du thread autour des appels. Le site d'appel
exact n'est pas trouvé : `perf_event_paranoid` vaut 2 et refuse les piles d'appels. Cause probable
dans le runtime ou le compilateur Tenor, pas dans le programme, qui suit A.7 comme les autres.

### Opt non conformes plus lents que leur témoin (2026-12-21)

Run de 30 manches du 2026-12-21 : 28 programmes opt sur 96 ne gagnent pas 3 % sur le meilleur
single ou multi de leur langage (§5.4). Cinq sont plus lents que lui ; ratio opt / témoin et
intervalle à 95 % :

| Programme | Ratio | Analyse (code et rapport, sans nouvelle mesure) | Suite |
|---|---|---|---|
| jsonserialize nim-opt | 1,29 [1,27 ; 1,33] | 14,4 s de CPU pour 5,3 s de temps réel (single : 4,1 s de CPU). Les threads qui construisaient un bloc mouraient à la fin de la construction ; de nouveaux threads écrivaient, puis d'autres libéraient. L'allocateur de Nim a un tas par thread : chaque nœud était libéré par un autre thread que le sien, par le chemin lent entre tas. En C, la glibc rend un bloc à son arène depuis n'importe quel thread, d'où l'écart avec C (0,50). | Réécrit : un thread par bloc et par tour construit, écrit puis libère son bloc ; il alterne avec le thread principal par des `Channel` de la bibliothèque standard. Sortie identique au single (n = 0, 1, 5, 300, 3000 ; `BENCH_CPU` = 1, 2, 3, 8). À mesurer. |
| spectralnorm c-opt | 1,08 [1,08 ; 1,08] | Boucles de calcul identiques à celles du multi dans l'assembleur de clang 23 (`-O3`). La seule différence est `pthread_barrier_wait`, qui endort les threads à chacun des 40 produits ; cette version n'avait jamais été chronométrée (2026-12-18). | Réécrit avec OpenMP (`omp parallel` créé une fois, `omp barrier`, qui attend activement avant de dormir), comme prévu pour C au début de ce journal. À mesurer ; s'il ne gagne pas 3 %, copie du multi. |
| binarytrees csharp-opt | 1,05 [1,04 ; 1,08] | Le multi est déjà plus lent que le single (1,06 ; 8,9 s de CPU contre 6,45 s) : le ramasse-miettes par défaut (workstation) arrête tous les threads à chaque collecte. Le Server GC, qui collecte en parallèle, est un réglage du runtime que le §5.4 interdit ; .NET n'a pas d'arène standard. | Copie du single (`opt-copies.txt`). |
| binarytrees java-opt | 1,05 [0,99 ; 1,07] | Les arbres d'étirement et de longue durée étaient faits pendant les petits arbres : vivants au fil des collectes jeunes, ils y étaient recopiés (978 Mio contre 905 au multi). C# avait le même défaut (612 Mio contre 440). | Réécrit : les deux grands arbres sur le thread principal seul, comme le multi, puis les blocs dynamiques. À mesurer ; s'il ne gagne pas 3 %, copie du multi. |
| revcomp tenor-opt | 1,03 [1,03 ; 1,04] | Le recouvrement (remplir et écrire une séquence pendant que la suivante est compactée) ne couvre pas la dernière séquence, la moitié du travail, et ne remplit qu'avec T-1 threads pendant le recouvrement. Le temps est surtout lecture et écriture, comme dans les autres langages, dont l'opt est le multi ; le code d'un `Thread` Tenor est aussi plus lent (plus haut). | Copie du multi (`opt-copies.txt`). |

Mesure de la table opt après ces changements (2026-12-21, 5 manches) :

| Programme | Avant | Après | Suite |
|---|---|---|---|
| jsonserialize nim-opt | 1,29 | **0,447** [0,439 ; 0,449] | conforme : construire, écrire et libérer un bloc sur le même thread suffit |
| spectralnorm c-opt (OpenMP) | 1,08 | 1,083 [1,082 ; 1,083] | même temps qu'avec `pthread_barrier_t` : la barrière n'était pas la cause. Copie du multi |
| binarytrees java-opt (grands arbres d'abord) | 1,05 | 1,067 [0,869 ; 1,114] | aucun gain, intervalle très large. Copie du multi |
| binarytrees csharp-opt (copie du single) | 1,05 | 0,993 [0,976 ; 1,043] | copie justifiée. Une mesure précédente, sur les mêmes binaires, donnait 1,082 [1,024 ; 1,102] : avec 5 manches, l'écart d'un programme C# à lui-même atteint 8 % sur cet algorithme |

La première mesure de ce jour avait porté sur les anciens binaires : `make bench` et `make check` ne
recompilent pas, il faut `make build ALGO=…` avant.

### Opt à moins de 3 % de gain (2026-12-21)

Cinq programmes opt gagnaient un peu, mais moins que les 3 % du §5.4 (ratios du run de 30 manches
du 2026-12-21) :

| Programme | Ratio | Familles restantes | Suite |
|---|---|---|---|
| fannkuchredux rust-opt | 0,982 [0,981 ; 0,983] | Blocs dynamiques (famille 1) : chaque permutation coûte à peu près autant, le découpage statique du multi est déjà équilibré. n est lu à l'exécution (pas de famille 2), la seule fonction chaude est déjà inlinée, les tableaux sont locaux, rien n'est boxé. | Copie du multi. |
| binarytrees go-opt | 0,975 [0,972 ; 0,980] | `sync.Pool` (famille 7) : +64 % (plus haut). Pas d'arène standard en Go, `GOGC` interdit. | Copie du multi. |
| spectralnorm java-opt | 0,979 [0,973 ; 0,984] | Threads créés une fois et `Phaser` (famille 1). Le JIT inline déjà `A(i, j)` ; aucune autre famille ne s'applique en Java. | Copie du multi. |
| revcomp csharp-opt | 0,976 [0,974 ; 0,978] | Recouvrement (famille 1) ; un pool `Parallel.For` : 1,17 s contre 1,14 s (plus haut). Temps dominé par les entrées-sorties. | Copie du multi. |
| jsonparse zig-opt | 0,972 [0,968 ; 0,977] | Famille 7 jamais essayée : un `FixedBufferAllocator` pour l'arbre, vidé après chaque tour au lieu de libérer nœud par nœud (l'`ArenaAllocator` de Zig, à opérations atomiques, était 4 fois plus lent en binarytrees). Tampon de 16 octets par octet de texte, réservé une fois par `page_allocator` : seules les pages touchées sont résidentes. | Réécrit ; sortie vérifiée (`make check`, `make verify` à 100 000). Mesuré le 2026-12-21 (table opt, 5 manches) : **0,449 [0,447 ; 0,450]** × zig-single, conforme. |

### Opt sans gain : copies du témoin (2026-12-21)

Opt dont le ratio au meilleur single ou multi de leur langage était entre 0,98 et 1,02 au run de
30 manches du 2026-12-21 (`report.html`). Chacun n'utilisait qu'une famille, et
les autres n'ont rien à y gagner ; ils deviennent des copies de leur témoin, avec un en-tête qui
renvoie ici et une ligne dans `opt-copies.txt`. Tous recompilés, `make check` passe.

| Programme | Ratio [IC 95 %] | Famille essayée | Autres familles |
|---|---|---|---|
| fannkuchredux c-opt | 1,015 [1,013 ; 1,021] | Blocs de permutations pris un par un | Chaque permutation coûte à peu près autant : le découpage statique du multi est déjà équilibré. n lu à l'exécution, tableaux locaux de type primitif, aucune allocation (comme Rust, Tenor et Zig, déjà copiés) |
| fannkuchredux go-opt | 0,988 [0,987 ; 0,989] | idem | idem |
| fannkuchredux nim-opt | 0,986 [0,985 ; 0,986] | idem | idem |
| knucleotide csharp-opt | 0,997 [0,991 ; 1,002] | Blocs des 7 tables pris un par un, chaque table additionnée par le thread qui finit son dernier bloc | Table déjà en tableaux d'entiers (familles 3 et 6) ; `AggressiveInlining` sur `Code(byte)` : -0,4 % ; pas d'arène standard |
| knucleotide go-opt | 0,990 [0,988 ; 0,992] | idem | Go ne peut qu'interdire l'inlining ; `sync.Pool` rendrait des tables à vider comme des neuves |
| knucleotide tenor-opt | 1,003 [1,002 ; 1,005] | idem | Ni contrôle de l'inlining ni aliasing en Tenor ; quelques tables, rien pour une région |
| revcomp go-opt | 0,989 [0,976 ; 0,997] | Recouvrement du remplissage et de la compaction | Temps dominé par les entrées-sorties, trois séquences (comme C# et Tenor, déjà copiés) |
| revcomp nim-opt | 1,012 [1,010 ; 1,014] | idem | idem |
| revcomp zig-opt | 0,988 [0,986 ; 0,989] | idem | idem |
| binarytrees rust-opt | 0,989 [0,988 ; 0,990] | Blocs d'arbres pris un par un, les deux grands arbres parmi les tâches | Pas d'arène dans la bibliothèque standard de Rust |
| spectralnorm rust-opt | 0,998 [0,995 ; 0,999] | Threads créés une fois, `Barrier` | Environ 120 créations de thread pour une seconde de calcul ; `A(i, j)` déjà inliné |
| spectralnorm zig-opt | 0,994 [0,993 ; 0,996] | Pool de `std.Io.Threaded` | idem |
| spectralnorm go-opt | 0,997 [0,996 ; 0,999] | Lignes prises par 4 à un compteur atomique | Les goroutines tournent déjà sur des threads gardés par le runtime |
| spectralnorm csharp-opt | 1,015 [0,979 ; 1,047] | Threads créés une fois, `Barrier`, et `AggressiveInlining` sur `A(i, j)` | Les deux ensemble ne gagnent rien |
| nbody csharp-opt | 0,994 [0,994 ; 0,995] | `struct Body` (famille 3) ; structure de tableaux dans le bruit | Un pas dépend du précédent, dix paires : rien à paralléliser (comme C, Go, Rust et Zig, déjà copiés) |

Les trois opt de jsonparse suivent, copies du single :

| Programme | Ratio [IC 95 %] | Famille essayée | Autres familles |
|---|---|---|---|
| jsonparse csharp-opt | 1,000 [0,995 ; 1,007] | Parcours des enregistrements en `BENCH_CPU` blocs parallèles | L’analyse, séquentielle, domine ; les tours ne peuvent pas être parallèles (§5.4). Pas d’arène standard, réglage du ramasse-miettes interdit |
| jsonparse go-opt | 0,987 [0,982 ; 0,990] | idem | idem |
| jsonparse java-opt | 0,990 [0,963 ; 1,001] | idem | idem |

Rust (0,917) et C (0,952) gagnent avec le même découpage, leur parcours pèse plus dans le tour.
Paralléliser l’analyse elle-même demanderait une passe de plus sur le texte pour trouver le
début des enregistrements : plus d’opérations, donc un autre travail (critère du §5.4). Décision du
2026-12-21 : pas de pré-balayage, copies du single.

### fannkuchredux après Tenor 2026.12.41 (2026-12-22)

Run complet du 2026-12-21 (6 manches, `BENCH_CPU=3`), contrôle « Jamais plus lent » de la table
opt. Deux opt de fannkuchredux ne passent pas.

**tenor-opt : copie du multi.** Conforme avec tenorc 2026.12.40 (0,962 [0,956 ; 0,963] × tenor),
il passe à 1,000 [0,997 ; 1,001] avec 2026.12.41 : le nouveau compilateur accélère le multi de 5 %
(0,888 → 0,843 s) et l'opt de 1,4 % seulement (0,854 → 0,842 s). Les deux programmes ont le même
cœur ; seuls les blocs dynamiques les distinguaient, et l'avantage qu'ils donnaient a disparu
(le multi occupe déjà 99 % des 3 cœurs : 2,505 s de CPU pour 0,843 s). Essais (épinglés sur les
CPU 1-3, 9 manches alternées, médianes) :

| Variante | Médiane |
|---|---|
| tenor (multi) | 0,851 s |
| tenor-opt, blocs dynamiques | 0,850 s |
| tenor-opt, les trois `int32[16]` en `new<stack>` (famille 3) | 1,721 s |

Sur la pile, le cœur prend deux fois plus de temps, le temps de Rust et de C : les tableaux du
tas sont mieux optimisés par tenorc. Familles restantes : n est lu à l'exécution (2), Tenor n'a
ni contrôle de l'inlining ni aliasing (4, 5), rien n'est boxé (6), le cœur n'alloue rien (7) ;
des `int8` sont exclus par l'annexe A.3 (retournements dans des `int`/`int32`). Décision : copie
du multi, en-tête qui renvoie ici, ligne dans `opt-copies.txt`.

**java-opt : gardé, non conforme.** 0,912 × java, mais IC [0,896 ; 1,075]. Le multi Java est
bimodal, environ 2,2 s dans 30 % des runs et 2,65 s dans les autres. `-XX:+PrintCompilation`
(diagnostic seulement) montre pourquoi : chaque thread passe sa vie dans un seul appel de
`block()`, que C2 compile en cours d'exécution (OSR). Entré à la boucle des retournements
(bytecode 213), le code donne le mode rapide ; entré à la boucle d'échange (bytecode 229), le
mode lent. L'opt appelle `block()` 768 fois : compilé normalement, il est stable autour de
2,4 s, mieux que la médiane du multi mais jamais aussi bien que son bon mode, d'où un IC qui
atteint 1. Essais (mêmes conditions, médianes) :

| Variante | Médiane |
|---|---|
| java (multi) | 2,62–2,64 s (bimodal : 2,19–2,31 ou 2,62–2,85) |
| java-opt, 256 blocs par thread | 2,41–2,43 s |
| 16, 64, 1 024 ou 4 096 blocs par thread | 2,34–2,40 s |
| `flips()` dans une méthode à part | 2,375 s |

Il faudrait environ 2,15 s de façon stable. Java n'a que la famille 1, déjà à 97,6 % des cœurs
(7,0 s de CPU pour 2,39 s) ; les options `-XX` qui fixeraient le JIT sont interdites. Une copie
du multi hériterait de sa loterie et perdrait les 9 % de la médiane. Décision du 2026-12-22 :
java-opt gardé tel quel, non conforme, donc hors classement de la table opt tant qu'il ne bat
pas le bon mode du multi.

Bench de la table opt du 2026-12-22 (6 manches), après ces décisions : tenor-opt 0,999
[0,998 ; 1,003] × tenor, copie justifiée. Le multi Java tombe cette fois surtout dans son bon
mode (médiane 2,231 s, de 2,147 à 2,658 s) : java-opt (2,404 s) en est à 1,078 [0,920 ; 1,106],
plus lent que son témoin. Le verdict reste le même ; le ratio de java-opt dépend surtout de la
loterie du JIT dans le multi.
