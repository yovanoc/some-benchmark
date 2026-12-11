#!/usr/bin/env python3
"""Usage: test_partial_output.py COMMAND [ARG ...] (appends the digit count)."""
import subprocess
import sys
from pathlib import Path

if not sys.argv[1:]:
    raise SystemExit(__doc__)

fixture = Path(__file__).with_name("expected.txt").read_bytes()
digits = b"".join(line.split(b"\t", 1)[0] for line in fixture.splitlines())
for n in (0, 1, 9, 10, 11, 27, 30):
    expected = b"".join(
        digits[i:min(i+10, n)].ljust(10) + f"\t:{min(i+10, n)}\n".encode()
        for i in range(0, n, 10)
    )
    result = subprocess.run([*sys.argv[1:], str(n)], capture_output=True, check=True, timeout=30)
    if result.stdout != expected or result.stderr:
        raise SystemExit(f"N={n}: expected {expected!r}, got {result.stdout!r}; stderr {result.stderr!r}")
