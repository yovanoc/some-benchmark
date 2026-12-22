package main

import (
	"fmt"
	"math/rand/v2"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"somebenchmark/bench/internal/suite"
	"somebenchmark/bench/internal/ui"
)

// The rule "Jamais plus lent" of SPEC §5.4: an opt program must be faster than the fastest single or
// multi program of its language (its witnesses, see witnesses), measured together on the opt size,
// by 3 % at least and with the 95 % confidence interval of the ratio entirely under 1 (§10). The
// exception, a language where no family of §5.4 gains 3 % (trials in JOURNAL.md), is a copy of the
// fastest witness, listed in optCopiesFile.

// optCopiesFile lists, at the root, the opt programs that are a copy of their single or multi
// program: one line "ALGO LABEL: reason", as report-exclude.txt, the reason pointing to JOURNAL.md.
const optCopiesFile = "opt-copies.txt"

// optGain is the smallest gain of an opt program on its fastest witness (§5.4: 3 %).
const optGain = 0.03

// optBoot is the number of bootstrap resamples of the ratio (§10, point 3).
const optBoot = 1000

// optVerdict is the check of one opt program, written into the results of the opt table.
type optVerdict struct {
	Program string  `json:"program"`
	Witness string  `json:"witness,omitempty"` // the fastest single or multi program of its language
	Ratio   float64 `json:"ratio,omitempty"`   // median of the opt program / median of the witness
	Low     float64 `json:"ci95_low,omitempty"`
	High    float64 `json:"ci95_high,omitempty"`
	// Status: "faster" (conforming), "copy" (listed in optCopiesFile, conforming by the exception),
	// "not-faster" (not conforming: under 3 % or a confidence interval reaching 1), "no-witness" (no
	// single or multi program of its language left in the measurement).
	Status string `json:"status"`
	Reason string `json:"reason,omitempty"` // of a copy, from optCopiesFile
}

// optCopies reads optCopiesFile: for each "ALGO LABEL", its reason.
func optCopies(root string) map[string]string {
	out := map[string]string{}
	b, _ := os.ReadFile(filepath.Join(root, optCopiesFile))
	for l := range strings.Lines(string(b)) {
		l = strings.TrimSpace(l)
		if l == "" || strings.HasPrefix(l, "#") {
			continue
		}
		if key, reason, ok := strings.Cut(l, ":"); ok && len(strings.Fields(key)) == 2 {
			out[strings.Join(strings.Fields(key), " ")] = strings.TrimSpace(reason)
		}
	}
	return out
}

// optCheck checks every opt program of the measurement of the opt table against its witnesses.
func (s *session) optCheck(m *measurement) []optVerdict {
	wall := map[string]map[int]float64{} // label → round → wall time
	med := map[string]float64{}
	for _, p := range m.Results {
		wall[p.run.Label] = map[int]float64{}
		var v []float64
		for _, r := range p.runs {
			wall[p.run.Label][r.Round] = r.Wall.Seconds()
			v = append(v, r.Wall.Seconds())
		}
		med[p.run.Label] = median(v)
	}
	copies := optCopies(s.root)
	rng := rand.New(rand.NewPCG(m.Seed, 0x5eed0c7))
	var out []optVerdict
	for _, p := range m.Results {
		label := p.run.Label
		if isWitness("opt", label) {
			continue
		}
		v := optVerdict{Program: label}
		if reason, ok := copies[s.algo.Name+" "+label]; ok {
			v.Status, v.Reason = "copy", reason
		}
		lang := suite.LangOf(label)
		for _, q := range m.Results {
			w := q.run.Label
			if isWitness("opt", w) && suite.LangOf(w) == lang && (v.Witness == "" || med[w] < med[v.Witness]) {
				v.Witness = w
			}
		}
		if v.Witness == "" {
			if v.Status == "" {
				v.Status = "no-witness"
			}
			out = append(out, v)
			continue
		}
		v.Ratio = med[label] / med[v.Witness]
		v.Low, v.High = bootRatio(wall[label], wall[v.Witness], rng)
		if v.Status == "" {
			v.Status = "not-faster"
			if v.Ratio <= 1-optGain && v.High > 0 && v.High < 1 {
				v.Status = "faster"
			}
		}
		out = append(out, v)
	}
	return out
}

// bootRatio is the 95 % confidence interval of median(a) / median(b) by the bootstrap of §10: the
// rounds drawn with replacement, the two programs of a round kept together. 0, 0 without rounds in
// common.
func bootRatio(a, b map[int]float64, rng *rand.Rand) (float64, float64) {
	var rounds []int
	for r := range a {
		if _, ok := b[r]; ok {
			rounds = append(rounds, r)
		}
	}
	if len(rounds) == 0 {
		return 0, 0
	}
	slices.Sort(rounds)
	ratios := make([]float64, optBoot)
	x, y := make([]float64, len(rounds)), make([]float64, len(rounds))
	for i := range ratios {
		for k := range rounds {
			r := rounds[rng.IntN(len(rounds))]
			x[k], y[k] = a[r], b[r]
		}
		ratios[i] = median(x) / median(y)
	}
	slices.Sort(ratios)
	return ratios[optBoot*25/1000], ratios[optBoot*975/1000-1]
}

// logOptCheck prints the verdicts and returns them as lines of the markdown of the table.
func logOptCheck(vs []optVerdict) string {
	if len(vs) == 0 {
		return ""
	}
	var b strings.Builder
	b.WriteString("\nContrôle « Jamais plus lent » (SPEC §5.4) : chaque programme opt contre le plus rapide des programmes single et multi de son langage, mesurés dans les mêmes manches.\n\n| Programme | Témoin | Rapport | IC 95 % | Verdict |\n|:---|:---|---:|---:|:---|\n")
	for _, v := range vs {
		verdict := map[string]string{"faster": "conforme", "copy": "copie justifiée : " + v.Reason,
			"not-faster": "non conforme : moins de 3 % de gain ou IC qui atteint 1", "no-witness": "sans témoin"}[v.Status]
		ratio, ci := "–", "–"
		if v.Ratio > 0 {
			ratio = fmt.Sprintf("%.3f", v.Ratio)
		}
		if v.High > 0 {
			ci = fmt.Sprintf("%.3f – %.3f", v.Low, v.High)
		}
		fmt.Fprintf(&b, "| `%s` | `%s` | %s | %s | %s |\n", v.Program, or(v.Witness, "–"), ratio, ci, verdict)
		color := map[string]string{"faster": ui.Green, "copy": ui.Green, "not-faster": ui.Red, "no-witness": ui.Yellow}[v.Status]
		ui.Log("%s%s: %s × %s (IC %s): %s%s", color, v.Program, ratio, or(v.Witness, "–"), ci, verdict, ui.Reset)
	}
	return b.String()
}
