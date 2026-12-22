package page

import (
	"bytes"
	"os"
	"path/filepath"

	"github.com/yuin/goldmark"
	"github.com/yuin/goldmark/extension"
	"github.com/yuin/goldmark/parser"
)

// specHTML renders SPEC.md (root) to HTML for the page (#spec), so that report.html carries the
// specification its results were measured under, and each tagged report keeps its own. Headings get
// ids ("5-langage-pur", "a1-bignums"...) the page links to. Raw HTML of the Markdown is escaped. ""
// when there is no SPEC.md.
func specHTML(root string) (string, error) {
	src, err := os.ReadFile(filepath.Join(root, "SPEC.md"))
	if os.IsNotExist(err) {
		return "", nil
	}
	if err != nil {
		return "", err
	}
	md := goldmark.New(goldmark.WithExtensions(extension.GFM), goldmark.WithParserOptions(parser.WithAutoHeadingID()))
	var b bytes.Buffer
	if err := md.Convert(src, &b); err != nil {
		return "", err
	}
	return b.String(), nil
}
