"""Usage: python3 test_java_output.py CLASS_DIR [JAVA]."""
import os
import subprocess
import sys
from pathlib import Path


command = [sys.argv[2] if len(sys.argv) > 2 else "java", "-cp", str(Path(sys.argv[1]).resolve()), "revcomp"]
env = {**os.environ, "BENCH_CPU": "2"}
cases = [
    (b"", b""),
    (b">x", b">x"),
    (b">x\n", b">x\n"),
    (b">x\nA", b">x\nT"),
    (b">x\nACG\n", b">x\nCGT\n"),
    (b">a\nAC\n>b\nTAG", b">a\nGT\n>b\nCTA"),
    (b">a\nAC\n\nG\n>b\nTAG\n", b">a\nCG\n\nT\n>b\nCTA\n"),
    (b">x\n" + b"ACGT\n" * 65536, b">x\n" + b"ACGT\n" * 65536),
]
for i, (data, expected) in enumerate(cases):
    result = subprocess.run(command, input=data, capture_output=True, env=env, timeout=30)
    if (result.returncode, result.stdout, result.stderr) != (0, expected, b""):
        raise SystemExit(f"case {i}: expected {len(expected)} bytes, got {len(result.stdout)}; {result.returncode=} {result.stderr[:250]=}")
