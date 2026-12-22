package proc

import (
	"crypto/sha256"
	_ "embed"
	"encoding/hex"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
)

//go:embed launcher/launch.zig
var launchSource []byte

// Launcher returns the launcher of the measured programs (launcher/launch.zig), compiled into dir
// with zig the first time, under a name that changes with its source. Measure goes through it so
// that the peak resident set of a program is not that of bench (see launcher/launch.zig).
func Launcher(dir string) (string, error) {
	sum := sha256.Sum256(launchSource)
	exe := filepath.Join(dir, "launch-"+hex.EncodeToString(sum[:6]))
	if fi, err := os.Stat(exe); err == nil && fi.Mode()&0o111 != 0 {
		return exe, nil
	}
	if !Have("zig") {
		return "", fmt.Errorf("zig is needed to compile the launcher of the measured programs")
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	tmp, err := os.MkdirTemp(dir, "launch-build-")
	if err != nil {
		return "", err
	}
	defer os.RemoveAll(tmp)
	src := filepath.Join(tmp, "launch.zig")
	if err := os.WriteFile(src, launchSource, 0o644); err != nil {
		return "", err
	}
	// Static, without libc, stripped: a few KiB, so that its pages weigh nothing in the peak of the
	// program it forks.
	out, err := exec.Command("zig", "build-exe", "-O", "ReleaseSmall", "-fstrip", "-fsingle-threaded", "-fno-unwind-tables",
		"--cache-dir", filepath.Join(tmp, "cache"), "--global-cache-dir", filepath.Join(tmp, "global"),
		"-femit-bin="+filepath.Join(tmp, "launch"), src).CombinedOutput()
	if err != nil {
		return "", fmt.Errorf("cannot compile the launcher of the measured programs (zig): %v\n%s", err, out)
	}
	return exe, os.Rename(filepath.Join(tmp, "launch"), exe)
}
