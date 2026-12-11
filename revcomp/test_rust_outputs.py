"""Usage: python3 test_rust_outputs.py /path/to/rust-1 /path/to/rust-2"""
import os
import subprocess
import sys
from pathlib import Path

root = Path(__file__).parent
cases = [(b'', b''), (b'>x\n', b'>x\n'), (b'>x\nACG\n', b'>x\nCGT\n'),
         (b'>x\nACG', b'>x\nCGT'), (b'>a\nAC\n>b\nTAG', b'>a\nGT\n>b\nCTA'),
         ((root / 'input.txt').read_bytes(), (root / 'expected.txt').read_bytes())]
if len(sys.argv) != 3:
    raise SystemExit(__doc__)
for exe in sys.argv[1:]:
    for i, (data, expected) in enumerate(cases):
        output = subprocess.run([exe], input=data, capture_output=True, check=True,
                                env={**os.environ, 'BENCH_CPU': '2'}, timeout=30)
        if output.stdout != expected:
            raise SystemExit(f'{exe}: output mismatch for case {i}')
