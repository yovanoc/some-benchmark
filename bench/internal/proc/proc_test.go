package proc

import (
	"bytes"
	"os"
	"testing"
	"time"
)

func TestPinCPUs(t *testing.T) {
	// 4 cores with 2 SMT siblings each: CPU c and c+4 share core c.
	topo := "# CPU,Core\n0,0\n1,1\n2,2\n3,3\n4,0\n5,1\n6,2\n7,3\n"
	for _, c := range []struct {
		n             int
		allowed, want string
	}{
		{2, "0-7", "1,2"},         // core 0 left to the system
		{4, "0-7", "0,1,2,3"},     // every core
		{6, "0-7", "0,1,2,3,4,5"}, // then siblings
		{2, "2,3,6-7", "2,3"},     // restricted mask: cores 2 and 3
		{1, "2,3,6-7", "3"},       // the first allowed core left to the system
		{1, "5", "5"},
	} {
		if got, err := PinCPUs(c.n, c.allowed, topo); err != nil || got != c.want {
			t.Errorf("PinCPUs(%d, %q) = %q, %v; want %q", c.n, c.allowed, got, err, c.want)
		}
	}
	if _, err := PinCPUs(2, "5", topo); err == nil {
		t.Error("2 CPUs within one: no error")
	}
}

func TestRun(t *testing.T) {
	var out bytes.Buffer
	if _, code := Run([]string{"sh", "-c", "cat; exit 3"}, "proc.go", &out, 0); code != 3 || out.Len() == 0 {
		t.Errorf("exit status %d, %d bytes", code, out.Len())
	}
	// The time limit stops the children too: sh waits for sleep, which must not outlive it.
	start := time.Now()
	if _, code := Run([]string{"sh", "-c", "sleep 5 & wait"}, "/dev/null", nil, 200*time.Millisecond); code != TimedOut {
		t.Errorf("exit status %d, want %d", code, TimedOut)
	}
	if time.Since(start) > 3*time.Second {
		t.Error("the time limit did not stop the program")
	}
	if _, code := Run([]string{"no-such-program-here"}, "/dev/null", nil, 0); code != NotFound {
		t.Errorf("exit status %d, want %d", code, NotFound)
	}
}

func TestQuote(t *testing.T) {
	if got := Quote([]string{"env", "RUSTFLAGS=-C target-cpu=native", "", "a$b"}); got != `env RUSTFLAGS=-C\ target-cpu=native '' a\$b` {
		t.Error(got)
	}
}

// Measure through the launcher: exit statuses as Run gives them, the output, the time limit, and
// a peak resident set that is the program's, not the test binary's (SPEC §9.3).
func TestMeasureLauncher(t *testing.T) {
	launch, err := Launcher(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	var out bytes.Buffer
	if s := Measure([]string{"sh", "-c", "cat; exit 3"}, "proc.go", &out, 0, nil, launch); s.Code != 3 || out.Len() == 0 {
		t.Errorf("exit status %d, %d bytes", s.Code, out.Len())
	}
	if s := Measure([]string{"sh", "-c", "kill -9 $$"}, "/dev/null", nil, 0, nil, launch); s.Code != 128+9 {
		t.Errorf("killed: exit status %d, want %d", s.Code, 128+9)
	}
	if s := Measure([]string{"no-such-program-here"}, "/dev/null", nil, 0, nil, launch); s.Code != NotFound {
		t.Errorf("exit status %d, want %d", s.Code, NotFound)
	}
	start := time.Now()
	if s := Measure([]string{"sh", "-c", "sleep 5 & wait"}, "/dev/null", nil, 200*time.Millisecond, nil, launch); s.Code != TimedOut || time.Since(start) > 3*time.Second {
		t.Errorf("time limit: exit status %d after %v", s.Code, time.Since(start))
	}
	// A small program: its own few pages, not the test binary's resident set.
	small := Measure([]string{"true"}, "/dev/null", nil, 0, nil, launch)
	direct := Measure([]string{"true"}, "/dev/null", nil, 0, nil, "")
	if small.Code != 0 || small.MaxRSS <= 0 || small.MaxRSS >= direct.MaxRSS {
		t.Errorf("true: peak %d KiB through the launcher, want under the %d KiB of a start by Go", small.MaxRSS>>10, direct.MaxRSS>>10)
	}
	// A program that touches 64 MiB: counted.
	big := Measure([]string{"dd", "if=/dev/zero", "of=/dev/null", "bs=64M", "count=1"}, "/dev/null", nil, 0, nil, launch)
	if big.Code != 0 || big.MaxRSS < 60<<20 || big.User+big.Sys <= 0 {
		t.Errorf("dd: peak %d KiB, CPU %v, want over 60 MiB", big.MaxRSS>>10, big.User+big.Sys)
	}
	t.Logf("true: %d KiB through the launcher, %d KiB started by Go; dd 64 MiB: %d KiB", small.MaxRSS>>10, direct.MaxRSS>>10, big.MaxRSS>>10)
}

// The launcher's own pages: a program it cannot run never executes anything of its own, so its
// peak is what the fork of the launcher left, which must be nearly nothing.
func TestLauncherFloor(t *testing.T) {
	launch, err := Launcher(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	if s := Measure([]string{"no-such-program-here"}, "/dev/null", nil, 0, nil, launch); s.Code != NotFound || s.MaxRSS > 256<<10 {
		t.Errorf("exit status %d, peak %d KiB; want %d and at most 256 KiB", s.Code, s.MaxRSS>>10, NotFound)
	}
	if fi, err := os.Stat(launch); err != nil || fi.Size() > 64<<10 {
		t.Errorf("launcher: %v, %d bytes", err, fi.Size())
	}
}
