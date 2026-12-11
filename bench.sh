#!/usr/bin/env bash
# Builds and benchmarks the examples that have reference implementations.
#
#   bench.sh list                    algorithms with reference implementations
#   bench.sh build ALGO...           compile every implementation into ALGO/bin/
#   bench.sh check ALGO              run each one on args.txt/input.txt and compare to expected
#   bench.sh bench ALGO [SIZE]       hyperfine over every implementation built for ALGO, in two
#                                    tables: multithreaded ones on the multi-thread size, the
#                                    single-threaded ones on a smaller size (bench-sizes.txt)
#   bench.sh calibrate [ALGO...]     recompute the sizes of bench-sizes.txt for this machine
#
# Every implementation compiled into ALGO/bin/ comes with ALGO/bin/LABEL.run, the command
# line that starts it (without arguments); bench and check only read those files.
#
# Environment: LANGS (languages to keep, e.g. 'tenor c rust'), FILTER (extended regex on
# labels, e.g. '^(tenor|rust-7)$'), HYPERFINE_OPTS, JAVA_OPTS, TENORC (default tenorc),
# BENCH_CPU (number of threads of every program, see below), BENCH_PIN (0: no pinning),
# TABLE (multi or single: only that table), ARGS_SINGLE (size of the single-thread table),
# MAX_TIME (seconds, default 5: slower implementations are left out of a table),
# TENOR_VT_STACK_RESERVE (default 512K, see below).
#
# BENCH_CPU=N: every multithreaded program reads BENCH_CPU in place of its processor count;
# the runtimes get the same number (OMP_NUM_THREADS, RAYON_NUM_THREADS, GOMAXPROCS,
# TOKIO_WORKER_THREADS, DOTNET_PROCESSOR_COUNT, -XX:ActiveProcessorCount), and bench/check run
# pinned to N physical cores (one logical CPU per core, core 0 left to the system when
# possible). Results then go to ALGO/bin/results-{multi,single}-cpuN.{md,json}.
set -uo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TENORC=${TENORC:-tenorc}
# Stack reserve of each Tenor virtual thread: 512K (the smallest accepted) in place of 1M. The
# runtime can make part of each stack resident; the RSS and timing effects depend on the target.
# Like GOMAXPROCS or -XX:ActiveProcessorCount, this setting is part of the measured configuration.
# Set it to 1M for the runtime's default.
export TENOR_VT_STACK_RESERVE=${TENOR_VT_STACK_RESERVE:-512K}
FILTER=${FILTER:-}
LANGS=${LANGS:-}
JAVA_OPTS=${JAVA_OPTS:-}
HYPERFINE_OPTS=${HYPERFINE_OPTS:-}
BENCH_CPU=${BENCH_CPU:-}
BENCH_PIN=${BENCH_PIN:-1}

