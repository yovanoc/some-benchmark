"""A report rendered elsewhere must not inherit the rendering machine's CPU."""

import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
    dest = Path(tmp)
    for name in ('report.py', 'report.template.html'):
        shutil.copy(root / name, dest)
    result = dest / 'revcomp/bin/results.json'
    result.parent.mkdir(parents=True)
    result.write_text('{"results":[]}')
    for expected in ('modèle CPU non renseigné', 'test CPU'):
        subprocess.run([sys.executable, dest / 'report.py'], check=True)
        html = (dest / 'report.html').read_text()
        assert json.dumps(expected) in html
        digest = '' if expected.startswith('modèle') else 'a' * 64
        assert '"stdoutSha256":' + json.dumps(digest) in html
        result.with_suffix('.stdout-sha256').write_text('a' * 64)
        result.with_suffix('.model').write_text('test CPU\n')
    result.with_suffix('.stdout-sha256').write_text('invalid')
    bad = subprocess.run([sys.executable, dest / 'report.py'], capture_output=True)
    assert bad.returncode and b'invalid stdout SHA-256' in bad.stderr
