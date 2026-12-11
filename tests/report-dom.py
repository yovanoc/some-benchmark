"""Exercise the local report in Chromium. Pass the browser executable as argv[1]."""

import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
# Exercise the historical rows, but use an ordinary name containing markup characters.
match = re.search(r'<script[^>]*id="data"[^>]*>(.*?)</script>', (root / 'report.html').read_text(), re.S)
assert match is not None, 'historical report payload missing'
data = json.loads(match[1])
name = 'N < 8 & <em>exact</em>'
data['tables']['multi'][0]['algo'] = name
script = '''<script>
const assert = flag => { if (!flag) throw Error('DOM test failed'); };
const row = () => document.querySelector('#t tr.row');
assert(row().querySelector('b').textContent === 'N < 8 & <em>exact</em>' && !row().querySelector('em'));
row().click();
assert(row().getAttribute('aria-expanded') === 'true' && document.querySelector('.det tbody tr'));
assert(document.querySelector('.det a.src[href*="/blob/"]'));
assert([...document.querySelectorAll('#t th[title]')].some(th => th.title.includes('Compilation')));
row().dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true}));
assert(!document.querySelector('.det') && row() === document.activeElement);
document.querySelector('#tbl [data-v="single"]').click();
document.querySelector('#met [data-v="mem"]').click();
assert(document.querySelector('#gridh').textContent.includes('Mémoire') && document.querySelectorAll('#pod .r').length > 0);
const version = document.querySelector('#pick');
assert(version.options.length > 1);
version.selectedIndex = 1;
version.dispatchEvent(new Event('change'));
assert(document.querySelector('#old').textContent.includes('rapport du tag'));
version.selectedIndex = 0;
version.dispatchEvent(new Event('change'));
assert(!document.querySelector('#old').textContent);
document.body.setAttribute('data-dom-test','passed');
</script>'''
page = (root / 'report.template.html').read_text().replace('/*DATA*/null', json.dumps(data).replace('</', '<\\/')).replace('</body>', script + '</body>')
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp) / 'report.html'
    path.write_text(page)
    dom = subprocess.check_output([sys.argv[1], '--headless', '--disable-gpu', '--disable-background-networking', '--no-first-run',
                                   f'--user-data-dir={tmp}/profile', '--dump-dom', path.as_uri()], timeout=30)
    assert b'<body data-dom-test="passed"' in dom
