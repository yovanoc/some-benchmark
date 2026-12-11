#!/usr/bin/env python3
"""Check a built Zstd Go benchmark against the published 1 MiB fixture."""
import re
import subprocess
import sys
from pathlib import Path


result = subprocess.run([str(Path(sys.argv[1]).resolve()), "1", "1"],
                        capture_output=True, check=True, timeout=40)
expected = Path(__file__).with_name("expected.txt").read_bytes().replace(b"\r\n", b"\n")
assert result.stdout == expected, result.stdout
for (corpus, level), line in zip(((c, l) for c in ("text", "binary") for l in (1, 3)),
                                  result.stderr.decode().splitlines(), strict=True):
    m = re.fullmatch(fr"go {corpus} level {level}: 1048576 -> (\d+) bytes, ratio ([\d.]+), "
                     r"compress ([\d.]+) MB/s, decompress ([\d.]+) MB/s", line)
    assert m and all(float(v) > 0 for v in m.groups()), line
