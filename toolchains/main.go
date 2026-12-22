// Command toolchains keeps the toolchains of the benchmark up to date: the binaries each project
// releases, from its official source (nothing is compiled from source).
//
//	toolchains check          latest version of each toolchain at its official source, against
//	                          the one pinned in toolchains.json; exit status 1 when one is out of
//	                          date (make toolchains)
//	toolchains update         downloads every newer version, checks it against the checksum its
//	                          project publishes, pins it in toolchains.json, then builds the
//	                          nix-shell environment (shell.nix) so that the bench can use it
//	                          (make toolchains-update)
//	toolchains update --all   the same for every toolchain, even those up to date
//
// Tenor has no public download: its SDK (/opt/tenor-sdk) is checked and updated by hand. The C
// libraries (pcre2, gmp, apr, zstd) come from nixpkgs. The root is the nearest directory
// above the working directory that holds toolchains.json.
package main

import (
	"bytes"
	"crypto/sha256"
	"crypto/sha512"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"hash"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"unicode/utf8"
)

const usage = `usage: toolchains check | update [--all]
`

// pin is the entry of a toolchain in toolchains.json, read by shell.nix.
type pin struct {
	Version  string `json:"version"`
	URL      string `json:"url"`
	SHA256   string `json:"sha256"`   // nix base-32, for fetchurl
	Official string `json:"official"` // ALGO:HEX, the checksum the project publishes
}

const tenorManifest = "/opt/tenor-sdk/MANIFEST.txt"

func main() {
	if err := run(os.Args[1:]); err != nil {
		if err.Error() != "" {
			fmt.Fprintln(os.Stderr, err)
		}
		os.Exit(1)
	}
}

func run(args []string) error {
	cmd := "check"
	if len(args) > 0 {
		cmd = args[0]
	}
	all := len(args) == 2 && args[1] == "--all"
	if cmd != "check" && cmd != "update" || len(args) > 2 || len(args) == 2 && (!all || cmd != "update") {
		fmt.Fprint(os.Stderr, usage)
		os.Exit(2)
	}
	root, err := findRoot()
	if err != nil {
		return err
	}
	file := filepath.Join(root, "toolchains.json")
	pins := map[string]pin{}
	if b, err := os.ReadFile(file); err == nil {
		if err := json.Unmarshal(b, &pins); err != nil {
			return fmt.Errorf("%s: %v", file, err)
		}
	}

	var outdated []string
	latest := map[string]release{}
	fmt.Printf("%s %s %s\n", pad("", 40), lpad("utilisée", 12), lpad("dernière", 12))
	for _, t := range tools {
		r, err := t.Latest()
		if err != nil {
			return fmt.Errorf("%s: %v", t.Key, err)
		}
		latest[t.Key] = r
		have := pins[t.Key].Version
		late := have == "" || compareVersions(r.Version, have) > 0
		mark := ""
		if late {
			mark = "  <- nouvelle version"
			outdated = append(outdated, t.Key)
		}
		fmt.Printf("%s %s %s%s\n", pad(t.Name, 40), lpad(or(have, "-"), 12), lpad(r.Version, 12), mark)
	}
	fmt.Printf("%s %s\n", pad("Tenor (SDK local, à vérifier à la main)", 40), lpad(tenorVersion(), 12))

	if cmd == "check" {
		if len(outdated) > 0 {
			fmt.Printf("\n%d à mettre à jour : make toolchains-update\n", len(outdated))
			return errors.New("")
		}
		return nil
	}
	todo := outdated
	if all {
		todo = nil
		for _, t := range tools {
			todo = append(todo, t.Key)
		}
	}
	if len(todo) == 0 {
		fmt.Println("\nTout est à jour.")
	} else {
		fmt.Printf("\nTéléchargement et vérification : %s\n", strings.Join(todo, " "))
		for _, key := range todo {
			p, err := pinRelease(key, latest[key])
			if err != nil {
				return err
			}
			pins[key] = p
		}
		if err := writePins(file, pins); err != nil {
			return err
		}
		fmt.Println("toolchains.json mis à jour.")
	}
	// Builds (or fetches) every toolchain of shell.nix now, so that the bench starts right away.
	// --keep-going: one toolchain that fails does not stop the others.
	fmt.Println("\nPréparation de l'environnement nix-shell...")
	nix := exec.Command("nix-shell", filepath.Join(root, "shell.nix"), "--keep-going", "--run", "make --no-print-directory versions")
	nix.Dir, nix.Stdout, nix.Stderr = root, os.Stdout, os.Stderr
	if err := nix.Run(); err != nil {
		return errors.New("\nLa construction a échoué : voir ci-dessus quelle toolchain (à corriger dans shell.nix).")
	}
	return nil
}

