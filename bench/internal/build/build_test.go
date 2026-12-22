package build

import "testing"

func TestCCommand(t *testing.T) {
	line := "gcc -pipe -O3 -march=x86-64-v3 -IC:/msys64/include -Iexamples/algos/x -DAPR_DECLARE_STATIC {src} -o {exe} -lws2_32 -lapr-1 -static -lomp"
	want := "clang -O3 -pipe -I/r/algos/x /r/a.c -o /r/a -lapr-1"
	if got := CCommand(line, "/r", "/r/a.c", "/r/a"); got != want {
		t.Errorf("\n got %s\nwant %s", got, want)
	}
	if got, want := CCommand("clang -ffp-contract=fast -ffp-contract=off {src} -o {exe} -lm", "/r", "/r/a.c", "/r/a"),
		"clang -O3 -ffp-contract=off /r/a.c -o /r/a -lm"; got != want {
		t.Errorf("\n got %s\nwant %s", got, want)
	}
}