if [[ -t 2 ]]; then RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' DIM=$'\e[2m' RST=$'\e[0m'
else RED= GRN= YEL= DIM= RST=; fi

log()  { printf '%s\n' "$*" >&2; }
ok()   { printf '  %s✓%s %-18s %s\n' "$GRN" "$RST" "$1" "${DIM}${2:-}${RST}" >&2; }
skip() { printf '  %s-%s %-18s %s\n' "$YEL" "$RST" "$1" "${YEL}$2${RST}" >&2; }
fail() { printf '  %s✗%s %-18s %s\n' "$RED" "$RST" "$1" "${RED}$2${RST}" >&2; FAILED+=("$ALGO/$1"); }
have() { command -v "$1" >/dev/null 2>&1; }

FAILED=()

list_algos() {
    local d
    for d in "$ROOT"/*/; do
        d=${d%/}
        compgen -G "$d/reference*" >/dev/null && [[ -d $d/src ]] && basename "$d"
    done
}

# Runs a build step, keeping its output in ALGO/bin/LABEL.log; prints the log tail on failure.
run_logged() {
    local label=$1; shift
    local logf="$BIN/$label.log"
    if "$@" >"$logf" 2>&1; then
        write_cmd "$label" "$@"   # only a successful build: a failed one keeps the binary of an earlier build
        return 0
    fi
    report_failure "$label" "$logf"
    return 1
}

# A source written against the Win32 API (fibers, timers) cannot build here: not an error.
report_failure() { # label log
    if grep -q "windows.h.*\(No such file\|not found\)" "$2"; then
        skip "$1" "Windows only (Win32 API)"
    else
        fail "$1" "build failed (see ${2#"$ROOT"/})"
        tail -n 8 "$2" | sed 's/^/      /' >&2
    fi
}

# Writes ALGO/bin/LABEL.cmd: the build command of LABEL (for make report), paths relative to the
# examples directory. bash -c "script" is written as the script itself.
write_cmd() { # label command...
    local label=$1; shift
    local text
    if [[ $1 == bash && $2 == -c ]]; then
        text=$3
    else
        text=$(printf '%q ' "$@"); text=${text% }
    fi
    printf '%s\n' "${text//$ROOT\//}" >"$BIN/$label.cmd"
}

write_run() { # label command...
    local label=$1; shift
    printf '%s\n' "$*" >"$BIN/$label.run"
}

# Label of a reference file: fasta-clang-3.c -> 3, fasta_nim_1.nim -> 1, binarytrees.c -> "".
variant_of() { # file, lang-word
    local base=${1##*/}; base=${base%.*}
    base=${base#"$ALGO"}; base=${base#[-_]}
    base=${base#"$2"}; base=${base#[-_]}
    printf '%s' "$base"
}
label_for() { local v; v=$(variant_of "$2" "$3"); printf '%s%s' "$1" "${v:+-$v}"; }

# ---------------------------------------------------------------------------- Tenor
build_tenor() {
    have "$TENORC" || { skip tenor "tenorc not found"; return; }
    local dir label exe
    for dir in "$ALGO_DIR"/src "$ALGO_DIR"/src-*; do
        [[ -d $dir ]] || continue
        label=tenor; [[ ${dir##*/} == src-* ]] && label="tenor-${dir##*/src-}"
        exe="$BIN/$label"
        if run_logged "$label" "$TENORC" --backend=llvm --opt-level=2 --target-cpu=native \
            --codegen-units=1 -o "$exe" "$dir"; then
            write_run "$label" "$exe"; ok "$label" "opt-level 2, target-cpu native"
        fi
    done
}

# ---------------------------------------------------------------------------- C
# The .build files were written for MSYS2 on Windows: adapt them to this machine.
linux_c_command() { # build-file src exe
    local cmd
    cmd=$(head -n1 "$1" | sed -E "s#(^| |-I)examples/#\\1$ROOT/#g")
    cmd=${cmd//\{src\}/$2}
    cmd=${cmd//\{exe\}/$3}
    cmd=$(sed -E \
        -e 's/-march=[^ ]+/-march=native -ffp-contract=off/' \
        -e 's/ -I[A-Za-z]:[^ ]*//g' \
        -e 's/ -DAPR_DECLARE_STATIC//' \
        -e 's/ -l(ws2_32|rpcrt4|mswsock|psapi|omp)\b//g' \
        -e 's/ -static\b//' <<<"$cmd")
    if [[ $cmd == *-lapr-1* ]]; then
        cmd="$cmd $(pkg-config --cflags --libs apr-1 2>/dev/null)"
    fi
    printf '%s' "$cmd"
}

build_c() {
    local src build label exe cmd
    for src in "$ALGO_DIR"/reference/*.c; do
        [[ -f $src ]] || continue
        label=$(label_for c "$src" clang)
        label=${label/c-gcc-/c-}
        # A bare .c without .build nor threads is a simple single-threaded baseline (as src-single).
        if [[ ! -f ${src%.c}.build ]] && ! grep -q -E 'pthread|omp' "$src"; then
            label="$label-single"
        fi
        exe="$BIN/$label"
        build=${src%.c}.build
        if [[ -f $build ]]; then
            cmd=$(linux_c_command "$build" "$src" "$exe")
        else
            cmd="clang -pipe -Wall -O3 -fomit-frame-pointer -march=native -ffp-contract=off -fopenmp -pthread $src -o $exe -lm"
        fi
        # <io.h> only serves _setmode(_fileno(stdout), _O_BINARY): a no-op outside Windows.
        if grep -q '#include <io.h>' "$src"; then
            mkdir -p "$BIN/.compat"
            printf '%s\n' '#include <unistd.h>' '#define _setmode(fd, mode) ((void)(fd), 0)' \
                '#define _fileno fileno' '#define _O_BINARY 0' >"$BIN/.compat/io.h"
            cmd="$cmd -I$BIN/.compat"
        fi
        if run_logged "$label" bash -c "$cmd"; then
            write_run "$label" "$exe"; ok "$label" "${cmd%% *} -O3 -march=native"
        fi
    done
}

# ---------------------------------------------------------------------------- Rust
build_rust() {
    local crate label name toolchain
    for crate in "$ALGO_DIR"/reference-rust/*/; do
        crate=${crate%/}
        [[ -f $crate/Cargo.toml ]] || continue
        have cargo || { skip rust "cargo not found"; return; }
        label="rust-$(variant_of "$crate" rust)"; [[ $label == rust- ]] && label=rust
        name=$(sed -nE 's/^name *= *"([^"]+)".*/\1/p' "$crate/Cargo.toml" | head -n1)
        toolchain=()
        # A pinned toolchain (pidigits: windows-gnu) does not exist here: use the default one.
        if [[ -f $crate/rust-toolchain.toml || -f $crate/rust-toolchain ]]; then
            toolchain=(env "RUSTUP_TOOLCHAIN=$(cd / && rustc --version >/dev/null 2>&1 && rustup show active-toolchain 2>/dev/null | cut -d' ' -f1)")
            [[ ${toolchain[1]} == RUSTUP_TOOLCHAIN= ]] && toolchain=()
        fi
        if run_logged "$label" "${toolchain[@]}" env \
            RUSTFLAGS="-C target-cpu=native" \
            CARGO_PROFILE_RELEASE_LTO=fat \
            CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1 \
            CARGO_PROFILE_RELEASE_OPT_LEVEL=3 \
            cargo build --release --quiet --manifest-path "$crate/Cargo.toml"; then
            cp "$crate/target/release/$name" "$BIN/$label"
            write_run "$label" "$BIN/$label"; ok "$label" "release, lto fat, target-cpu native"
        fi
    done
}

# ---------------------------------------------------------------------------- Go
build_go() {
    local src label req mod
    for src in "$ALGO_DIR"/reference-go/*.go; do
        [[ -f $src ]] || continue
        have go || { skip go "go not found"; return; }
        label=$(label_for go "$src" go)
        req=${src%.go}.require
        mod="$BIN/.go-$label"
        rm -rf "$mod"; mkdir -p "$mod"
        cp "$src" "$mod/main.go"
        (
            cd "$mod" || exit 1
            go mod init bench >/dev/null 2>&1 || exit 1
            if [[ -f $req ]]; then
                while read -r path version; do
                    [[ -n $path ]] && { go get "$path@$version" || exit 1; }
                done <"$req"
            fi
            go mod tidy && GOAMD64=v3 go build -trimpath -buildvcs=false -o "$BIN/$label" .
        ) >"$BIN/$label.log" 2>&1
        if [[ $? -eq 0 ]]; then
            write_cmd "$label" env GOAMD64=v3 go build -trimpath -buildvcs=false -o "$BIN/$label" .
            write_run "$label" "$BIN/$label"; ok "$label" "GOAMD64=v3"
        else
            report_failure "$label" "$BIN/$label.log"
        fi
    done
}

# ---------------------------------------------------------------------------- Zig
build_zig() {
    local src label libs
    for src in "$ALGO_DIR"/reference-zig/*.zig; do
        [[ -f $src ]] || continue
        have zig || { skip zig "zig not found"; return; }
        label=$(label_for zig "$src" zig)
        libs=(-lc)
        if [[ -f ${src%.zig}.libs ]]; then
            while read -r l; do [[ -n $l ]] && libs+=("-l$l"); done <"${src%.zig}.libs"
        fi
        if run_logged "$label" zig build-exe -O ReleaseFast -mcpu=native "${libs[@]}" \
            --cache-dir "$BIN/.zig-cache" --global-cache-dir "$BIN/.zig-cache" \
            -femit-bin="$BIN/$label" "$src"; then
            rm -f "$BIN/$label.o"
            write_run "$label" "$BIN/$label"; ok "$label" "ReleaseFast, mcpu native"
        fi
    done
}

# ---------------------------------------------------------------------------- Nim
build_nim() {
    local src label flags
    for src in "$ALGO_DIR"/reference-nim/*.nim; do
        [[ -f $src ]] || continue
        have nim || { skip nim "nim not found"; return; }
        label=$(label_for nim "$src" nim)
        flags=()
        if [[ -f ${src%.nim}.nimflags ]]; then
            while read -r f; do [[ -n $f ]] && flags+=("$f"); done <"${src%.nim}.nimflags"
        fi
        if run_logged "$label" nim c --hints:off --threads:on -d:danger --opt:speed \
            --passC:-march=native --passC:-ffp-contract=off --passC:-flto --passL:-flto \
            "${flags[@]}" --nimcache:"$BIN/.nim-$label" -o:"$BIN/$label" "$src"; then
            write_run "$label" "$BIN/$label"; ok "$label" "danger, march native, lto"
        fi
    done
}

# ---------------------------------------------------------------------------- C#
build_csharp() {
    local src label proj tfm refs
    for src in "$ALGO_DIR"/reference-csharp/*.cs; do
        [[ -f $src ]] || continue
        have dotnet && dotnet --list-sdks 2>/dev/null | grep -q . || { skip csharp "no .NET SDK (runtime only)"; return; }
        label=$(label_for csharp "$src" csharp)
        proj="$BIN/.cs-$label"
        tfm="net$(dotnet --list-sdks | tail -n1 | cut -d. -f1)"; tfm="$tfm.0"
        refs=
        if [[ -f ${src%.cs}.packages ]]; then
            while read -r p v; do
                [[ -n $p ]] && refs+="    <PackageReference Include=\"$p\" Version=\"$v\" />"$'\n'
            done <"${src%.cs}.packages"
        fi
        rm -rf "$proj"; mkdir -p "$proj"
        cp "$src" "$proj/Program.cs"
        cat >"$proj/bench.csproj" <<EOF
<Project Sdk="Microsoft.NET.Sdk">
  <PropertyGroup>
    <OutputType>Exe</OutputType>
    <TargetFramework>$tfm</TargetFramework>
    <AssemblyName>$label</AssemblyName>
    <ImplicitUsings>enable</ImplicitUsings>
    <Nullable>disable</Nullable>
    <AllowUnsafeBlocks>true</AllowUnsafeBlocks>
    <Optimize>true</Optimize>
    <TieredPGO>true</TieredPGO>
    <InvariantGlobalization>true</InvariantGlobalization>
    <ConcurrentGarbageCollection>false</ConcurrentGarbageCollection>
    <TreatWarningsAsErrors>false</TreatWarningsAsErrors>
    <NoWarn>\$(NoWarn);CS8981;SYSLIB5003</NoWarn>
  </PropertyGroup>
  <ItemGroup>
$refs  </ItemGroup>
</Project>
EOF
        if run_logged "$label" dotnet build "$proj/bench.csproj" -c Release -o "$proj/out" --nologo -v q; then
            write_run "$label" "$proj/out/$label"; ok "$label" "Release, TieredPGO"
        fi
    done
}

# ---------------------------------------------------------------------------- Java
build_java() {
    local src label cls out cp
    for src in "$ALGO_DIR"/reference-java/*.java; do
        [[ -f $src ]] || continue
        have javac || { skip java "javac not found"; return; }
        label=$(label_for java "$src" java)
        [[ $label == java-ZstdBench ]] && label=java
        cls=$(grep -m1 -oE '^\s*(public\s+)?(final\s+)?class\s+\w+' "$src" | awk '{print $NF}')
        out="$BIN/.java-$label"
        rm -rf "$out"; mkdir -p "$out/classes" "$out/lib"
        cp "$src" "$out/$cls.java"
        if [[ -f ${src%.java}.maven ]]; then
            while read -r art; do
                [[ -n $art ]] || continue
                run_logged "$label" mvn -q dependency:copy -Dartifact="$art" -DoutputDirectory="$out/lib" || continue 2
            done <"${src%.java}.maven"
        fi
        cp="$out/classes"
        for j in "$out"/lib/*.jar; do [[ -f $j ]] && cp+=":$j"; done
        if run_logged "$label" javac -nowarn -cp "$cp" -d "$out/classes" "$out/$cls.java"; then
            write_run "$label" "java $JAVA_OPTS --sun-misc-unsafe-memory-access=allow -cp $cp $cls"
            ok "$label" "JIT (C2)"
        fi
    done
}

# ---------------------------------------------------------------------------- Python
build_python() {
    local src label
    for src in "$ALGO_DIR"/reference-python/*.py; do
        [[ -f $src ]] || continue
        label=$(label_for python "$src" python)
        [[ $label == python-zstd_bench ]] && label=python
        # Python 3.14 starts multiprocessing workers with forkserver on Linux; these programs
        # (Benchmarks Game) expect fork, the default until 3.13: their shared locks break otherwise.
        cat >"$BIN/.python-fork.py" <<'EOF'
import multiprocessing, runpy, sys
multiprocessing.set_start_method("fork")
sys.argv = sys.argv[1:]
runpy.run_path(sys.argv[0], run_name="__main__")
EOF
        write_run "$label" "python3 -I $BIN/.python-fork.py $src"; ok "$label" "interpreted, multiprocessing fork"
    done
}

cmd_build() {
    local a
    for a in "$@"; do
        ALGO=$a ALGO_DIR="$ROOT/$a" BIN="$ROOT/$a/bin"
        [[ -d $ALGO_DIR ]] || { log "${RED}unknown algorithm: $a${RST}"; FAILED+=("$a"); continue; }
        mkdir -p "$BIN"
        rm -f "$BIN"/*.run
        log "== $a"
        build_tenor; build_c; build_rust; build_go; build_zig; build_nim; build_csharp; build_java; build_python
    done
    if ((${#FAILED[@]})); then
        log ""; log "${RED}Failed: ${FAILED[*]}${RST}"
        return 1
    fi
}

# ---------------------------------------------------------------------------- run
runs_of() { # prints "label<TAB>command" for every built implementation, filtered by FILTER
    local f label
    for f in "$BIN"/*.run; do
        [[ -f $f ]] || continue
        label=${f##*/}; label=${label%.run}
        [[ -z $FILTER || $label =~ $FILTER ]] || continue
        # The language of a label is its first word: tenor-threads -> tenor, c-3 -> c.
        [[ -z $LANGS || " $LANGS " == *" ${label%%-*} "* ]] || continue
        printf '%s\t%s\n' "$label" "$(<"$f")"
    done | sort -t$'\t' -k1,1V
}

# ---------------------------------------------------------------------------- BENCH_CPU
# Logical CPUs to pin N threads to: one per physical core (lowest SMT sibling), skipping core 0
# when there are more cores than N; SMT siblings are added when N exceeds the cores.
pin_cpus() { # n
    local n=$1 allowed
    allowed=$(awk '/^Cpus_allowed_list:/ {print $2}' /proc/self/status) || return 1
    lscpu -p=CPU,CORE 2>/dev/null | grep -v '^#' | sort -t, -k2,2n -k1,1n | awk -F, -v n="$n" -v allowed="$allowed" '
        BEGIN {
            count = split(allowed, ranges, ",")
            for (i = 1; i <= count; i++) {
                parts = split(ranges[i], ends, "-")
                for (cpu = ends[1]+0; cpu <= ends[parts]+0; cpu++) usable[cpu] = 1
            }
        }
        !($1 in usable) { next }
        { if (!($2 in first)) { first[$2] = $1; cores[++nc] = $2 } else { extra[++ne] = $1 } }
        END {
            start = (nc > n) ? 2 : 1; k = 0
            for (i = start; i <= nc && k < n; i++) { out = out (k ? "," : "") first[cores[i]]; k++ }
            for (i = 1; i <= ne && k < n; i++) { out = out "," extra[i]; k++ }
            if (k != n) exit 1
            print out
        }'
}

# Sets RUN_PREFIX (taskset) and the runtime variables for BENCH_CPU; no-op when it is unset.
setup_cpu() {
    RUN_PREFIX=()
    [[ -z $BENCH_CPU ]] && return
    [[ $BENCH_CPU =~ ^[1-9][0-9]*$ ]] || { log "BENCH_CPU must be a positive number: $BENCH_CPU"; exit 2; }
    export BENCH_CPU OMP_NUM_THREADS=$BENCH_CPU RAYON_NUM_THREADS=$BENCH_CPU GOMAXPROCS=$BENCH_CPU \
        TOKIO_WORKER_THREADS=$BENCH_CPU DOTNET_PROCESSOR_COUNT=$BENCH_CPU \
        JAVA_TOOL_OPTIONS="${JAVA_TOOL_OPTIONS:+$JAVA_TOOL_OPTIONS }-XX:ActiveProcessorCount=$BENCH_CPU"
    if [[ $BENCH_PIN != 0 ]] && have taskset; then
        local cpus; cpus=$(pin_cpus "$BENCH_CPU") || { log "cannot pin $BENCH_CPU CPUs within the allowed affinity mask"; exit 2; }
        RUN_PREFIX=(taskset -c "$cpus")
        CPU_DESC=", BENCH_CPU=$BENCH_CPU on CPUs $cpus"
    else
        CPU_DESC=", BENCH_CPU=$BENCH_CPU, not pinned"
    fi
}

setup_algo() {
    ALGO=${1:?algorithm missing (make bench ALGO=fasta)}
    ALGO_DIR="$ROOT/$ALGO" BIN="$ROOT/$ALGO/bin"
    [[ -d $ALGO_DIR ]] || { log "unknown algorithm: $ALGO"; exit 2; }
    compgen -G "$BIN/*.run" >/dev/null || { log "nothing built for $ALGO: run make build ALGO=$ALGO"; exit 2; }
    INPUT=; [[ -f $ALGO_DIR/input.txt ]] && INPUT=$ALGO_DIR/input.txt
    DEFAULT_ARGS=; [[ -f $ALGO_DIR/args.txt ]] && DEFAULT_ARGS=$(tr -d '\r' <"$ALGO_DIR/args.txt")
    CPU_DESC=
    setup_cpu
}

cmd_check() {
    setup_algo "$1"
    local expected=$ALGO_DIR/expected.txt label cmd out rc bad=0 checked=0
    [[ -f $expected ]] || expected=$ALGO_DIR/expected.bin
    if (( $# == 3 )); then
        expected=$3
        [[ -f $expected && -r $expected ]] || { log "missing output oracle: $expected"; return 2; }
        use_size "$2"
        DEFAULT_ARGS=$RUN_ARGS INPUT=$RUN_INPUT
        log "checking benchmark workload: $SIZE_DESC (stdin: $INPUT)"
    fi
    out=$(mktemp)
    log "== check $ALGO (args: ${DEFAULT_ARGS:-none}${INPUT:+, stdin: $INPUT}$CPU_DESC)"
    while IFS=$'\t' read -r label cmd; do
        checked=1
        # shellcheck disable=SC2086
        "${RUN_PREFIX[@]}" timeout 120 $cmd $DEFAULT_ARGS <"${INPUT:-/dev/null}" >"$out" 2>/dev/null
        rc=$?
        if ((rc != 0)); then
            fail "$label" "exit code $rc"; bad=1
        elif cmp -s "$out" "$expected"; then
            ok "$label"
        else
            fail "$label" "output differs from ${expected##*/}"; bad=1
        fi
    done < <(runs_of)
    rm -f "$out"
    if (( ! checked )); then log "no matching program checked"; return 2; fi
    return $bad
}

# ---------------------------------------------------------------------------- sizes
SIZES_FILE="$ROOT/bench-sizes.txt"
MAX_TIME=${MAX_TIME:-5}   # seconds: implementations slower than this on a table's size are left out
TABLE=${TABLE:-}          # multi or single: only that table

# Ladder of sizes tried by calibrate, smallest first (stdin algorithms: N of the fasta input).
declare -A LADDER=(
    [binarytrees]="14 15 16 17 18 19 20 21"     [fannkuchredux]="9 10 11 12"
    [fasta]="250000 1000000 2500000 5000000 10000000 25000000 50000000 100000000"
    [jsonparse]="1000 2500 5000 10000 25000 50000 100000"
    [jsonserialize]="1000 2500 5000 10000 25000 50000 100000"
    [knucleotide]="250000 1000000 2500000 5000000 10000000"
    [mandelbrot]="1000 2000 4000 8000 16000"
    [nbody]="100000 250000 500000 1000000 2500000 5000000 10000000"
    [pidigits]="500 1000 2000 3000 5000 10000"
    [regexredux]="250000 1000000 2500000 5000000"
    [revcomp]="1000000 2500000 5000000 10000000 25000000"
    [spectralnorm]="500 1000 2000 3000 5500"
    [threadring]="1000000 5000000 10000000 50000000"
    [virtualthreads]="10000 30000 100000 300000 1000000"
    [zstd]="1|1 2|1 4|1 8|1"
)

# Sets SIZE_MULTI, SIZE_SINGLE and SINGLE_LIST from the line of ALGO in bench-sizes.txt.
read_sizes() {
    local line
    line=$(grep -E "^${ALGO}[[:space:]]*\|" "$SIZES_FILE" 2>/dev/null | head -n1)
    [[ -n $line ]] || { log "no line for $ALGO in ${SIZES_FILE#"$ROOT"/}"; exit 2; }
    IFS='|' read -r _ SIZE_MULTI SIZE_SINGLE SINGLE_LIST <<<"$line"
    SIZE_MULTI=$(echo $SIZE_MULTI) SIZE_SINGLE=$(echo $SIZE_SINGLE) SINGLE_LIST=$(echo $SINGLE_LIST)
}

is_single() { [[ $1 == *-single || " $SINGLE_LIST " == *" $1 "* ]]; }

# Prints the runs of one table: all (one table), multi or single.
runs_of_table() {
    local label cmd
    while IFS=$'\t' read -r label cmd; do
        case $1 in
            all) ;;
            single) is_single "$label" || continue ;;
            multi) is_single "$label" && continue ;;
        esac
        printf '%s\t%s\n' "$label" "$cmd"
    done < <(runs_of)
}

# Writes (once) the output of fasta N into ALGO/bin/input-N.txt, with a built fasta program.
fasta_input() {
    local n=$1 file="$BIN/input-$1.txt" gen f
    if [[ ! -s $file ]]; then
        for f in "$ROOT"/fasta/bin/{c-3,rust-7,tenor}.run "$ROOT"/fasta/bin/*.run; do
            [[ -f $f ]] && { gen=$(<"$f"); break; }
        done
        [[ -n ${gen:-} ]] || { log "fasta is not built: make build ALGO=fasta"; exit 2; }
        log "${DIM}generating ${file#"$ROOT"/} (fasta $n)${RST}"
        # shellcheck disable=SC2086
        $gen "$n" >"$file.tmp" && mv "$file.tmp" "$file" || { rm -f "$file.tmp"; exit 2; }
    fi
    printf '%s' "$file"
}

# Sets RUN_ARGS, RUN_INPUT and SIZE_DESC for a size of ALGO.
use_size() {
    local size=$1
    [[ $size == none ]] && size=
    if [[ -f $ALGO_DIR/input.txt ]]; then
        RUN_INPUT=$(fasta_input "$size") || exit 2
        RUN_ARGS= SIZE_DESC="stdin: fasta $size"
    else
        RUN_INPUT=/dev/null RUN_ARGS=${size//|/ } SIZE_DESC="args: ${size:-none}"
    fi
}

# Wall time of one run in ms, or "" when it fails or exceeds MAX_TIME.
time_run() { # command...
    local t0 t1
    t0=$(date +%s%N)
    # shellcheck disable=SC2086
    "${RUN_PREFIX[@]}" timeout "$MAX_TIME" "$@" $RUN_ARGS <"$RUN_INPUT" >/dev/null 2>&1 || return 1
    t1=$(date +%s%N)
    echo $(( (t1 - t0) / 1000000 ))
}

# ---------------------------------------------------------------------------- bench
bench_table() ( # table size
    local table=$1 size=$2 label cmd ms hf=() slow=()
    use_size "$size"
    log ""
    log "== bench $ALGO, $table ($SIZE_DESC$CPU_DESC)"
    # Stage exports: Hyperfine may write a partial file before exiting nonzero.
    local tmp
    tmp=$(mktemp -d "$BIN/.results.XXXXXX") || return 1
    trap 'rm -rf "$tmp"' EXIT
    if [[ -n ${BENCH_EXPECTED:-} && ! -f $BENCH_EXPECTED ]]; then
        log "missing output oracle: $BENCH_EXPECTED"; return 2
    fi
    # One trial run each: leaves out what fails or exceeds MAX_TIME (hyperfine has no timeout).
    while IFS=$'\t' read -r label cmd; do
        # shellcheck disable=SC2086
        if ms=$(time_run $cmd); then
            if [[ -n ${BENCH_EXPECTED:-} ]]; then
                # Outside Hyperfine: compare the complete output using the same input and arguments.
                # shellcheck disable=SC2086
                "${RUN_PREFIX[@]}" timeout 120 $cmd $RUN_ARGS <"$RUN_INPUT" >"$tmp/stdout" &&
                    cmp -s "$tmp/stdout" "$BENCH_EXPECTED" || { log "$label: output validation failed ($SIZE_DESC)"; return 1; }
            fi
            hf+=(-n "$label" "$cmd${RUN_ARGS:+ $RUN_ARGS}")
        else
            slow+=("$label")
        fi
    done < <(runs_of_table "$table")
    ((${#slow[@]})) && log "${YEL}left out (failed or slower than ${MAX_TIME}s): ${slow[*]}${RST}"
    ((${#hf[@]})) || { log "no eligible program measured for $table"; return 2; }
    # Record the checked bytes (not the oracle path, which may be private).
    : >"$tmp/run.stdout-sha256" || return 1
    if [[ -n ${BENCH_EXPECTED:-} ]]; then
        sha256sum <"$tmp/stdout" | cut -d' ' -f1 >"$tmp/run.stdout-sha256" || return 1
        rm -f "$tmp/stdout" || return 1
    fi
    local res="$BIN/results-$table${BENCH_CPU:+-cpu$BENCH_CPU}"
    [[ $table == all ]] && res="$BIN/results${BENCH_CPU:+-cpu$BENCH_CPU}"
    # shellcheck disable=SC2086
    "${RUN_PREFIX[@]}" hyperfine -N --warmup 1 --input "$RUN_INPUT" \
        --export-markdown "$tmp/run.md" --export-json "$tmp/run.json" \
        $HYPERFINE_OPTS "${hf[@]}"
    local rc=$?
    ((rc == 0)) || return "$rc"
    printf '%s\n' "$SIZE_DESC" >"$tmp/run.size" || return 1
    printf '%s\n' "${slow[@]}" >"$tmp/run.slow" || return 1
    # The runtime environment of the run: variables set for the programs, and the CPUs they are pinned to.
    {
        local v
        for v in BENCH_CPU OMP_NUM_THREADS RAYON_NUM_THREADS TOKIO_WORKER_THREADS GOMAXPROCS \
            DOTNET_PROCESSOR_COUNT JAVA_TOOL_OPTIONS TENOR_VT_STACK_RESERVE; do
            [[ -n ${!v-} ]] && printf '%s=%s\n' "$v" "${!v}"
        done
        if ((${#RUN_PREFIX[@]})); then printf 'PIN=%s\n' "${RUN_PREFIX[*]}"; fi
    } >"$tmp/run.env" || return 1
    : >"$tmp/run.model" || return 1
    if [[ -r /proc/cpuinfo ]]; then
        LC_ALL=C awk -F ': *' '/^model name[[:space:]]*:/ { print $2; exit }' /proc/cpuinfo >"$tmp/run.model" || return 1
    fi
    local ext
    for ext in md env size slow model stdout-sha256 json; do mv "$tmp/run.$ext" "$res.$ext" || return 1; done
    log "${DIM}results: ${res#"$ROOT"/}.md${RST}"
)

cmd_bench() {
    setup_algo "$1"; shift
    read_sizes
    local measured=0 multi=${*:-$SIZE_MULTI} single=${ARGS_SINGLE:-$SIZE_SINGLE}
    if [[ $SINGLE_LIST == all ]]; then
        bench_table all "$multi"
        return
    fi
    if [[ $TABLE != single && $multi != - ]] && [[ -n $(runs_of_table multi) ]]; then
        bench_table multi "$multi" || return $?
        measured=1
    fi
    if [[ $TABLE != multi && $single != - ]] && [[ -n $(runs_of_table single) ]]; then
        bench_table single "$single" || return $?
        measured=1
    fi
    ((measured)) || { log "no matching program measured for $ALGO"; return 2; }
}

# ---------------------------------------------------------------------------- calibrate
# Smallest size of the ladder on which the fastest implementation of a table runs >= 60 ms.
calibrate_table() { # table
    local size label cmd ms best last_valid= runs=() i
    declare -A out=()
    mapfile -t runs < <(runs_of_table "$1")
    ((${#runs[@]})) || { echo -; return; }
    for size in ${LADDER[$ALGO]}; do
        use_size "$size"
        best=
        for i in "${!runs[@]}"; do
            [[ -n ${out[$i]:-} ]] && continue
            IFS=$'\t' read -r label cmd <<<"${runs[$i]}"
            # shellcheck disable=SC2086
            ms=$(time_run $cmd) || { out[$i]=1; continue; }   # too slow: not tried on larger sizes
            if ((ms < 1000)); then   # best of three for short runs
                local m2 m3
                m2=$(time_run $cmd) && ((m2 < ms)) && ms=$m2
                m3=$(time_run $cmd) && ((m3 < ms)) && ms=$m3
            fi
            [[ -z $best ]] || ((ms < best)) && best=$ms
        done
        log "  $1 $size: fastest ${best:-?} ms"
        [[ -n $best ]] || continue
        last_valid=$size
        ((best >= 60)) && { echo "$size"; return; }
    done
    if [[ -z $last_valid ]]; then
        log "no eligible program at any calibration size for $ALGO/$1"
        return 2
    fi
    echo "$last_valid"
}

cmd_calibrate() {
    local a multi single
    # The sizes are for the whole machine, whatever BENCH_CPU (the default of the Makefile included).
    unset BENCH_CPU
    BENCH_CPU=
    for a in "$@"; do
        setup_algo "$a"
        read_sizes
        [[ -n ${LADDER[$ALGO]:-} ]] || { log "== $ALGO: no ladder (no argument), kept"; continue; }
        log "== calibrate $ALGO"
        if [[ $SINGLE_LIST == all ]]; then
            multi=$(calibrate_table all) || return $?
            single=-
        else
            multi=$(calibrate_table multi) || return $?
            single=$(calibrate_table single) || return $?
        fi
        multi=${multi//|/ } single=${single//|/ }
        log "   -> multi: $multi, single: $single"
        awk -v a="$ALGO" -v m="$multi" -v s="$single" -v l="$SINGLE_LIST" -F'|' '
            $1 ~ "^" a "[ \t]*$" { printf "%-14s | %-8s | %-7s | %s\n", a, m, s, l; next } { print }' \
            "$SIZES_FILE" >"$SIZES_FILE.tmp" && mv "$SIZES_FILE.tmp" "$SIZES_FILE"
    done
}

case ${1:-} in
    list)  list_algos ;;
    build) shift; (($#)) || set -- $(list_algos); cmd_build "$@" ;;
    check) shift; (( $# == 1 )) || { log "usage: bench.sh check ALGO"; exit 2; }; cmd_check "$@" ;;
    check-size) shift; (( $# == 3 )) || { log "usage: bench.sh check-size ALGO SIZE EXPECTED"; exit 2; }; cmd_check "$@" ;;
    bench) shift; cmd_bench "$@" ;;
    calibrate) shift; (($#)) || set -- $(list_algos); cmd_calibrate "$@" ;;
    *) sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
