package page

import (
	"bytes"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"strconv"
)

// Share is the share of the CPU time of a program spent in one library, in percent.
type Share struct {
	Lib string
	Pct float64
}

// Libs are the shares of the libraries of a program, by decreasing share; JSON keeps their order.
type Libs []Share

// MarshalJSON writes the libraries as one object, in order.
func (l Libs) MarshalJSON() ([]byte, error) {
	var b bytes.Buffer
	b.WriteByte('{')
	for i, s := range l {
		if i > 0 {
			b.WriteByte(',')
		}
		k, _ := json.Marshal(s.Lib)
		b.Write(k)
		b.WriteByte(':')
		b.WriteString(strconv.FormatFloat(s.Pct, 'f', -1, 64))
	}
	b.WriteByte('}')
	return b.Bytes(), nil
}

// UnmarshalJSON reads an object of libraries, keeping its order.
func (l *Libs) UnmarshalJSON(data []byte) error {
	d := json.NewDecoder(bytes.NewReader(data))
	if t, err := d.Token(); err != nil || t != json.Delim('{') {
		return errors.New("libs: object expected")
	}
	*l = nil
	for d.More() {
		t, err := d.Token()
		if err != nil {
			return err
		}
		var pct float64
		if err := d.Decode(&pct); err != nil {
			return err
		}
		*l = append(*l, Share{t.(string), pct})
	}
	return nil
}

// profile is what the report reads of the profile of a program in results/ALGO/foreign.json (make foreign,
// written by bench/internal/foreign).
type profile struct {
	Foreign float64 `json:"foreign"`
	Unknown float64 `json:"unknown"`
	Libs    Libs    `json:"libs"`
}

// foreignShares reads results/ALGO/foreign.json of an algorithm (algos is root/algos), or nothing.
func foreignShares(algos, algo string) map[string]profile {
	var shares map[string]profile
	if b, err := os.ReadFile(filepath.Join(filepath.Dir(algos), "results", algo, "foreign.json")); err == nil {
		if json.Unmarshal(b, &shares) != nil {
			return nil
		}
	}
	return shares
}
