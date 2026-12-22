package page

import (
	"errors"
	"regexp"
	"slices"
	"sort"
	"strings"
)

// runVars are the variables of the run environment (bench/) that each language reads; BENCH_CPU
// and the pinning apply to every language.
var runVars = map[string][]string{"tenor": {"TENOR_VT_STACK_RESERVE"}, "c": {"OMP_NUM_THREADS"},
	"rust": {"RAYON_NUM_THREADS", "TOKIO_WORKER_THREADS"}, "go": {"GOMAXPROCS"},
	"csharp": {"DOTNET_PROCESSOR_COUNT"}, "java": {"JAVA_TOOL_OPTIONS"}}

// pathFlags are the flags whose value is a path (dropped with it from the summaries).
var pathFlags = map[string]bool{"-o": true, "-d": true, "-cp": true, "--manifest-path": true,
	"--cache-dir": true, "--global-cache-dir": true}

var assignment = regexp.MustCompile(`^[A-Z_][A-Z0-9_]*=`)

// shellSplit splits a command line as a POSIX shell (quotes and backslashes), like Python's
// shlex.split.
func shellSplit(s string) ([]string, error) {
	var words []string
	var cur strings.Builder
	inWord := false
	for i := 0; i < len(s); i++ {
		c := s[i]
		switch {
		case c == '\'':
			j := strings.IndexByte(s[i+1:], '\'')
			if j < 0 {
				return nil, errors.New("no closing quotation")
			}
			cur.WriteString(s[i+1 : i+1+j])
			i += j + 1
			inWord = true
		case c == '"':
			i++
			for ; i < len(s) && s[i] != '"'; i++ {
				if s[i] == '\\' && i+1 < len(s) && strings.IndexByte("\\\"$`\n", s[i+1]) >= 0 {
					i++
				}
				cur.WriteByte(s[i])
			}
			if i >= len(s) {
				return nil, errors.New("no closing quotation")
			}
			inWord = true
		case c == '\\':
			if i+1 >= len(s) {
				return nil, errors.New("no escaped character")
			}
			i++
			cur.WriteByte(s[i])
			inWord = true
		case c == ' ' || c == '\t' || c == '\n' || c == '\r':
			if inWord {
				words = append(words, cur.String())
				cur.Reset()
				inWord = false
			}
		default:
			cur.WriteByte(c)
			inWord = true
		}
	}
	if inWord {
		words = append(words, cur.String())
	}
	return words, nil
}

// options returns the tool and the options of a command line, without file paths.
func options(command string) (string, []string) {
	words, err := shellSplit(command)
	if err != nil {
		words = strings.Fields(command)
	}
	tool, opts := "", []string{}
	for _, w := range words {
		if w == "env" || w == "." {
			continue
		}
		if strings.Contains(w, "/") || slices.ContainsFunc([]string{".c", ".zig", ".nim", ".java", ".py", ".cs"},
			func(ext string) bool { return strings.HasSuffix(w, ext) }) {
			if len(opts) > 0 && pathFlags[opts[len(opts)-1]] {
				opts = opts[:len(opts)-1]
			}
			continue
		}
		if tool == "" && !assignment.MatchString(w) {
			tool = w
			continue
		}
		opts = append(opts, w)
	}
	return tool, opts
}

// mostCommon returns the most frequent of values, the first seen among equals ("" if none).
func mostCommon(values []string) string {
	count := map[string]int{}
	for _, v := range values {
		count[v]++
	}
	best, n := "", 0
	for _, v := range values {
		if count[v] > n {
			best, n = v, count[v]
		}
	}
	return best
}

// BuildSummary is the common build command of a language.
type BuildSummary struct {
	Tool     string   `json:"tool"`
	Common   []string `json:"common"`
	Some     []string `json:"some"`
	Programs int      `json:"programs"`
}