// pinRelease downloads a release into the nix store, checks it against the checksum its project
// publishes and returns its pin.
func pinRelease(key string, r release) (pin, error) {
	fmt.Printf("  %s %s: %s\n", key, r.Version, r.URL)
	out, err := exec.Command("nix-prefetch-url", "--print-path", r.URL).Output()
	if err != nil {
		return pin{}, fmt.Errorf("%s: nix-prefetch-url: %v", key, err)
	}
	f := strings.Fields(string(out))
	if len(f) != 2 {
		return pin{}, fmt.Errorf("%s: nix-prefetch-url: unexpected output %q", key, out)
	}
	local, err := fileDigest(f[1], r.Algo)
	if err != nil {
		return pin{}, err
	}
	official := strings.ToLower(r.Digest)
	if local != official {
		return pin{}, fmt.Errorf("%s %s: %s %s differs from the official %s; nothing pinned", key, r.Version, r.Algo, local, official)
	}
	fmt.Printf("    %s identique à la somme officielle\n", r.Algo)
	return pin{r.Version, r.URL, f[0], r.Algo + ":" + official}, nil
}

func fileDigest(path, algo string) (string, error) {
	var h hash.Hash
	switch algo {
	case "sha256":
		h = sha256.New()
	case "sha512":
		h = sha512.New()
	default:
		return "", fmt.Errorf("unknown checksum %s", algo)
	}
	f, err := os.Open(path)
	if err != nil {
		return "", err
	}
	defer f.Close()
	if _, err := io.Copy(h, f); err != nil {
		return "", err
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// writePins writes toolchains.json, its toolchains in the order of tools (others after them).
func writePins(file string, pins map[string]pin) error {
	var b bytes.Buffer
	b.WriteString("{")
	n := 0
	put := func(key string, p pin) error {
		v, err := json.MarshalIndent(p, "  ", "  ")
		if err != nil {
			return err
		}
		if n > 0 {
			b.WriteString(",")
		}
		fmt.Fprintf(&b, "\n  %q: %s", key, v)
		n++
		return nil
	}
	done := map[string]bool{}
	for _, t := range tools {
		if p, ok := pins[t.Key]; ok {
			if err := put(t.Key, p); err != nil {
				return err
			}
			done[t.Key] = true
		}
	}
	for key, p := range pins {
		if !done[key] {
			if err := put(key, p); err != nil {
				return err
			}
		}
	}
	b.WriteString("\n}\n")
	return os.WriteFile(file, b.Bytes(), 0o644)
}

var tenorDistribution = regexp.MustCompile(`(?m)^Tenor distribution (\S+)`)

func tenorVersion() string {
	b, _ := os.ReadFile(tenorManifest)
	if m := tenorDistribution.FindSubmatch(b); m != nil {
		return string(m[1])
	}
	return "non trouvé"
}

func or(s, fallback string) string {
	if s == "" {
		return fallback
	}
	return s
}

// findRoot is the nearest directory above the working directory that holds toolchains.json.
func findRoot() (string, error) {
	dir, err := os.Getwd()
	if err != nil {
		return "", err
	}
	for {
		if _, err := os.Stat(filepath.Join(dir, "toolchains.json")); err == nil {
			return dir, nil
		}
		parent := filepath.Dir(dir)
		if parent == dir {
			return "", errors.New("toolchains.json not found in the working directory or above")
		}
		dir = parent
	}
}

// pad and lpad fill s with spaces to width characters (not bytes: accented names), on the right
// or on the left.
func pad(s string, width int) string {
	return s + strings.Repeat(" ", max(0, width-utf8.RuneCountInString(s)))
}

func lpad(s string, width int) string {
	return strings.Repeat(" ", max(0, width-utf8.RuneCountInString(s))) + s
}
