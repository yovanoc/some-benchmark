package page

import (
	"archive/tar"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"slices"
	"sort"
	"strings"
	"time"
)

// git returns the output of a git command run in root, and false outside a repository or on failure.
func git(root string, args ...string) (string, bool) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, "git", append([]string{"-C", root}, args...)...).Output()
	if err != nil {
		return "", false
	}
	return string(out), true
}

func gitLine(root string, args ...string) string {
	out, _ := git(root, args...)
	return strings.TrimSpace(out)
}

// WebSource is the web address of the repository (origin remote) and the ref of the working tree.
type WebSource struct {
	Web    string `json:"web"`
	GitLab bool   `json:"gitlab"`
	Ref    string `json:"ref"`
	Prefix string `json:"prefix"`
}

var remoteURL = regexp.MustCompile(`^(?:git@([^:]+):|ssh://git@([^/]+)/|https?://(?:[^@/]+@)?([^/]+)/)(.+?)(?:\.git)?/?$`)

func webSource(root string) *WebSource {
	m := remoteURL.FindStringSubmatch(gitLine(root, "remote", "get-url", "origin"))
	if m == nil {
		return nil
	}
	host := m[1] + m[2] + m[3]
	// The current version links to its own tag, v + Version, like the earlier versions link to
	// theirs (template.html): the tag is made by hand once the report is published, so the links
	// work from then on, and keep pointing at the code these results were measured with.
	return &WebSource{Web: "https://" + host + "/" + m[4], GitLab: strings.Contains(host, "gitlab"), Ref: "v" + Version,
		Prefix: gitLine(root, "rev-parse", "--show-prefix")}
}

// Tagged is the data of report.html at one git tag.
type Tagged struct {
	Tag     string `json:"tag"`
	TagDate string `json:"tagDate"`
	Data    any    `json:"data"`
}

var (
	versionTag = regexp.MustCompile(`^v?\d+\.\d+$`)
	dataScript = regexp.MustCompile(`(?s)<script type="application/json" id="data">(.*?)</script>`)
)

// decode reads JSON keeping numbers as written (json.Number).
func decode(s string) (any, error) {
	d := json.NewDecoder(strings.NewReader(s))
	d.UseNumber()
	var v any
	err := d.Decode(&v)
	return v, err
}

func asMap(v any) map[string]any { m, _ := v.(map[string]any); return m }
func asList(v any) []any         { l, _ := v.([]any); return l }
func asString(v any) string      { s, _ := v.(string); return s }

// orderRows sorts generic rows by Order (algorithms not in it last, by name).
func orderRows(rows []any) {
	index := func(r any) int {
		if i := slices.Index(Order, asString(asMap(r)["algo"])); i >= 0 {
			return i
		}
		return len(Order)
	}
	sort.SliceStable(rows, func(i, j int) bool {
		a, b := index(rows[i]), index(rows[j])
		if a != b {
			return a < b
		}
		return asString(asMap(rows[i])["algo"]) < asString(asMap(rows[j])["algo"])
	})
}

// attachGeneric sets src and srcDir on every program of decoded report data, measured or not.
func attachGeneric(d map[string]any, filesOf func(string) []string, contentOf func(string) string) {
	cache := map[string]map[string]Source{}
	for _, rows := range asMap(d["tables"]) {
		for _, r := range asList(rows) {
			row := asMap(r)
			algo := asString(row["algo"])
			if _, ok := cache[algo]; !ok {
				cache[algo] = sourcePaths(algo, filesOf(algo), contentOf)
			}
			for _, p := range append(slices.Clone(asList(row["programs"])), asList(row["slow"])...) {
				prog := asMap(p)
				if s, ok := lookupSource(cache[algo], asString(prog["name"])); ok && prog != nil {
					prog["src"], prog["srcDir"] = s.Path, s.Dir
				}
			}
		}
	}
}

