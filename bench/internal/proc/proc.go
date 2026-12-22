// Package proc runs the programs of the benchmarks: with a time limit that also stops their child
// processes, exit statuses as a shell gives them, and shell quoting of command lines.
package proc

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"strings"
	"syscall"
	"time"
)

// Exit statuses as a shell gives them.
const (
	TimedOut = 124 // the program exceeded its time limit (as timeout(1))
	NotFound = 127 // the program cannot start
)

// Run runs argv with its standard input read from the file stdin and its standard output written
// to stdout (nil: discarded); its standard error is discarded. After timeout (0: none) the program
// and its children are killed. Run returns the wall time and the exit status: 0, the status of the
// program, TimedOut, 128+N when a signal N killed it, or NotFound.
func Run(argv []string, stdin string, stdout io.Writer, timeout time.Duration) (time.Duration, int) {
	in, err := os.Open(stdin)
	if err != nil {
		return 0, 1
	}
	defer in.Close()
	ctx := context.Background()
	if timeout > 0 {
		var cancel context.CancelFunc
		ctx, cancel = context.WithTimeout(ctx, timeout)
		defer cancel()
	}
	cmd := exec.CommandContext(ctx, argv[0], argv[1:]...)
	cmd.Stdin, cmd.Stdout = in, stdout
	// Its own process group, so that the time limit stops the children too (multiprocessing).
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	cmd.Cancel = func() error { return syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL) }
	cmd.WaitDelay = time.Second
	start := time.Now()
	err = cmd.Run()
	elapsed := time.Since(start)
	return elapsed, status(ctx, err)
}

func status(ctx context.Context, err error) int {
	if err == nil {
		return 0
	}
	if ctx.Err() == context.DeadlineExceeded {
		return TimedOut
	}
	var ee *exec.ExitError
	if !errors.As(err, &ee) {
		return NotFound
	}
	if ws, ok := ee.Sys().(syscall.WaitStatus); ok && ws.Signaled() {
		return 128 + int(ws.Signal())
	}
	return ee.ExitCode()
}

// ExitCode is the exit status of a finished command: 0, its status, or 1 when it could not run.
func ExitCode(err error) int {
	var ee *exec.ExitError
	switch {
	case err == nil:
		return 0
	case errors.As(err, &ee) && ee.ExitCode() > 0:
		return ee.ExitCode()
	}
	return 1
}

// Have says whether the program name is on the PATH.
func Have(name string) bool {
	_, err := exec.LookPath(name)
	return err == nil
}

// Quote writes argv as one shell command line, each argument quoted as bash printf %q does.
func Quote(argv []string) string {
	q := make([]string, len(argv))
	for i, a := range argv {
		q[i] = quote(a)
	}
	return strings.Join(q, " ")
}

func quote(s string) string {
	if s == "" {
		return "''"
	}
	var b strings.Builder
	for _, r := range s {
		if !(r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9' || strings.ContainsRune("_@%+=:,./-", r)) {
			b.WriteByte('\\')
		}
		b.WriteRune(r)
	}
	return b.String()
}

// Sample is one measured run of a program (Measure).
type Sample struct {
	Wall, User, Sys time.Duration
	MaxRSS          int64 // peak resident set of the waited process, in bytes (ru_maxrss)
	Code            int   // exit status, as Run gives it
}

// Measure runs argv as Run does, with the environment env (nil: this process's), and returns its
// wall time from the start of the process to its end, its user and system CPU time and its peak
// resident set (the rusage of the waited process: SPEC §9.3). With a launcher (Launcher), the
// program is started by it (launcher/launch.zig) and these are the rusage it reports, so that the peak resident set is
// the program's and not bench's; without one, those of the process Go starts.
func Measure(argv []string, stdin string, stdout io.Writer, timeout time.Duration, env []string, launcher string) Sample {
	in, err := os.Open(stdin)
	if err != nil {
		return Sample{Code: 1}
	}
	defer in.Close()
	ctx := context.Background()
	if timeout > 0 {
		var cancel context.CancelFunc
		ctx, cancel = context.WithTimeout(ctx, timeout)
		defer cancel()
	}
	var report, w *os.File
	if launcher != "" {
		if report, w, err = os.Pipe(); err != nil {
			return Sample{Code: 1}
		}
		defer report.Close()
		argv = append([]string{launcher}, argv...)
	}
	cmd := exec.CommandContext(ctx, argv[0], argv[1:]...)
	cmd.Stdin, cmd.Stdout, cmd.Env = in, stdout, env
	if w != nil {
		cmd.ExtraFiles = []*os.File{w} // fd 3 of the launcher
	}
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	cmd.Cancel = func() error { return syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL) }
	cmd.WaitDelay = time.Second
	start := time.Now()
	err = cmd.Start()
	if w != nil {
		w.Close()
	}
	if err == nil {
		err = cmd.Wait()
	}
	s := Sample{Wall: time.Since(start), Code: status(ctx, err)}
	if launcher == "" {
		if cmd.ProcessState != nil {
			s.User, s.Sys = cmd.ProcessState.UserTime(), cmd.ProcessState.SystemTime()
			if ru, ok := cmd.ProcessState.SysUsage().(*syscall.Rusage); ok {
				s.MaxRSS = int64(ru.Maxrss) * maxRSSUnit
			}
		}
		return s
	}
	// The launcher's report: "STATUS UTIME_US STIME_US MAXRSS". None when it was stopped (time limit)
	// or could not run the program to its end: its own exit status stays.
	b, _ := io.ReadAll(report)
	var ws syscall.WaitStatus
	var utime, stime, rss int64
	if n, _ := fmt.Sscanf(string(b), "%d %d %d %d", &ws, &utime, &stime, &rss); n != 4 || s.Code != 0 {
		if s.Code == 0 {
			s.Code = 1
		}
		return s
	}
	s.User, s.Sys, s.MaxRSS = time.Duration(utime)*time.Microsecond, time.Duration(stime)*time.Microsecond, rss*maxRSSUnit
	switch {
	case ws.Exited():
		s.Code = ws.ExitStatus()
	case ws.Signaled():
		s.Code = 128 + int(ws.Signal())
	default:
		s.Code = 1
	}
	return s
}
