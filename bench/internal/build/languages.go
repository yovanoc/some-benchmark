package build

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"

	"somebenchmark/bench/internal/proc"
	"somebenchmark/bench/internal/ui"
)

func (b *Builder) tenor() {
	for _, p := range b.programs("tenor") {
		if !proc.Have(b.TenorC) {
			ui.Skip("tenor", "tenorc not found")
			return
		}
		exe := b.bin(p.Label)
		// tenorc defaults to -O0 and to x86-64-v3 (AVX2): both set to the common level.
		if b.logged(p.Label, b.TenorC, "--backend=llvm", "--opt-level=3", "--target-cpu=x86-64", "-o", exe, p.Dir) {
			b.writeRun(p.Label, exe)
			ui.OK(p.Label, "opt-level 3, x86-64")
		}
	}
}

var (
	examples   = regexp.MustCompile(`(^| |-I)examples/`)
	usesOpenMP = regexp.MustCompile(`(?m)^\s*#\s*(pragma\s+omp\b|include\s*<omp\.h>)`)
	// Every optimization option of a build file: the common level -O3 replaces them all. Strict
	// floating point (-ffp-contract=off) stays: SPEC.md §4.7 and §7.
	optFlags   = regexp.MustCompile(` -(O[0-9a-z]*|march=[^ ]+|mtune=[^ ]+|mcpu=[^ ]+|flto[^ ]*|ffast-math|funroll-loops|fomit-frame-pointer|fprofile-[^ ]+|ffp-contract=(?:fast|on))\b`)
	winInclude = regexp.MustCompile(` -I[A-Za-z]:[^ ]*`)
	winLibs    = regexp.MustCompile(` -l(ws2_32|rpcrt4|mswsock|psapi|omp)\b`)
	static     = regexp.MustCompile(` -static\b`)
)

// CCommand adapts the first line of a C build file, written for MSYS2 on Windows, to this machine:
// {src} and {exe} replaced, its optimization options replaced by the common level (-O3 for the
// x86-64 baseline, see the README), no Windows include directories or libraries, and clang for gcc. Every C program here comes from a "clang" page of the Benchmarks Game, measured there
// with clang: its Windows recipe may name gcc, which vectorizes some of them much less (mandelbrot
// #9: 2.8x slower).
func CCommand(line, root, src, exe string) string {
	cmd := examples.ReplaceAllString(line, "${1}"+root+"/")
	cmd = strings.ReplaceAll(strings.ReplaceAll(cmd, "{src}", src), "{exe}", exe)
	cmd = optFlags.ReplaceAllString(cmd, "")
	cmd = winInclude.ReplaceAllString(cmd, "")
	cmd = strings.Replace(cmd, " -DAPR_DECLARE_STATIC", "", 1)
	cmd = winLibs.ReplaceAllString(cmd, "")
	cmd = replaceFirst(static, cmd, "")
	if rest, ok := strings.CutPrefix(cmd, "gcc "); ok {
		cmd = "clang " + rest
	}
	compiler, rest, _ := strings.Cut(cmd, " ")
	return compiler + " -O3 " + rest
}

func replaceFirst(re *regexp.Regexp, s, with string) string {
	if loc := re.FindStringIndex(s); loc != nil {
		return s[:loc[0]] + with + s[loc[1]:]
	}
	return s
}

func (b *Builder) c() {
	for _, p := range b.programs("c") {
		src, ok := b.source(p, "c")
		if !ok {
			continue
		}
		exe := b.bin(p.Label)
		// OpenMP only for the programs that use it: libomp, loaded at start-up, weighs about
		// 0.9 MiB of resident memory even in a program that never calls it.
		openmp := ""
		if text, _ := os.ReadFile(src); usesOpenMP.Match(text) {
			openmp = "-fopenmp "
		}
		cmd := "clang -O3 " + openmp + "-pthread " + src + " -o " + exe + " -lm"
		if l := lines(filepath.Join(p.Dir, "build")); l != nil {
			cmd = CCommand(l[0], b.Root, src, exe)
			if strings.Contains(cmd, "-lapr-1") {
				if out, err := exec.Command("pkg-config", "--cflags", "--libs", "apr-1").Output(); err == nil {
					cmd += " " + strings.TrimSpace(string(out))
				}
			}
		}
		// <io.h> only serves _setmode(_fileno(stdout), _O_BINARY): a no-op outside Windows.
		if text, _ := os.ReadFile(src); strings.Contains(string(text), "#include <io.h>") {
			compat := b.bin(".compat")
			os.MkdirAll(compat, 0o755)
			os.WriteFile(filepath.Join(compat, "io.h"), []byte("#include <unistd.h>\n#define _setmode(fd, mode) ((void)(fd), 0)\n#define _fileno fileno\n#define _O_BINARY 0\n"), 0o644)
			cmd += " -I" + compat
		}
		if b.logged(p.Label, "sh", "-c", cmd) {
			b.writeRun(p.Label, exe)
			compiler, _, _ := strings.Cut(cmd, " ")
			ui.OK(p.Label, compiler+" -O3")
		}
	}
}

