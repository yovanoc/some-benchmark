package main

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"text/tabwriter"
)

// toolchains returns the versions of the compilers, runtimes and libraries the results are measured
// with, one line per language or tool: "key<TAB>version<TAB>detail". bench writes them into
// results/ALGO/results-*.toolchains; the report shows them in its method page.
func toolchains() string {
	tenorc := os.Getenv("TENORC")
	if tenorc == "" {
		tenorc = "tenorc"
	}
	tenor := "?"
	if exe, err := exec.LookPath(tenorc); err == nil {
		manifest, _ := os.ReadFile(filepath.Join(filepath.Dir(filepath.Dir(exe)), "MANIFEST.txt"))
		for l := range strings.Lines(string(manifest)) {
			if v, ok := strings.CutPrefix(strings.TrimSpace(l), "Tenor distribution "); ok {
				tenor = v
				break
			}
		}
	}
	pkg := func(name string) string { // "" when missing: the error text would break the line
		out, _ := exec.Command("pkg-config", "--modversion", name).Output()
		return strings.TrimSpace(string(out))
	}
	// uthash has no pkg-config file: the version macro of its header, as clang sees it.
	macro := func(header, expr string) string {
		cmd := exec.Command("clang", "-E", "-P", "-x", "c", "-")
		cmd.Stdin = strings.NewReader("#include <" + header + ">\n" + expr + "\n")
		out, err := cmd.Output()
		if err != nil {
			return ""
		}
		s := strings.TrimSpace(string(out))
		return strings.ReplaceAll(s[strings.LastIndex(s, "\n")+1:], " ", "")
	}
	javaVersion := ""
	for l := range strings.Lines(output("java", "-version")) {
		if strings.Contains(l, " version ") {
			if _, rest, ok := strings.Cut(l, `"`); ok {
				javaVersion, _, _ = strings.Cut(rest, `"`)
			}
			break
		}
	}
	rows := [][3]string{
		{"tenor", tenor, "tenorc --backend=llvm, LLVM " + wordAfter("LLVM version ", output("llvm-link", "--version"))},
		{"c", "clang " + wordAfter("clang version ", output("clang", "--version")),
			fmt.Sprintf("OpenMP de LLVM ; gmp %s, zstd %s, json-glib %s, jansson %s, json-c %s, uthash %s",
				pkg("gmp"), pkg("libzstd"), pkg("json-glib-1.0"), pkg("jansson"), pkg("json-c"), macro("uthash.h", "UTHASH_VERSION"))},
		{"rust", wordAfter("rustc ", output("rustc", "--version")), "cargo " + wordAfter("cargo ", output("cargo", "--version"))},
		{"zig", strings.TrimSpace(output("zig", "version")), ""},
		{"nim", wordAfter("Version ", output("nim", "--version")), "GCC " + wordAfter("gcc (GCC) ", output("gcc", "--version"))},
		{"go", wordAfter("go version go", output("go", "version")), ""},
		{"java", "OpenJDK " + javaVersion, "Maven " + wordAfter("Apache Maven ", output("mvn", "-v"))},
		{"csharp", ".NET " + wordAfter("Microsoft.NETCore.App ", output("dotnet", "--list-runtimes")),
			"SDK " + strings.TrimSpace(output("dotnet", "--version"))},
	}
	var b strings.Builder
	for _, r := range rows {
		b.WriteString(strings.Join(r[:], "\t") + "\n")
	}
	return b.String()
}

// output is the standard output and error of a command, or "" when it cannot start.
func output(name string, args ...string) string {
	out, _ := exec.Command(name, args...).CombinedOutput()
	return string(out)
}

// wordAfter is the word that follows prefix in text, or "".
func wordAfter(prefix, text string) string {
	_, rest, ok := strings.Cut(text, prefix)
	if !ok {
		return ""
	}
	if f := strings.Fields(rest); len(f) > 0 && !strings.HasPrefix(rest, " ") {
		return f[0]
	}
	return ""
}

// printVersions prints the toolchains as aligned columns (bench versions).
func printVersions() error {
	w := tabwriter.NewWriter(os.Stdout, 0, 0, 2, ' ', 0)
	fmt.Fprint(w, toolchains())
	return w.Flush()
}

// toolchainLines are the lines of toolchains by key (language or tool), computed once.
var toolchainLines = sync.OnceValue(func() map[string]string {
	m := map[string]string{}
	for l := range strings.Lines(toolchains()) {
		if k, v, ok := strings.Cut(strings.TrimRight(l, "\n"), "\t"); ok {
			m[k] = v
		}
	}
	return m
})
