#!/usr/bin/env python3
"""Check complete unaligned-width PBMs against scalar Mandelbrot fixtures."""
import subprocess
import sys
from pathlib import Path


candidate = Path(sys.argv[1]).resolve()
cases = {
    1: "00",
    7: "00041e7e7e1e04",
    9: "0000020007800f803f803f800f8007800200",
    17: "000000000000001800001a00007f0000ff0001ff001dff801fff001fff001dff8001ff0000ff00007f00001a00001800000000",
}
for n, payload in cases.items():
    result = subprocess.run([candidate, str(n)], capture_output=True, check=True, timeout=30)
    expected = f"P4\n{n} {n}\n".encode() + bytes.fromhex(payload)
    assert result.stdout == expected and not result.stderr, result
