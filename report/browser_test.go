package main

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/chromedp/chromedp"
)

// browser starts a headless Chrome for one test: REPORT_BROWSER, or the Chrome or Chromium that
// chromedp finds. The test is skipped when there is none.
func browser(t *testing.T) context.Context {
	t.Helper()
	opts := chromedp.DefaultExecAllocatorOptions[:]
	if path := os.Getenv("REPORT_BROWSER"); path != "" {
		opts = append(opts, chromedp.ExecPath(path))
	}
	alloc, cancelAlloc := chromedp.NewExecAllocator(context.Background(), opts...)
	ctx, cancelCtx := chromedp.NewContext(alloc)
	t.Cleanup(func() { cancelCtx(); cancelAlloc() })
	// The first run starts the browser, which lives as long as ctx: no timeout on it.
	if err := chromedp.Do(ctx); err != nil {
		if errors.Is(err, exec.ErrNotFound) || strings.Contains(err.Error(), "executable file not found") {
			t.Skipf("no Chrome or Chromium (set REPORT_BROWSER): %v", err)
		}
		t.Fatal(err)
	}
	ctx, cancelTimeout := context.WithTimeout(ctx, 60*time.Second)
	t.Cleanup(cancelTimeout)
	return ctx
}

// The page works in a browser, on the data of the committed report.html (its historical rows).
func TestDOM(t *testing.T) {
	committed, err := os.ReadFile("../report.html")
	if err != nil {
		t.Fatal(err)
	}
	m := regexp.MustCompile(`(?s)<script[^>]*id="data"[^>]*>(.*?)</script>`).FindSubmatch(committed)
	if m == nil {
		t.Fatal("historical report payload missing")
	}
	var data map[string]any
	if err := json.Unmarshal(m[1], &data); err != nil {
		t.Fatal(err)
	}
	// Exercise the historical rows, but use an ordinary name containing markup characters.
	data["tables"].(map[string]any)["multi"].([]any)[0].(map[string]any)["algo"] = "N < 8 & <em>exact</em>"
	// An écosystème table: the rows of the single-thread table under another key.
	tables := data["tables"].(map[string]any)
	tables["eco-single"] = tables["single"]
	delete(tables, "eco-multi") // the category opens on its first table: eco-single here
	// A SPEC with two sections, which the method page links to.
	// A witness of the opt table (SPEC §5.4) and the check of the opt program.
	opt0 := tables["opt"].([]any)[0].(map[string]any)
	p0 := opt0["programs"].([]any)[0].(map[string]any)
	wit := map[string]any{}
	for k, v := range p0 {
		wit[k] = v
	}
	wit["name"] = "rust-single"
	opt0["witnesses"] = []any{wit}
	p0["opt"] = "Conforme (SPEC §5.4) : plus rapide que le meilleur programme single ou multi de son langage, 0,80 × le temps de rust-single"
	// The programs that do nothing (SPEC §9.3), under the single-thread tables only.
	data["startup"] = map[string]any{"single": map[string]any{"algo": "startup", "rounds": 30, "programs": []any{
		map[string]any{"name": "java-single", "lang": "java", "w": []float64{0.046, 0.045, 0.044}, "m": []float64{40, 41, 42}},
		map[string]any{"name": "c-single", "lang": "c", "src": "algos/startup/single/c/main.c", "w": []float64{0.0008, 0.0009, 0.0007}, "m": []float64{1.5, 1.5, 1.5}}}}}
	data["spec"] = `<h1>Spécification</h1><h2 id="10-classement-et-score">10. Classement et score</h2><h3 id="54-opt">5.4 opt</h3>`
	payload, _ := json.Marshal(data)
	page := strings.Replace(string(template), "/*DATA*/null", string(payload), 1)
	path := filepath.Join(t.TempDir(), "report.html")
	if err := os.WriteFile(path, []byte(page), 0o644); err != nil {
		t.Fatal(err)
	}
	check := `(() => {
const assert = (flag, what) => { if (!flag) throw Error('DOM test failed: ' + what); };
const row = () => document.querySelector('#t tr.row');
assert(document.querySelector('#met [data-v="cost"]').getAttribute('aria-pressed') === 'true' && document.querySelector('#met button').dataset.v === 'cost', 'opens on the cost, first measure');
assert(/^Le plus économe\nLa mémoire × temps d'un programme est son temps réel multiplié par sa mémoire/.test(document.querySelector('#win .tip').title), 'cost subtitle tooltip');
assert(row().querySelector('b').textContent === 'N < 8 & <em>exact</em>' && !row().querySelector('em'), 'escaped name');
row().click();
assert(row().getAttribute('aria-expanded') === 'true' && document.querySelector('.det tbody tr'), 'details open');
assert(document.querySelector('.det a.src[href*="/blob/"]'), 'source link');
assert([...document.querySelectorAll('#t th[title]')].some(th => th.title.includes('Compilation')), 'language tooltip');
row().dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true}));
assert(!document.querySelector('.det') && row() === document.activeElement, 'details closed by keyboard');
const shown = () => [...document.querySelectorAll('#tbl button')].filter(b => !b.hidden).map(b => b.dataset.v).join(' ');
assert(!document.querySelector('#cat').hidden && !shown().includes('eco'), 'langage pur tables');
document.querySelector('#cat [data-v="eco"]').click();
assert(shown() === 'eco-single' && document.querySelector('#tbl [data-v="eco-single"]').getAttribute('aria-pressed') === 'true' && document.querySelector('#podh .tip').title.includes('écosystème'), 'écosystème category');
document.querySelector('#cat [data-v="pur"]').click();
assert(document.querySelector('#tbl [data-v="multi"]').getAttribute('aria-pressed') === 'true', 'back to langage pur');
document.querySelector('#tbl [data-v="opt"]').click();
row().click();
const det = document.querySelector('.det').textContent;
assert(det.includes('rust-single') && det.includes('témoin, non classé') && det.includes('conforme au §5.4'), 'opt witnesses: ' + det.slice(0, 300));
row().click();
assert(!document.querySelector('#startup') && document.querySelector('#met2 [data-v="startup"]').hidden, 'no empty-program button without its results');
document.querySelector('#tbl [data-v="single"]').click();
const vide = document.querySelector('#met2 [data-v="startup"]');
assert(!vide.hidden, 'empty-program button with its results');
vide.click();
const up = [...document.querySelectorAll('#t tbody tr')].map(tr => tr.textContent).join('|');
assert(vide.getAttribute('aria-pressed') === 'true' && !document.querySelector('#met [aria-pressed="true"]') && document.querySelector('#podh').textContent === 'Non classé' && document.querySelector('#pod').textContent.includes('part fixe') && document.querySelector('#t').classList.contains('unranked') && document.querySelectorAll('#pod .r').length === 0, 'empty program: not ranked');
const link = document.querySelector('#t tbody a.src');
assert(link && link.textContent === 'C' && link.href.includes('/blob/') && link.href.endsWith('algos/startup/single/c/main.c'), 'empty program: the language links to its code');
assert(up === 'C0,00120 Mio·s0,8 ms–1,5 Mio|Java1,84 Mio·s45 ms–41,0 Mio', 'empty program table: ' + up);
document.querySelector('#tbl [data-v="opt"]').click();
assert(document.querySelector('#met [data-v="cost"]').getAttribute('aria-pressed') === 'true' && !document.querySelector('#t').classList.contains('startup'), 'back to the cost without empty-program results');
document.querySelector('#tbl [data-v="single"]').click();
document.querySelector('#met [data-v="wall"]').click();
assert(!document.querySelector('#t').classList.contains('startup') && !document.querySelector('#nr') && document.querySelector('#podh').textContent !== 'Non classé', 'wall time: the grid again');
assert(!document.querySelector('#met [data-v="mem"]') && !document.querySelector('#met [data-v="cpu"]'), 'unranked measures apart from the ranked ones');
document.querySelector('#met2 [data-v="mem"]').click();
assert(document.querySelector('#met2 [data-v="mem"]').getAttribute('aria-pressed') === 'true' && !document.querySelector('#met [aria-pressed="true"]'), 'memory pressed, no ranked measure pressed');
assert(document.querySelector('#podh').textContent === 'Non classé' && document.querySelector('#t').classList.contains('unranked'), 'unranked notice');
assert(document.querySelector('#gridh').textContent.includes('Mémoire') && document.querySelectorAll('#pod .r').length === 0 && document.querySelector('#pod').textContent.includes('sans rang'), 'memory metric: shown, not ranked');
assert(![...document.querySelectorAll('#t .chip')].some(c => /^c[123l]$/.test(c.classList[1]) && !/Échec|&gt;|>/.test(c.textContent)), 'memory: no rank in the grid');
document.querySelector('#met [data-v="cost"]').click();
assert(document.querySelector('#gridh').textContent.includes('Mémoire × temps') && document.querySelectorAll('#pod .r').length > 0 && document.querySelector('#podh').textContent === 'Score en mémoire × temps (×1 = Rust)', 'cost metric: ranked and scored');
assert([...document.querySelectorAll('#t td[title]')].some(td => /s de temps réel × .* Mio de mémoire/.test(td.title)) && [...document.querySelectorAll('#pod .r')].some(d => /Face à Rust : temps réel ×.*, mémoire ×/.test(d.title)), 'cost split in the tooltips');
row().click();
assert([...document.querySelectorAll('.det th')].some(th => th.textContent === 'Mémoire × temps') && /\d Mio·s/.test(document.querySelector('.det tbody').textContent), 'cost column in the details, units after the numbers');
assert(![...document.querySelectorAll('.det th')].some(th => /IC 95|^$/.test(th.textContent)) && [...document.querySelectorAll('.det td[title]')].some(td => /^Temps réel : .*\n(IC 95 %|.*manche)/.test(td.title)), 'interval of the median in the tooltip of the wall time');
assert(!/Code ↗/.test(document.querySelector('.det').textContent), 'no Code button: the name is the link');
row().click();
document.querySelector('#met [data-v="wall"]').click();
assert(document.querySelectorAll('#pod .r').length > 0, 'wall time: ranked');
location.hash = '#methode';
dispatchEvent(new HashChangeEvent('hashchange'));
assert(!document.querySelector('#doc').hidden && document.querySelector('#foot').textContent.includes('Classement et score'), 'method page');
const toSpec = [...document.querySelectorAll('#foot a[href^="#"]')].find(a => a.getAttribute('href') !== '#spec' && a.getAttribute('href') !== '#');
assert(toSpec, 'method page links to sections of the SPEC');
location.hash = toSpec.getAttribute('href');
dispatchEvent(new HashChangeEvent('hashchange'));
assert(!document.querySelector('#specdoc').hidden && document.querySelector('#doc').hidden, 'SPEC page at a section');
location.hash = '';
dispatchEvent(new HashChangeEvent('hashchange'));
const version = document.querySelector('#pick');
assert(version.options.length > 1, 'versions');
version.selectedIndex = 1;
version.dispatchEvent(new Event('change'));
assert(document.querySelector('#old').textContent.includes('rapport du tag'), 'old version');
version.selectedIndex = 0;
version.dispatchEvent(new Event('change'));
assert(!document.querySelector('#old').textContent, 'current version');
return true;
})()`
	ctx := browser(t)
	if err := chromedp.Do(ctx, chromedp.Navigate("file://"+path)); err != nil {
		t.Fatal(err)
	}
	ok, err := chromedp.Run(ctx, chromedp.Evaluate[bool](check))
	if err != nil {
		t.Fatal(err)
	}
	if !ok {
		t.Fatal("DOM test failed")
	}
}
