package build

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"hash"
	"io"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"somebenchmark/bench/internal/suite"
	"somebenchmark/bench/internal/ui"
)

// buildRules is the version of the build rules of this package (languages.go, build.go): increase
// it with a change that alters what a program is built into (flags, steps, files), and every
// program is built again. A change of messages or code layout leaves it alone.
const buildRules = 3

// examplePath is a file of the repository that a C build file names (examples/algos/...): shared
// headers and sources outside the directory of the program.
var examplePath = regexp.MustCompile(`examples/[^ ]+`)

// Fingerprint is the SHA-256 of everything a build depends on: the files of the program (and those
// its build file names), the version of its toolchain, the version of the build rules of this
// package (buildRules), the Tenor compiler and JAVA_OPTS. A program whose ALGO/bin/LABEL.fp holds it is up to date.
func (b *Builder) Fingerprint(p suite.Program, lang string) string {
	h := sha256.New()
	fmt.Fprintf(h, "lang %s\ntoolchain %s\ntenorc %s\njava %s\n", lang, b.Toolchains[lang], b.TenorC, strings.Join(b.JavaOpts, " "))
	fmt.Fprintf(h, "rules %d\n", buildRules)
	hashTree(h, p.Dir, p.Dir)
	for _, l := range lines(filepath.Join(p.Dir, "build")) {
		for _, m := range examplePath.FindAllString(l, -1) {
			path := filepath.Join(b.Root, strings.TrimPrefix(m, "examples/"))
			hashTree(h, b.Root, path)
		}
	}
	return hex.EncodeToString(h.Sum(nil))
}

// hashTree adds to h the path (relative to base) and content of every file under path, in a
// stable order; build outputs (target/, bin/) and hidden entries are left out.
func hashTree(h hash.Hash, base, path string) {
	filepath.WalkDir(path, func(f string, d fs.DirEntry, err error) error {
		if err != nil {
			fmt.Fprintf(h, "missing %s\n", f)
			return nil
		}
		name := d.Name()
		if f != path && (strings.HasPrefix(name, ".") || d.IsDir() && (name == "target" || name == "bin")) {
			if d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if d.IsDir() {
			return nil
		}
		rel, _ := filepath.Rel(base, f)
		fmt.Fprintf(h, "file %s\n", rel)
		if r, err := os.Open(f); err == nil {
			io.Copy(h, r)
			r.Close()
		}
		return nil
	})
}

// programs returns the programs of a language to build: those not up to date, or all of them with
// Force. Each one keeps no command line (LABEL.run) until it builds again, so that a failed build
// leaves it out of the benchmarks.
func (b *Builder) programs(lang string) []suite.Program {
	var out []suite.Program
	for _, p := range b.Algo.Programs(lang, b.Sel) {
		fp := b.Fingerprint(p, lang)
		if !b.Force && b.upToDate(p.Label, fp) {
			ui.OK(p.Label, "à jour")
			continue
		}
		os.Remove(b.bin(p.Label + ".run"))
		os.Remove(b.bin(p.Label + ".fp"))
		if b.fps == nil {
			b.fps = map[string]string{}
		}
		b.fps[p.Label] = fp
		out = append(out, p)
	}
	return out
}

// upToDate says whether the program was built from what fp sums up and its executable is still there.
func (b *Builder) upToDate(label, fp string) bool {
	old, err := os.ReadFile(b.bin(label + ".fp"))
	if err != nil || strings.TrimSpace(string(old)) != fp {
		return false
	}
	run, err := os.ReadFile(b.bin(label + ".run"))
	if err != nil {
		return false
	}
	f := strings.Fields(string(run))
	return len(f) > 0 && (!filepath.IsAbs(f[0]) || exists(f[0]))
}
