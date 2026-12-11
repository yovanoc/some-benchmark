#!/bin/sh
set -eu
here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$here/reference-java/fasta-java-6.java" "$tmp/fasta.java"
javac -d "$tmp" "$tmp/fasta.java"
export BENCH_CPU=2
java -cp "$tmp" fasta 1000 > "$tmp/out"
cmp "$here/expected.txt" "$tmp/out"
check_digest() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum -c -
    else
        shasum -a 256 -c -
    fi
}
# Raw FASTA digests from an independent generator on either side of the buffer threshold.
java -cp "$tmp" fasta 184319 > "$tmp/out"
printf '%s  %s\n' fce9721f1e6be6c9bc4ff0fc1772b409dccbaf94dbc1205a64ac83aa7ea383fc "$tmp/out" | check_digest
java -cp "$tmp" fasta 184320 > "$tmp/out"
printf '%s  %s\n' 4c82aa74daf8cd320ca405a9fec486531130551992c4e77d2107fd438db5e61c "$tmp/out" | check_digest
java -cp "$tmp" fasta 184321 > "$tmp/out"
printf '%s  %s\n' aacb9d1f837801157763eae8dac80015aea38ca8b18b14cc937e2366285f4c3b "$tmp/out" | check_digest
