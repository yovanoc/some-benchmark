package foreign

import (
	"encoding/json"
	"maps"
	"os"
)

// Prune removes from the JSON file path (written by Merge) the programs that keep says nothing of:
// those removed from algos/ since their profile. Kept out of foreign.go, whose content is the
// classification rules (Rules). Without the file, nothing to do.
func Prune(path string, keep map[string]bool) error {
	b, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	all := map[string]json.RawMessage{}
	if err := json.Unmarshal(b, &all); err != nil {
		return err
	}
	n := len(all)
	maps.DeleteFunc(all, func(label string, _ json.RawMessage) bool { return !keep[label] })
	if len(all) == n {
		return nil
	}
	b, err = json.MarshalIndent(all, "", " ")
	if err != nil {
		return err
	}
	return os.WriteFile(path, b, 0o644)
}