var (
	crateName = regexp.MustCompile(`(?m)^name *= *"([^"]+)"`)
	profile   = regexp.MustCompile(`(?m)^\[profile`)
)

func (b *Builder) rust() {
	for _, p := range b.programs("rust") {
		manifest := filepath.Join(p.Dir, "Cargo.toml")
		text, err := os.ReadFile(manifest)
		if err != nil {
			b.fail(p.Label, "no Cargo.toml in "+b.rel(p.Dir))
			continue
		}
		if !proc.Have("cargo") {
			ui.Skip("rust", "cargo not found")
			return
		}
		var argv []string
		// A pinned toolchain (pidigits: windows-gnu) does not exist here: use the default one.
		if exists(filepath.Join(p.Dir, "rust-toolchain.toml")) || exists(filepath.Join(p.Dir, "rust-toolchain")) {
			if tc := defaultToolchain(); tc != "" {
				argv = []string{"env", "RUSTUP_TOOLCHAIN=" + tc}
			}
		}
		// The release profile as Cargo defines it (opt-level 3, x86-64): the [profile] sections of a
		// Cargo.toml are not allowed (see the README).
		if profile.Match(text) {
			b.fail(p.Label, b.rel(manifest)+": [profile] section (compile options are common to every program)")
			continue
		}
		argv = append(argv, "cargo", "build", "--release", "--quiet", "--manifest-path", manifest)
		if !b.logged(p.Label, argv...) {
			continue
		}
		var name string
		if m := crateName.FindSubmatch(text); m != nil {
			name = string(m[1])
		}
		if err := copyFile(filepath.Join(p.Dir, "target", "release", name), b.bin(p.Label)); err != nil {
			b.fail(p.Label, err.Error())
			continue
		}
		b.writeRun(p.Label, b.bin(p.Label))
		ui.OK(p.Label, "release")
	}
}

// defaultToolchain is the toolchain rustup uses outside any project.
func defaultToolchain() string {
	cmd := exec.Command("rustup", "show", "active-toolchain")
	cmd.Dir = "/"
	out, err := cmd.Output()
	if f := strings.Fields(string(out)); err == nil && len(f) > 0 {
		return f[0]
	}
	return ""
}

func copyFile(from, to string) error {
	fi, err := os.Stat(from)
	if err != nil {
		return err
	}
	data, err := os.ReadFile(from)
	if err != nil {
		return err
	}
	os.Remove(to)
	return os.WriteFile(to, data, fi.Mode().Perm())
}

// goLang builds each Go program in a module of its own (ALGO/bin/.go-LABEL), with the modules of
// its require file.
func (b *Builder) goLang() {
	for _, p := range b.programs("go") {
		if !proc.Have("go") {
			ui.Skip("go", "go not found")
			return
		}
		src, ok := b.source(p, "go")
		if !ok {
			continue
		}
		mod := b.bin(".go-" + p.Label)
		os.RemoveAll(mod)
		if err := os.MkdirAll(mod, 0o755); err != nil {
			b.fail(p.Label, err.Error())
			continue
		}
		if err := copyFile(src, filepath.Join(mod, "main.go")); err != nil {
			b.fail(p.Label, err.Error())
			continue
		}
		steps := [][]string{{"go", "mod", "init", "bench"}}
		for _, l := range lines(filepath.Join(p.Dir, "require")) {
			if f := strings.Fields(l); len(f) == 2 {
				steps = append(steps, []string{"go", "get", f[0] + "@" + f[1]})
			}
		}
		steps = append(steps, []string{"go", "mod", "tidy"},
			[]string{"go", "build", "-trimpath", "-buildvcs=false", "-o", b.bin(p.Label), "."})
		if b.steps(p.Label, mod, nil, steps...) {
			b.writeRun(p.Label, b.bin(p.Label))
			ui.OK(p.Label, "go build")
		}
	}
}

func (b *Builder) zig() {
	for _, p := range b.programs("zig") {
		if !proc.Have("zig") {
			ui.Skip("zig", "zig not found")
			return
		}
		src, ok := b.source(p, "zig")
		if !ok {
			continue
		}
		// ReleaseSafe: optimized, with the checks the other languages keep in release (bounds,
		// overflow); -mcpu=baseline: Zig targets this processor by default.
		argv := []string{"zig", "build-exe", "-O", "ReleaseSafe", "-mcpu=baseline", "-lc"}
		for _, l := range lines(filepath.Join(p.Dir, "libs")) {
			argv = append(argv, "-l"+l)
		}
		cache := b.bin(".zig-cache")
		argv = append(argv, "--cache-dir", cache, "--global-cache-dir", cache, "-femit-bin="+b.bin(p.Label), src)
		if b.logged(p.Label, argv...) {
			os.Remove(b.bin(p.Label + ".o"))
			b.writeRun(p.Label, b.bin(p.Label))
			ui.OK(p.Label, "ReleaseSafe, baseline")
		}
	}
}