// taggedReports returns the data of report.html at each x.y git tag that has one, most recent
// first (x.y.z tags only change the report).
func taggedReports(root string) []Tagged {
	tags, _ := git(root, "tag", "--list", "--sort=-creatordate", "--format=%(refname:short)\t%(creatordate:short)")
	prefix := gitLine(root, "rev-parse", "--show-prefix")
	out := []Tagged{}
	for l := range strings.Lines(tags) {
		tag, date, _ := strings.Cut(strings.TrimRight(l, "\n"), "\t")
		// The tag of the current version is this report itself: it is not listed twice.
		if !versionTag.MatchString(tag) || strings.TrimPrefix(tag, "v") == Version {
			continue
		}
		page, _ := git(root, "show", tag+":"+prefix+"report.html")
		m := dataScript.FindStringSubmatch(page)
		if m == nil {
			continue
		}
		v, err := decode(strings.ReplaceAll(m[1], `<\/`, "</"))
		d := asMap(v)
		if err != nil || d == nil || d["tables"] == nil {
			continue
		}
		delete(d, "history")
		for k, rows := range asMap(d["tables"]) {
			list := asList(rows)
			orderRows(list)
			asMap(d["tables"])[k] = list
		}
		listing, _ := git(root, "ls-tree", "-r", "--name-only", tag, "--", orDefault(prefix, "."))
		var tree []string
		for f := range strings.Lines(listing) {
			if rest, ok := strings.CutPrefix(strings.TrimRight(f, "\n"), prefix); ok {
				tree = append(tree, rest)
			}
		}
		attachGeneric(d, func(algo string) []string {
			var files []string
			for _, f := range tree {
				if strings.HasPrefix(f, algo+"/") || strings.HasPrefix(f, "algos/"+algo+"/") {
					files = append(files, f)
				}
			}
			return files
		}, func(path string) string {
			out, _ := git(root, "show", tag+":"+prefix+path)
			return out
		})
		if _, ok := d["langInfo"]; !ok {
			replayTag(root, tag, prefix, d)
		}
		keepLangs(d)
		out = append(out, Tagged{Tag: tag, TagDate: date, Data: d})
	}
	return out
}

// tableKeys returns the tables of report data in the order of the page (tableNames), then the others.
func tableKeys(tables map[string]any) []string {
	var keys []string
	for k := range tables {
		keys = append(keys, k)
	}
	rank := map[string]int{}
	for i, t := range tableNames {
		rank[t] = i
	}
	sort.Slice(keys, func(i, j int) bool {
		ri, iok := rank[keys[i]]
		rj, jok := rank[keys[j]]
		if iok != jok {
			return iok
		}
		if iok {
			return ri < rj
		}
		return keys[i] < keys[j]
	})
	return keys
}

func orDefault(s, fallback string) string {
	if s == "" {
		return fallback
	}
	return s
}

// replay is appended to the bench.sh of a tag before its dispatch: each build step records its
// command line (bin/LABEL.cmd, as bench.sh does now) and is not run; REPLAY_CPU=N prints the run
// environment that bench.sh sets up for BENCH_CPU=N.
const replay = `
write_cmd() { # label command...
    local label=$1; shift
    local text
    if [[ $1 == bash && $2 == -c ]]; then text=$3
    else text=$(printf '%q ' "$@"); text=${text% }; fi
    printf '%s\n' "${text//$ROOT\//}" >"$BIN/$label.cmd"
}
run_logged() { local label=$1; shift; write_cmd "$label" "$@"; return 0; }
go() { [[ ${1:-} == build ]] && write_cmd "$label" env GOAMD64="${GOAMD64:-}" go "$@"; return 0; }
if [[ -n ${REPLAY_CPU:-} ]]; then
    BENCH_CPU=$REPLAY_CPU; setup_cpu
    for v in BENCH_CPU OMP_NUM_THREADS RAYON_NUM_THREADS TOKIO_WORKER_THREADS GOMAXPROCS \
        DOTNET_PROCESSOR_COUNT JAVA_TOOL_OPTIONS TENOR_VT_STACK_RESERVE; do
        [[ -n ${!v:-} ]] && printf '%s=%s\n' "$v" "${!v}"
    done
    ((${#RUN_PREFIX[@]})) && printf 'PIN=%s\n' "${RUN_PREFIX[*]}"
    exit 0
fi
`

// untar extracts a tar archive into dir: regular files and directories only, inside dir.
func untar(r io.Reader, dir string) error {
	t := tar.NewReader(r)
	for {
		h, err := t.Next()
		if err == io.EOF {
			return nil
		}
		if err != nil {
			return err
		}
		name := filepath.Clean(h.Name)
		if filepath.IsAbs(name) || name == ".." || strings.HasPrefix(name, "../") {
			continue
		}
		path := filepath.Join(dir, name)
		switch h.Typeflag {
		case tar.TypeDir:
			if err := os.MkdirAll(path, 0o755); err != nil {
				return err
			}
		case tar.TypeReg:
			if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
				return err
			}
			f, err := os.OpenFile(path, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, os.FileMode(h.Mode)&0o777)
			if err != nil {
				return err
			}
			_, err = io.Copy(f, t)
			f.Close()
			if err != nil {
				return err
			}
		}
		// shortcut: links are skipped, none is needed to replay a bench.sh; extract them if one is.
	}
}

var makeDefault = regexp.MustCompile(`(?m)^(\w+)\s*\?=\s*(\S*)\s*$`)

