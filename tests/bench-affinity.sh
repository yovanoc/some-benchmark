#!/usr/bin/env bash
# Linux: pinning must respect a restricted parent affinity mask.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$root/bench.sh" "$tmp/"
mkdir -p "$tmp/demo/bin"
cd "$tmp"
cpu=$(awk '/^Cpus_allowed_list:/ {split($2, a, /[-,]/); print a[1]}' /proc/self/status)
printf '%s\n' "$cpu" >demo/expected.txt
cat >read-affinity <<'SCRIPT'
#!/bin/sh
awk '/^Cpus_allowed_list:/ {print $2}' /proc/self/status
SCRIPT
chmod +x read-affinity
printf './read-affinity\n' >demo/bin/rust.run
BENCH_PIN=1 BENCH_CPU=1 taskset -c "$cpu" bash bench.sh check demo
rc=0
BENCH_PIN=1 BENCH_CPU=2 taskset -c "$cpu" bash bench.sh check demo || rc=$?
[[ $rc == 2 ]] || { echo "unsatisfiable budget: expected exit 2, got $rc" >&2; exit 1; }