// summary gives the common command of a language: the options found in at least half of its
// commands, in the order of the most frequent command, then the others (used by some programs only).
func summary(commands []string) *BuildSummary {
	type parsed struct {
		tool string
		opts []string
	}
	var ps []parsed
	for _, c := range commands {
		if c != "" {
			t, o := options(c)
			ps = append(ps, parsed{t, o})
		}
	}
	if len(ps) == 0 {
		return nil
	}
	n := len(ps)
	var tools, cmds []string
	count := map[string]int{}
	byKey := map[string][]string{}
	for _, p := range ps {
		tools = append(tools, p.tool)
		key := strings.Join(p.opts, "\x00")
		cmds = append(cmds, key)
		byKey[key] = p.opts
		seen := map[string]bool{}
		for _, o := range p.opts {
			if !seen[o] {
				seen[o] = true
				count[o]++
			}
		}
	}
	common := []string{}
	for _, o := range byKey[mostCommon(cmds)] {
		if count[o]*2 >= n {
			common = append(common, o)
		}
	}
	someSet := map[string]bool{}
	for _, p := range ps {
		for _, o := range p.opts {
			if count[o]*2 >= n {
				if !slices.Contains(common, o) {
					common = append(common, o)
				}
			} else {
				someSet[o] = true
			}
		}
	}
	some := []string{}
	for o := range someSet {
		some = append(some, o)
	}
	sort.Strings(some)
	return &BuildSummary{Tool: mostCommon(tools), Common: common, Some: some, Programs: n}
}

// LangInfo is, per language, its build summary, typical run command and the run environment it
// reads.
type LangInfo struct {
	Build *BuildSummary     `json:"build"`
	Run   string            `json:"run"`
	Env   Ordered[[]string] `json:"env"`
	// EnvAlgos gives, for a variable with several values, the algorithms of each value (by table,
	// a value for a few benchmarks only: BENCH_CPU=1 for threadring in multi).
	EnvAlgos map[string]map[string][]string `json:"envAlgos,omitempty"`
}

// infoRow is what langInfo reads of a row: its run environment and its programs.
type infoRow struct {
	algo  string
	env   func(string) (string, bool)
	progs []infoProgram
}

type infoProgram struct{ lang, build, run string }

func langInfo(rows []infoRow) map[string]*LangInfo {
	info := map[string]*LangInfo{}
	for _, l := range Langs {
		lang := l[0]
		var builds, runs []string
		for _, r := range rows {
			for _, p := range r.progs {
				if p.lang != lang {
					continue
				}
				builds = append(builds, p.build)
				if p.run != "" && len(strings.Fields(p.run)) > 1 {
					tool, opts := options(p.run)
					words := []string{tool}
					for _, o := range opts {
						if strings.HasPrefix(o, "-") {
							words = append(words, o)
						}
					}
					runs = append(runs, strings.Join(words, " "))
				}
			}
		}
		if builds == nil {
			continue
		}
		li := &LangInfo{Build: summary(builds), Run: strings.TrimSpace(mostCommon(runs))}
		keys := append(append([]string{"BENCH_CPU"}, runVars[lang]...), "PIN")
		for _, r := range rows {
			if !slices.ContainsFunc(r.progs, func(p infoProgram) bool { return p.lang == lang }) {
				continue
			}
			for _, k := range keys {
				if v, ok := r.env(k); ok {
					vals, _ := li.Env.Get(k)
					if !slices.Contains(vals, v) {
						vals = append(vals, v)
						sort.Strings(vals)
					}
					li.Env.Set(k, vals)
					if r.algo != "" {
						if li.EnvAlgos == nil {
							li.EnvAlgos = map[string]map[string][]string{}
						}
						if li.EnvAlgos[k] == nil {
							li.EnvAlgos[k] = map[string][]string{}
						}
						if !slices.Contains(li.EnvAlgos[k][v], r.algo) {
							li.EnvAlgos[k][v] = append(li.EnvAlgos[k][v], r.algo)
						}
					}
				}
			}
		}
		info[lang] = li
	}
	return info
}
