#!/usr/bin/env bash
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$root/bench.sh" "$tmp/"
mkdir -p "$tmp/demo/bin"
printf 'cat\n' > "$tmp/demo/bin/c.run"
check() { BENCH_CPU= LANGS= FILTER="${1:-}" bash "$tmp/bench.sh" check demo; }
printf 'ok\r\n' > "$tmp/demo/expected.txt"
cp "$tmp/demo/expected.txt" "$tmp/demo/input.txt"
check
printf 'ok\n' > "$tmp/demo/input.txt"
if check; then echo 'CRLF mismatch was accepted' >&2; exit 1; fi
cp "$tmp/demo/expected.txt" "$tmp/demo/input.txt"
if check '^rust$'; then echo 'empty selection was accepted' >&2; exit 1; fi
mv "$tmp/demo/expected.txt" "$tmp/demo/expected.bin"
printf '\000\377\r\n' > "$tmp/demo/expected.bin"
cp "$tmp/demo/expected.bin" "$tmp/demo/input.txt"
check
# The canonical input differs; check-size must select the timed FASTA file.
printf 'timed\n' > "$tmp/demo/bin/input-200.txt"
cp "$tmp/demo/bin/input-200.txt" "$tmp/oracle"
run_size() { BENCH_CPU= LANGS= FILTER= bash "$tmp/bench.sh" check-size "$@"; }
run_size demo 200 "$tmp/oracle"
if run_size demo 200 "$tmp/demo/expected.bin"; then exit 1; fi
if run_size demo 200 "$tmp/no-such-oracle"; then exit 1; fi
# Argument workloads must not silently use args.txt either.
mkdir -p "$tmp/numeric/bin"
printf 'echo\n' > "$tmp/numeric/bin/c.run"
printf '1\n' > "$tmp/numeric/args.txt"
printf '10 20\n' > "$tmp/numeric-expected"
run_size numeric '10|20' "$tmp/numeric-expected"
