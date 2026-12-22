package page

import (
	"regexp"
	"slices"
	"sort"
	"strings"
)

// Source is the path of the source of a program (relative to the root), and whether it is a
// directory (a program of several files without one that holds it).
type Source struct {
	Path string
	Dir  bool
}

// legacySources says where bench.sh found the sources of each language before single/ and multi/:
// directory of the algorithm, extension ("" : one directory per program, a Cargo crate) and the word
// that precedes the variant in the name.
var legacySources = []struct{ lang, sub, ext, word string }{
	{"c", "reference", ".c", "clang"}, {"rust", "reference-rust", "", "rust"},
	{"go", "reference-go", ".go", "go"}, {"zig", "reference-zig", ".zig", "zig"},
	{"nim", "reference-nim", ".nim", "nim"}, {"csharp", "reference-csharp", ".cs", "csharp"},
	{"java", "reference-java", ".java", "java"},
}

var extensions = map[string]string{"c": ".c", "go": ".go", "zig": ".zig", "nim": ".nim", "csharp": ".cs",
	"java": ".java"}

// variantOf is bench.sh variant_of: fasta-clang-3.c -> 3, fasta_nim_1.nim -> 1, binarytrees.c -> "".
func variantOf(name, algo, word string) string {
	base := name
	if i := strings.LastIndex(name, "."); i >= 0 {
		base = name[:i]
	}
	for _, strip := range []string{algo, word} {
		base = strings.TrimPrefix(base, strip)
		if strings.HasPrefix(base, "-") || strings.HasPrefix(base, "_") {
			base = base[1:]
		}
	}
	return base
}

var tenorMain = regexp.MustCompile(`\bstatic\s+void\s+main\s*\(`)

// mainSource returns the file of a Tenor source directory that holds the program: its only .tenor
// file, or the one that defines main; the directory itself when there is none.
func mainSource(dir string, files []string, contentOf func(string) string) Source {
	var srcs []string
	for _, f := range files {
		if strings.HasPrefix(f, dir+"/") && strings.HasSuffix(f, ".tenor") {
			srcs = append(srcs, f)
		}
	}
	sort.Strings(srcs)
	if len(srcs) > 1 {
		srcs = slices.DeleteFunc(srcs, func(f string) bool { return !tenorMain.MatchString(contentOf(f)) })
	}
	if len(srcs) == 1 {
		return Source{srcs[0], false}
	}
	return Source{dir, true}
}

// sourcePaths maps the labels bench.sh gives (ALGO/single/LANG is LANG-single, ALGO/opt/LANG is
// LANG-opt, ALGO/multi/LABEL is LABEL, ALGO/eco-single/LANG is LANG-eco-single, ALGO/eco-multi/DIR
// is DIR-eco, LANG/BIB/ of a cell with several libraries is LANG-BIB-<table>) to their source, from
// the files of an algorithm (paths
// relative to the root): the main .tenor file of a Tenor directory, src/main.rs of a Cargo crate,
// the only source of the other languages. An older commit without single/ and multi/ (a replayed
// tag) is read by legacySourcePaths. The algorithm is algos/ALGO, or ALGO at the top in a commit
// before algos/.
func sourcePaths(algo string, files []string, contentOf func(string) string) map[string]Source {
	has := make(map[string]bool, len(files))
	for _, f := range files {
		has[f] = true
	}
	base := algo
	if slices.ContainsFunc(files, func(f string) bool { return strings.HasPrefix(f, "algos/"+algo+"/") }) {
		base = "algos/" + algo
	}
	if !slices.ContainsFunc(files, func(f string) bool {
		for _, t := range tableNames {
			if strings.HasPrefix(f, base+"/"+t+"/") {
				return true
			}
		}
		return false
	}) {
		return legacySourcePaths(algo, files, contentOf)
	}
	out := map[string]Source{}
	depth := strings.Count(base, "/") + 1 // index of single/multi in a split path
	dirs := map[[2]string]bool{}
	for _, f := range files {
		parts := strings.Split(f, "/")
		if strings.HasPrefix(f, base+"/") && len(parts) >= depth+3 &&
			slices.Contains(tableNames, parts[depth]) {
			dirs[[2]string{parts[depth], parts[depth+1]}] = true
		}
	}
	for td := range dirs {
		table, d := td[0], td[1]
		lang := langOf(d)
		label := d
		switch table {
		case "single", "opt", "eco-single":
			label = lang + "-" + table
		case "eco-multi":
			label = d + "-eco"
		}
		cell := base + "/" + table + "/" + d
		progs := [][2]string{{cell, label}}
		if bibs := librarySubfolders(cell, files); bibs != nil {
			progs = nil
			for _, bib := range bibs {
				progs = append(progs, [2]string{cell + "/" + bib, lang + "-" + bib + strings.TrimPrefix(label, lang)})
			}
		}
		for _, p := range progs {
			prog, label := p[0], p[1]
			switch {
			case lang == "tenor":
				out[label] = mainSource(prog, files, contentOf)
			case lang == "rust":
				if has[prog+"/src/main.rs"] {
					out[label] = Source{prog + "/src/main.rs", false}
				} else {
					out[label] = Source{prog, true}
				}
			case extensions[lang] != "":
				var srcs []string
				for _, f := range files {
					if rest, ok := strings.CutPrefix(f, prog+"/"); ok && !strings.Contains(rest, "/") && strings.HasSuffix(f, extensions[lang]) {
						srcs = append(srcs, f)
					}
				}
				if len(srcs) == 1 {
					out[label] = Source{srcs[0], false}
				} else {
					out[label] = Source{prog, true}
				}
			}
		}
	}
	return out
}

