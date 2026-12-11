#!/usr/bin/env bash
# A failed multi-table measurement must not overwrite archived data or report success.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cp "$root/bench.sh" "$tmp/"
cd "$tmp"
mkdir -p demo/bin mocks
printf 'demo | 100 | 10 | python\n' > bench-sizes.txt
for label in rust python; do echo true >"demo/bin/$label.run"; done
for ext in size slow model json md env stdout-sha256; do echo archived >"demo/bin/results-multi.$ext"; done
cat > mocks/hyperfine <<'MOCK'
#!/usr/bin/env bash
set -eu
while (( $# )); do
    case $1 in --export-json|--export-markdown) printf 'partial\n' >"$2"; shift;; esac
    shift
done
exit "${MOCK_STATUS:-42}"
MOCK
chmod +x mocks/hyperfine
rc=0
PATH="$tmp/mocks:$PATH" BENCH_CPU= FILTER= LANGS= TABLE= bash bench.sh bench demo || rc=$?
[[ $rc == 42 ]] || { echo "expected exit 42, got $rc" >&2; exit 1; }
for ext in size slow model json md env stdout-sha256; do grep -qx archived "demo/bin/results-multi.$ext"; done
if compgen -G 'demo/bin/results-single.*' >/dev/null; then exit 1; fi
MOCK_STATUS=0 PATH="$tmp/mocks:$PATH" BENCH_CPU= FILTER= LANGS= TABLE= bash bench.sh bench demo
for table in multi single; do
    for ext in md json; do grep -qx partial "demo/bin/results-$table.$ext"; done
done
grep -qx 'args: 100' demo/bin/results-multi.size
grep -qx 'TENOR_VT_STACK_RESERVE=512K' demo/bin/results-multi.env
grep -qx 'args: 10' demo/bin/results-single.size
# Empty selection and failed trials must not masquerade as fresh successful measurements.
for selection in absent rust; do
    echo false >demo/bin/rust.run
    rc=0
    PATH="$tmp/mocks:$PATH" BENCH_CPU= FILTER="^$selection$" LANGS= TABLE=multi bash bench.sh bench demo || rc=$?
    [[ $rc == 2 ]] || { echo "$selection: expected no measurements (2), got $rc" >&2; exit 1; }
done
grep -qx 'args: 100' demo/bin/results-multi.size
# The output gate must use the requested arguments, not the canonical fixture.
printf 'echo\n' >demo/bin/rust.run
printf '4\n' >demo/args.txt
printf '4\n' >demo/expected.txt
run_verified() {
    MOCK_STATUS=0 BENCH_EXPECTED="$1" PATH="$tmp/mocks:$PATH" BENCH_CPU= FILTER='^rust$' LANGS= TABLE=multi bash bench.sh bench demo 30
}
rc=0
run_verified demo/expected.txt || rc=$?
[[ $rc == 1 ]]
grep -qx 'args: 100' demo/bin/results-multi.size
printf '30\n' >demo/timed.expected
run_verified demo/timed.expected
grep -qx 'args: 30' demo/bin/results-multi.size
digest=$(sha256sum <demo/timed.expected | cut -d' ' -f1)
grep -qx "$digest" demo/bin/results-multi.stdout-sha256
# A successful unverified run must not inherit evidence from an older verified one.
run_verified ''
[[ -f demo/bin/results-multi.stdout-sha256 && ! -s demo/bin/results-multi.stdout-sha256 ]]

# Calibration must never publish an unmeasurable size (including a failing single table).
mkdir -p pidigits/bin binarytrees/bin
printf 'pidigits | 3000 | - | all\nbinarytrees | 19 | 17 | zig-1\n' >bench-sizes.txt
cp bench-sizes.txt sizes.before
printf 'false\n' >pidigits/bin/rust-4.run
printf 'true\n' >binarytrees/bin/rust-5.run
printf 'false\n' >binarytrees/bin/zig-1.run
for algo in pidigits binarytrees; do
    rc=0
    BENCH_CPU= FILTER= LANGS= bash bench.sh calibrate "$algo" || rc=$?
    [[ $rc == 2 ]]
    cmp sizes.before bench-sizes.txt
done
# Deterministic sub-threshold timings; only the first two ladder values work.
printf '#!/usr/bin/env bash\necho 1000000000\n' >mocks/date
chmod +x mocks/date
printf '#!/usr/bin/env bash\n[[ $1 -le 1000 ]]\n' >mocks/pidigits
chmod +x mocks/pidigits
printf '%s\n' "$tmp/mocks/pidigits" >pidigits/bin/rust-4.run
PATH="$tmp/mocks:$PATH" BENCH_CPU= FILTER= LANGS= bash bench.sh calibrate pidigits
grep -Eq '^pidigits +\| 1000 +\|' bench-sizes.txt
