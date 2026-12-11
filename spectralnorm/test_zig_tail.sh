#!/usr/bin/env bash
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
zig build-exe -O ReleaseFast -lc --cache-dir "$tmp/cache" --global-cache-dir "$tmp/global-cache" \
    -femit-bin="$tmp/spectralnorm" "$here/reference-zig/spectralnorm-zig-2m.zig"

expected=(
    1.000000000 1.183350177 1.233644501 1.252537398 1.261217616 1.265778615 1.268413432
    1.270046306 1.271114520 1.271844019 1.272359925 1.272735511 1.273015711
)
for i in "${!expected[@]}"; do
    n=$((i + 1))
    BENCH_CPU=4 "$tmp/spectralnorm" "$n" >"$tmp/stdout" 2>"$tmp/stderr"
    [[ ! -s "$tmp/stderr" ]]
    printf '%s\n' "${expected[$i]}" | cmp - "$tmp/stdout"
done

if BENCH_CPU=4 "$tmp/spectralnorm" 0 >"$tmp/stdout" 2>"$tmp/stderr"; then
    echo 'N=0 unexpectedly succeeded' >&2
    exit 1
fi
[[ ! -s "$tmp/stdout" ]]
grep -q 'InvalidDimension' "$tmp/stderr"