// replayTag gives the data of a tag whose report.html predates langInfo the build commands, run
// commands and run environment of the code at that tag: its bench.sh is run on a copy of the
// tag's files with the build steps recorded instead of run (replay), and the variables of its
// Makefile.
func replayTag(root, tag, prefix string, d map[string]any) {
	archive, ok := git(root, "-c", "core.excludesFile=", "archive", "--format=tar", tag, "--", orDefault(prefix, "."))
	if !ok {
		return
	}
	tmp, err := os.MkdirTemp("", "report-replay-")
	if err != nil {
		return
	}
	defer os.RemoveAll(tmp)
	if untar(bytes.NewReader([]byte(archive)), tmp) != nil {
		return
	}
	dir := filepath.Join(tmp, prefix)
	script := filepath.Join(dir, "bench.sh")
	text, _ := os.ReadFile(script)
	at := bytes.LastIndex(text, []byte("\ncase ${1:-} in"))
	if at < 0 {
		return
	}
	patched := string(text[:at]) + replay + string(text[at:])
	if os.WriteFile(script, []byte(patched), 0o755) != nil {
		return
	}
	// The variables the Makefile of the tag exports with a default value (BENCH_CPU ?= 8...).
	makefile := read(filepath.Join(dir, "Makefile"))
	env := []string{"PATH=" + os.Getenv("PATH"), "HOME=" + os.Getenv("HOME")}
	exported := map[string]bool{}
	for l := range strings.Lines(makefile) {
		if rest, ok := strings.CutPrefix(l, "export "); ok {
			for w := range strings.FieldsSeq(rest) {
				exported[w] = true
			}
		}
	}
	for _, m := range makeDefault.FindAllStringSubmatch(makefile, -1) {
		if exported[m[1]] && m[1] != "BENCH_CPU" {
			env = append(env, m[1]+"="+m[2])
		}
	}
	run := func(extra []string, args ...string) string {
		ctx, cancel := context.WithTimeout(context.Background(), 600*time.Second)
		defer cancel()
		cmd := exec.CommandContext(ctx, "bash", append([]string{script}, args...)...)
		cmd.Dir, cmd.Env = dir, append(slices.Clone(env), extra...)
		out, _ := cmd.Output()
		return string(out)
	}
	run(nil, "build")
	envs := map[string]any{}
	if cpu := fmt.Sprint(d["cpu"]); d["cpu"] != nil && cpu != "" {
		for l := range strings.Lines(run([]string{"REPLAY_CPU=" + cpu})) {
			if k, v, ok := strings.Cut(strings.TrimRight(l, "\n"), "="); ok {
				envs[k] = v
			}
		}
	}
	var rows []infoRow
	for _, table := range tableKeys(asMap(d["tables"])) {
		for _, r := range asList(asMap(d["tables"])[table]) {
			row := asMap(r)
			bins := filepath.Join(dir, asString(row["algo"]), "bin")
			if _, ok := row["env"]; !ok {
				row["env"] = envs
			}
			rowEnv := asMap(row["env"])
			ir := infoRow{env: func(k string) (string, bool) {
				v, ok := rowEnv[k]
				return fmt.Sprint(v), ok
			}}
			for _, p := range asList(row["programs"]) {
				prog := asMap(p)
				name := asString(prog["name"])
				if _, ok := prog["run"]; !ok {
					prog["run"] = strings.ReplaceAll(read(filepath.Join(bins, name+".run")), dir+"/", "")
				}
				build := read(filepath.Join(bins, name+".cmd"))
				if b, ok := prog["build"]; ok {
					build = asString(b)
				}
				delete(prog, "build")
				ir.progs = append(ir.progs, infoProgram{lang: asString(prog["lang"]), build: build, run: asString(prog["run"])})
			}
			rows = append(rows, ir)
		}
	}
	d["langInfo"] = langInfo(rows)
}

// keepLangs drops from the data of a tagged report the languages no longer benchmarked (Python,
// measured until 1.6): columns, programs, programs not measured and build details.
func keepLangs(d map[string]any) {
	known := map[string]bool{}
	for _, l := range Langs {
		known[l[0]] = true
	}
	keep := func(list []any, lang func(any) string) []any {
		out := []any{}
		for _, v := range list {
			if known[lang(v)] {
				out = append(out, v)
			}
		}
		return out
	}
	byKey := func(v any) string { return asString(asMap(v)["lang"]) }
	if _, ok := d["langs"]; ok {
		d["langs"] = keep(asList(d["langs"]), func(v any) string {
			if l := asList(v); len(l) > 0 {
				return asString(l[0])
			}
			return ""
		})
	}
	for _, rows := range asMap(d["tables"]) {
		for _, r := range asList(rows) {
			row := asMap(r)
			if row == nil {
				continue
			}
			row["programs"] = keep(asList(row["programs"]), byKey)
			if _, ok := row["slow"]; ok {
				row["slow"] = keep(asList(row["slow"]), byKey)
			}
		}
	}
	if info := asMap(d["langInfo"]); info != nil {
		for k := range info {
			if !known[k] {
				delete(info, k)
			}
		}
	}
}
