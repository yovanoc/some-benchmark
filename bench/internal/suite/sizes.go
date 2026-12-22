package suite

import (
	"fmt"
	"os"
	"regexp"
	"strings"
)

// SizesFile holds, in the root, the benchmark sizes of every algorithm, one line each:
// ALGO | MULTI | SINGLE | SINGLE_LIST | OPT.
const SizesFile = "bench-sizes.txt"

// Sizes are the benchmark sizes of an algorithm: the argument (or the N of the fasta input) of
// each table, "-" for no table. SingleList is "all" when the algorithm has one table of every
// program (no single-thread one), or the labels of multi/ that belong to the single-thread table.
// The écosystème tables have no column: eco-multi takes Multi, eco-single Single (see Tables).
type Sizes struct {
	Multi, Single, SingleList, Opt string
}

// Ladder holds the sizes that calibrate tries for each algorithm, smallest first (stdin
// algorithms: N of the fasta input); | separates the arguments of one size.
var Ladder = map[string][]string{
	"binarytrees":    {"14", "15", "16", "17", "18", "19", "20", "21"},
	"fannkuchredux":  {"9", "10", "11", "12"},
	"fasta":          {"250000", "1000000", "2500000", "5000000", "10000000", "25000000", "50000000", "100000000"},
	"jsonparse":      {"1000", "2500", "5000", "10000", "25000", "50000", "100000"},
	"jsonserialize":  {"1000", "2500", "5000", "10000", "25000", "50000", "100000"},
	"knucleotide":    {"250000", "1000000", "2500000", "5000000", "10000000"},
	"mandelbrot":     {"1000", "2000", "4000", "8000", "16000"},
	"nbody":          {"100000", "250000", "500000", "1000000", "2500000", "5000000", "10000000"},
	"pidigits":       {"500", "1000", "2000", "3000", "5000", "10000"},
	"regexredux":     {"250000", "1000000", "2500000", "5000000"},
	"revcomp":        {"1000000", "2500000", "5000000", "10000000", "25000000"},
	"spectralnorm":   {"500", "1000", "2000", "3000", "5500"},
	"threadring":     {"1000000", "5000000", "10000000", "50000000"},
	"virtualthreads": {"10000", "30000", "100000", "300000", "1000000"},
	"zstd":           {"1|1", "2|1", "4|1", "8|1"},
}

// ReadSizes reads the line of algo in the sizes file.
func ReadSizes(file, algo string) (Sizes, error) {
	text, err := os.ReadFile(file)
	if err != nil {
		return Sizes{}, err
	}
	re := regexp.MustCompile(`^` + regexp.QuoteMeta(algo) + `\s*\|`)
	for l := range strings.Lines(string(text)) {
		if !re.MatchString(l) {
			continue
		}
		f := strings.SplitN(strings.TrimRight(l, "\r\n"), "|", 5)
		f = append(f, make([]string, 5-len(f))...)
		for i := range f {
			f[i] = strings.Join(strings.Fields(f[i]), " ")
		}
		s := Sizes{Multi: f[1], Single: f[2], SingleList: f[3], Opt: f[4]}
		if s.Opt == "" {
			s.Opt = "-"
		}
		return s, nil
	}
	return Sizes{}, fmt.Errorf("no line for %s in %s", algo, SizesFile)
}

// WriteSizes replaces the line of algo in the sizes file.
func WriteSizes(file, algo string, s Sizes) error {
	text, err := os.ReadFile(file)
	if err != nil {
		return err
	}
	lines := strings.Split(strings.TrimSuffix(string(text), "\n"), "\n")
	for i, l := range lines {
		if name, _, _ := strings.Cut(l, "|"); strings.TrimRight(name, " \t") == algo {
			lines[i] = fmt.Sprintf("%-14s | %-8s | %-8s | %-3s | %s", algo, s.Multi, s.Single, s.SingleList, s.Opt)
		}
	}
	tmp := file + ".tmp"
	if err := os.WriteFile(tmp, []byte(strings.Join(lines, "\n")+"\n"), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, file)
}

// Tables are the tables of the algorithm with their sizes, in the order of a bench: "all" (one
// table of every program of the "langage pur" category but the optimized ones) or "multi" and
// "single", then "opt", then the "écosystème" category: "eco-multi" on the multi-thread size,
// "eco-single" on the single-thread one (with "all", eco-multi is the one table of every
// écosystème program). The écosystème tables reuse the sizes of the langage pur ones.
func (s Sizes) Tables() [][2]string {
	var t [][2]string
	if s.SingleList == "all" {
		t = append(t, [2]string{"all", s.Multi})
	} else {
		if s.Multi != "-" {
			t = append(t, [2]string{"multi", s.Multi})
		}
		if s.Single != "-" {
			t = append(t, [2]string{"single", s.Single})
		}
	}
	if s.Opt != "-" {
		t = append(t, [2]string{"opt", s.Opt})
	}
	if s.Multi != "-" {
		t = append(t, [2]string{"eco-multi", s.Multi})
	}
	if s.SingleList != "all" && s.Single != "-" {
		t = append(t, [2]string{"eco-single", s.Single})
	}
	return t
}

// In says whether the program label belongs to the table (all, multi, single, opt, eco-multi or
// eco-single).
func (s Sizes) In(table, label string) bool {
	ecoSingle := strings.HasSuffix(label, "-eco-single")
	eco := strings.HasSuffix(label, "-eco")
	pure := !ecoSingle && !eco
	opt := strings.HasSuffix(label, "-opt")
	single := pure && (strings.HasSuffix(label, "-single") || strings.Contains(" "+s.SingleList+" ", " "+label+" "))
	switch table {
	case "all":
		return pure && !opt
	case "opt":
		return opt
	case "single":
		return !opt && single
	case "multi":
		return pure && !opt && !single
	case "eco-single":
		return ecoSingle
	case "eco-multi":
		return eco || ecoSingle && s.SingleList == "all"
	}
	return false
}