func (b *Builder) nim() {
	for _, p := range b.programs("nim") {
		if !proc.Have("nim") {
			ui.Skip("nim", "nim not found")
			return
		}
		src, ok := b.source(p, "nim")
		if !ok {
			continue
		}
		argv := []string{"nim", "c", "--hints:off", "--threads:on", "-d:release"}
		argv = append(argv, lines(filepath.Join(p.Dir, "nimflags"))...)
		argv = append(argv, "--nimcache:"+b.bin(".nim-"+p.Label), "-o:"+b.bin(p.Label), src)
		if b.logged(p.Label, argv...) {
			b.writeRun(p.Label, b.bin(p.Label))
			ui.OK(p.Label, "release")
		}
	}
}

const csproj = `<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>%s</TargetFramework>
    <AssemblyName>%s</AssemblyName>
    <ImplicitUsings>enable</ImplicitUsings>
    <Nullable>disable</Nullable>
    <AllowUnsafeBlocks>true</AllowUnsafeBlocks>
    <InvariantGlobalization>true</InvariantGlobalization>
    <TreatWarningsAsErrors>false</TreatWarningsAsErrors>
    <NoWarn>$(NoWarn);CS8981;SYSLIB5003</NoWarn>
  </PropertyGroup>
  <ItemGroup>
%s  </ItemGroup>
</Project>
`

func (b *Builder) csharp() {
	for _, p := range b.programs("csharp") {
		sdks, _ := exec.Command("dotnet", "--list-sdks").Output()
		var last []string
		for l := range strings.Lines(string(sdks)) {
			if l = strings.TrimSpace(l); l != "" {
				last = []string{l}
			}
		}
		if last == nil {
			ui.Skip("csharp", "no .NET SDK (runtime only)")
			return
		}
		src, ok := b.source(p, "cs")
		if !ok {
			continue
		}
		major, _, _ := strings.Cut(last[0], ".")
		var refs strings.Builder
		for _, l := range lines(filepath.Join(p.Dir, "packages")) {
			if f := strings.Fields(l); len(f) == 2 {
				fmt.Fprintf(&refs, "    <PackageReference Include=%q Version=%q />\n", f[0], f[1])
			}
		}
		proj := b.bin(".cs-" + p.Label)
		os.RemoveAll(proj)
		os.MkdirAll(proj, 0o755)
		if err := copyFile(src, filepath.Join(proj, "Program.cs")); err != nil {
			b.fail(p.Label, err.Error())
			continue
		}
		file := filepath.Join(proj, "bench.csproj")
		os.WriteFile(file, fmt.Appendf(nil, csproj, "net"+major+".0", p.Label, refs.String()), 0o644)
		if b.logged(p.Label, "dotnet", "build", file, "-c", "Release", "-o", filepath.Join(proj, "out"), "--nologo", "-v", "q") {
			b.writeRun(p.Label, filepath.Join(proj, "out", p.Label))
			ui.OK(p.Label, "Release")
		}
	}
}

var javaClass = regexp.MustCompile(`(?m)^\s*(?:public\s+)?(?:final\s+)?class\s+(\w+)`)

func (b *Builder) java() {
programs:
	for _, p := range b.programs("java") {
		if !proc.Have("javac") {
			ui.Skip("java", "javac not found")
			return
		}
		src, ok := b.source(p, "java")
		if !ok {
			continue
		}
		text, _ := os.ReadFile(src)
		m := javaClass.FindSubmatch(text)
		if m == nil {
			b.fail(p.Label, "no class in "+b.rel(src))
			continue
		}
		class := string(m[1])
		out := b.bin(".java-" + p.Label)
		os.RemoveAll(out)
		os.MkdirAll(filepath.Join(out, "classes"), 0o755)
		os.MkdirAll(filepath.Join(out, "lib"), 0o755)
		if err := copyFile(src, filepath.Join(out, class+".java")); err != nil {
			b.fail(p.Label, err.Error())
			continue
		}
		for _, artifact := range lines(filepath.Join(p.Dir, "maven")) {
			if !b.logged(p.Label, "mvn", "-q", "dependency:copy", "-Dartifact="+artifact, "-DoutputDirectory="+filepath.Join(out, "lib")) {
				continue programs
			}
		}
		cp := filepath.Join(out, "classes")
		jars, _ := filepath.Glob(filepath.Join(out, "lib", "*.jar"))
		for _, j := range jars {
			cp += ":" + j
		}
		if b.logged(p.Label, "javac", "-nowarn", "-cp", cp, "-d", filepath.Join(out, "classes"), filepath.Join(out, class+".java")) {
			argv := append([]string{"java"}, b.JavaOpts...)
			// Native access (JNI or java.lang.foreign: zstd-jni) without the JDK 24+ warning, and
			// still allowed when a JDK denies it by default (JEP 472).
			b.writeRun(p.Label, append(argv, "--sun-misc-unsafe-memory-access=allow", "--enable-native-access=ALL-UNNAMED", "-cp", cp, class)...)
			ui.OK(p.Label, "JIT (C2)")
		}
	}
}