// librarySubfolders lists the subfolders of cell when it holds no file of its own (hidden files
// aside): the programs LANG/BIB/ of a cell with several libraries (SPEC.md §3). Otherwise nil.
func librarySubfolders(cell string, files []string) []string {
	var out []string
	for _, f := range files {
		rest, ok := strings.CutPrefix(f, cell+"/")
		if !ok || strings.HasPrefix(rest, ".") {
			continue
		}
		sub, _, nested := strings.Cut(rest, "/")
		if !nested {
			return nil
		}
		if !slices.Contains(out, sub) {
			out = append(out, sub)
		}
	}
	return out
}

// legacySourcePaths is sourcePaths for the layout before single/ and multi/ (reference-LANG/,
// src-NAME/), with the labels bench.sh gave then (-single suffix ignored).
func legacySourcePaths(algo string, files []string, contentOf func(string) string) map[string]Source {
	has := make(map[string]bool, len(files))
	for _, f := range files {
		has[f] = true
	}
	out := map[string]Source{}
	dirs := map[string]bool{}
	for _, f := range files {
		if parts := strings.Split(f, "/"); len(parts) >= 3 {
			dirs[parts[1]] = true
		}
	}
	for d := range dirs {
		if d == "src" {
			out["tenor"] = mainSource(algo+"/src", files, contentOf)
		} else if name, ok := strings.CutPrefix(d, "src-"); ok {
			out["tenor-"+name] = mainSource(algo+"/"+d, files, contentOf)
		}
	}
	for _, s := range legacySources {
		prefix := algo + "/" + s.sub + "/"
		if s.ext == "" {
			crates := map[string]bool{}
			for _, f := range files {
				if parts := strings.Split(f, "/"); strings.HasPrefix(f, prefix) && len(parts) >= 4 {
					crates[parts[2]] = true
				}
			}
			for c := range crates {
				label := s.lang
				if v := variantOf(c, algo, s.word); v != "" {
					label += "-" + v
				}
				crate := prefix + c
				if has[crate+"/src/main.rs"] {
					out[label] = Source{crate + "/src/main.rs", false}
				} else {
					out[label] = Source{crate, true}
				}
			}
			continue
		}
		for _, f := range files {
			if !strings.HasPrefix(f, prefix) || strings.Count(f, "/") != 2 || !strings.HasSuffix(f, s.ext) {
				continue
			}
			v := variantOf(f[strings.LastIndex(f, "/")+1:], algo, s.word)
			if s.lang == "nim" {
				v = strings.ReplaceAll(v, "_", "-") // as bench.sh: fasta_nim_jump_single -> nim-jump-single
			}
			label := s.lang
			if v != "" {
				label += "-" + v
			}
			switch label {
			case "java-ZstdBench":
				label = "java"
			}
			out[strings.ReplaceAll(label, "c-gcc-", "c-")] = Source{f, false}
		}
	}
	return out
}

// lookupSource finds the source of a label, or of the label without -single.
func lookupSource(paths map[string]Source, name string) (Source, bool) {
	if s, ok := paths[name]; ok {
		return s, true
	}
	s, ok := paths[strings.TrimSuffix(name, "-single")]
	return s, ok
}
