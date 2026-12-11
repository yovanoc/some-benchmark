#!/usr/bin/env python3
"""Check Zig knucleotide #1m. Usage: test_zig_output.py path/to/executable."""
from collections import Counter
from decimal import Decimal, ROUND_HALF_UP
import os
from pathlib import Path
import subprocess
import sys


PATTERNS = (b"GGT", b"GGTA", b"GGTATT", b"GGTATTTTAATT", b"GGTATTTTAATTTATAGT")


def expected(sequence):
    out = []
    for k in (1, 2):
        counts = Counter(sequence[i:i + k] for i in range(len(sequence) - k + 1))
        total = sum(counts.values())
        for word, count in sorted(counts.items(), key=lambda row: (-row[1], row[0])):
            percent = (Decimal(100 * count) / total).quantize(Decimal("0.001"), ROUND_HALF_UP)
            out.append(word + f" {percent}\n".encode())
        out.append(b"\n")
    for word in PATTERNS:
        count = sum(sequence[i:i + len(word)] == word for i in range(len(sequence) - len(word) + 1))
        out.append(str(count).encode() + b"\t" + word + b"\n")
    return b"".join(out)


def fixtures():
    header = b">ONE\nACGT\n>TWO\nTGCA\n>THREE\n"
    for name, sequence in (
        ("lexical ties", b"AACAGATCCGCTGGTT" * 10 + b"A"),
        ("percentage precision", b"A" * 4457 + b"C" * 96),
        ("halfway rounding", b"A" * 63 + b"C"),
    ):
        wrapped = b"\n".join(sequence[i:i + 60] for i in range(0, len(sequence), 60))
        yield name, header + wrapped + b"\n", expected(sequence)
    here = Path(__file__).parent
    yield "canonical repository fixture", (here / "input.txt").read_bytes(), (here / "expected.txt").read_bytes()


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    for name, raw, oracle in fixtures():
        for threads in ("1", "16"):
            run = subprocess.run([sys.argv[1]], input=raw, capture_output=True, check=True,
                                 env={**os.environ, "BENCH_CPU": threads}, timeout=30)
            if run.stdout != oracle or run.stderr:
                raise AssertionError(f"{name} / {threads}: expected {oracle!r}, got {run.stdout!r}; stderr {run.stderr!r}")
