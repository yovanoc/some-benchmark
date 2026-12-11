#!/usr/bin/env python3
"""Check Rust knucleotide #7. Usage: test_rust_output.py path/to/executable."""
import collections
import os
import subprocess
import sys
from pathlib import Path

PATTERNS = (b"GGT", b"GGTA", b"GGTATT", b"GGTATTTTAATT", b"GGTATTTTAATTTATAGT")


def expected(sequence):
    sequence = sequence.upper()
    blocks = []
    for k in (1, 2):
        counts = collections.Counter(sequence[i:i+k] for i in range(len(sequence)-k+1))
        total = sum(counts.values())
        blocks += [key + f" {100 * count / total:.3f}\n".encode()
                   for key, count in sorted(counts.items(), key=lambda row: (-row[1], row[0]))]
        blocks.append(b"\n")
    for key in PATTERNS:
        count = sum(sequence[i:i+len(key)] == key for i in range(len(sequence)-len(key)+1))
        blocks.append(str(count).encode() + b"\t" + key + b"\n")
    return b"".join(blocks)


def check(exe, name, raw, oracle):
    for threads in ("1", "4"):
        run = subprocess.run([exe], input=raw, capture_output=True, check=True,
                             env={**os.environ, "BENCH_CPU": threads}, timeout=30)
        if run.stdout != oracle or run.stderr:
            raise AssertionError(f"{name} / {threads}: expected {oracle!r}, got {run.stdout!r}; stderr {run.stderr!r}")


def fixtures():
    seq = b"GGTAACGTGGTATTTTAATTTATAGT"
    header = b">ONE\nTTAA\n>THREE test\n"
    precision = b"A" * 96 + b"C" * (4553 - 96)
    yield "canonical line", header + seq + b"\n", seq
    yield "EOF without LF", header + seq, seq
    yield "CRLF wrapped", (header + seq[:14] + b"\n" + seq[14:] + b"\n").replace(b"\n", b"\r\n"), seq
    yield "next record", header + seq + b"\n>FOUR\nTTTTTTTTTTT\n", seq
    yield "tie order", b">THREE\nACGTACGT\n", b"ACGTACGT"
    yield "percentage precision", b">THREE\n" + precision + b"\n", precision


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    for name, raw, sequence in fixtures():
        check(sys.argv[1], name, raw, expected(sequence))
    here = Path(__file__).parent
    check(sys.argv[1], "repo fixture", (here / "input.txt").read_bytes(), (here / "expected.txt").read_bytes())
