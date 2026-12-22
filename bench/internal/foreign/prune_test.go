package foreign

import (
	"encoding/json"
	"os"
	"path/filepath"
	"testing"
)

func TestPrune(t *testing.T) {
	path := filepath.Join(t.TempDir(), "foreign.json")
	if err := Prune(path, nil); err != nil {
		t.Fatalf("no file: %v", err)
	}
	os.WriteFile(path, []byte(`{"tenor": {"foreign": 1}, "rust-old": {"foreign": 2}}`), 0o644)
	if err := Prune(path, map[string]bool{"tenor": true, "c": true}); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(path)
	var got map[string]json.RawMessage
	if err := json.Unmarshal(b, &got); err != nil {
		t.Fatal(err)
	}
	if _, ok := got["tenor"]; !ok || len(got) != 1 {
		t.Errorf("after Prune: %s", b)
	}
}
