#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
go build -o "$tmp/knucleotide" "$here/reference-go/knucleotide-go-7.go"
python3 - "$here/input.txt" "$tmp/no-lf.fa" <<'PY'
from pathlib import Path
import sys
raw = Path(sys.argv[1]).read_bytes()
assert raw.endswith(b"\n")
Path(sys.argv[2]).write_bytes(raw[:-1])
PY
for workers in 1 16; do
    for input in "$here/input.txt" "$tmp/no-lf.fa"; do
        BENCH_CPU=$workers "$tmp/knucleotide" < "$input" > "$tmp/out"
        cmp "$here/expected.txt" "$tmp/out"
    done
done
