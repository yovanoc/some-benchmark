#!/usr/bin/env python3
"""Check Knucleotide Java #1 or C# #1. Usage: test_managed_ties.py COMMAND [ARG ...]."""
import collections
import subprocess
import sys
import tempfile


def expected(sequence):
    lines = []
    for k in (1, 2):
        counts = collections.Counter(sequence[i:i+k] for i in range(len(sequence)-k+1))
        total = len(sequence) - k + 1
        lines.extend(f"{word} {count * 100 / total:.3f}\n"
                     for word, count in sorted(counts.items(), key=lambda row: (-row[1], row[0])))
        lines.append("\n")
    for word in ("GGT", "GGTA", "GGTATT", "GGTATTTTAATT", "GGTATTTTAATTTATAGT"):
        count = sum(sequence.startswith(word, i) for i in range(len(sequence)))
        lines.append(f"{count}\t{word}\n")
    return "".join(lines).encode()


def main(command):
    if not command:
        raise SystemExit(__doc__)
    cycle = "AACAGATCCGCTGGTT"
    for sequence in (cycle * 10 + "A", "T" + cycle * 8, "GGTATTTTAATTTATAGT" * 8):
        # Ordinary LF FASTA, with THREE last and long enough for every query.
        lines = [sequence[i:i+60] for i in range(0, len(sequence), 60)]
        raw = ">ONE small fixture\nACGT\n>TWO small fixture\nTGCA\n>THREE ties\n" + "\n".join(lines) + "\n"
        with tempfile.TemporaryFile() as fasta:
            fasta.write(raw.encode())
            fasta.seek(0)
            result = subprocess.run(command, stdin=fasta, capture_output=True, check=True, timeout=30)
        oracle = expected(sequence)
        if result.stdout != oracle or result.stderr:
            raise AssertionError(f"expected {oracle!r}, got {result.stdout!r}; stderr {result.stderr!r}")


if __name__ == "__main__":
    main(sys.argv[1:])
