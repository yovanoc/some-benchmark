# Benchmarks of the examples against their reference implementations.
#
#   make build                      compile every implementation of every algorithm (ALGO=x: one only);
#                                   only those out of date (sources, toolchain or build rules changed)
#   make -j8 build                  same, several algorithms at a time
#   make check ALGO=fasta           compare each output with expected.txt
#   make versions                   versions of the compilers, runtimes and libraries in use
#   make toolchains                 newer versions at the official source of each toolchain
#                                   (toolchains/, a Go program)
#   make toolchains-update [ALL=1]  download them (checksum checked), pin them in toolchains.json
#                                   and build the nix-shell environment (ALL=1: every toolchain)
#   make verify [ALGO=fasta]        run each program once on every benchmark size and compare its
#                                   output with ALGO/expected-sha256.txt (bench does it too)
#   make bench ALGO=fasta           measure all implementations (SPEC §9.1: 6 rounds in random order), in up to five tables: the
#                                   programs of ALGO/multi/, those of ALGO/single/ on a smaller
#                                   size, those of ALGO/opt/, then ALGO/eco-multi/ on the multi
#                                   size and ALGO/eco-single/ on the single one (sizes in
#                                   bench-sizes.txt); implementations slower than MAX_TIME (30 x the reference)
#                                   are left out; the previous results of ALGO (of TABLE only, if
#                                   given) are erased first, results go to results/ALGO/ (committed)
#   make bench-all ALGO=fasta       make bench, then make foreign (share of libraries of other
#                                   languages, perf) on the same algorithm and tables (TABLE)
#   make bench-all                  the whole run: build in parallel (JOBS, default: all
#                                   processors), quick check of every algorithm (args.txt), bench-all
#                                   of every algorithm one after the other (progress [i/N]), then
#                                   report; results/ is erased before the measurements (but the
#                                   profiles foreign.json, foreign-fp.json), only what changed is
#                                   built and profiled again
#   make bench-all FORCE=1          same, everything built and profiled again
#   make bench-all SMOKE=1          the fastest bench: one round, each program run once, without
#                                   warmup; same results and report.html, a trend of the
#                                   speeds and a check of the report, not a precise measurement
#   make bench-native ALGO=fasta    same, compiled languages only: $(NATIVE_LANGS)
#   make bench ALGO=fasta LANGS='tenor rust' ARGS=10000000 ARGS_SINGLE=1000000 TABLE=multi
#                                   ARGS: size of the multi-thread and eco-multi tables (knucleotide/
#                                   regexredux/revcomp: size of the fasta input), ARGS_SINGLE: of the
#                                   single and eco-single ones
#   make bench ALGO=fasta BENCH_CPU=4   multi, opt and eco-multi programs on 4 threads, pinned to 4 physical cores
#                                   (default 3; single, eco-single and threadring: 1, SPEC §7; BENCH_CPU= for no limit)
#                                   (BENCH_PIN=0: no pinning); results in results/ALGO/results-multi-cpu4.md
#   make duel ALGO=fasta HELD=rust CANDIDATE=rust-2
#                                   decide whether a candidate replaces the program in place (SPEC §10,
#                                   point 2): both alone, on rounds of their own; faster by 3 % with a
#                                   95 % interval under 1 to win; then make bench measures the table again
#   make calibrate [ALGO=fasta]     recompute the sizes of bench-sizes.txt on this machine (the optimized table takes the size of the multi-thread one, or of the single-thread one without a multi table; the eco tables reuse the multi and single sizes)
#   make check-size ALGO=fasta SIZE=25000000 EXPECTED=out.txt
#                                   compare each output on SIZE with the file EXPECTED
#   make clean                      remove the algos/*/bin/ directories and bench/bin/ (not results/)
#
# Options: LANGS (languages: tenor c rust zig nim go java csharp), FILTER (regex on
# labels, e.g. '^(tenor|rust-7)$'), BENCH_RUNS (rounds, at least 6), BENCH_SEED (seed of the random order), JAVA_OPTS, TABLE
# (multi, single, opt, eco-multi or eco-single), ARGS_SINGLE, ARGS_OPT (size of the optimized table), MAX_TIME (seconds), CALIBRATE_MS (calibrate target, default 1000),

SHELL := $(shell command -v bash)
# The algorithms: the directories of algos/ with a single/, multi/, opt/, eco-single/ or eco-multi/ table.
ALGOS := $(sort $(foreach d,$(wildcard $(addprefix algos/*/,single multi opt eco-single eco-multi)),$(notdir $(patsubst %/,%,$(dir $(d))))))
# The program that builds, checks and measures (bench/), compiled once.
BENCH := bench/bin/bench
ALGO  ?=
ARGS  ?=
# Threads of every program, pinned to as many physical cores; BENCH_CPU= on the command line: no limit.
BENCH_CPU ?= 3
NATIVE_LANGS := tenor c rust zig nim
# Parallel compilations of `make bench-all` without ALGO (compiling measures nothing).
JOBS ?= $(shell nproc)
export SMOKE FORCE LANGS FILTER BENCH_RUNS BENCH_SEED JAVA_OPTS BENCH_CPU BENCH_PIN TABLE ARGS_SINGLE ARGS_OPT MAX_TIME CALIBRATE_MS TENOR_VT_STACK_RESERVE

.PHONY: build check check-size verify versions toolchains toolchains-update bench bench-all bench-native calibrate foreign duel report libs test test-bench test-report test-toolchains clean list $(addprefix build-,$(ALGOS))

ifeq ($(ALGO),)
build: $(addprefix build-,$(ALGOS))
else
build: build-$(ALGO)
endif

$(BENCH): $(shell find bench -name '*.go') bench/go.mod
	go -C bench build -o bin/bench .

$(addprefix build-,$(ALGOS)): $(BENCH)
	@$(BENCH) build $(@:build-%=%)

check: $(BENCH)
	@test -n "$(ALGO)" || { echo "usage: make check ALGO=<algo>   (algos: $(ALGOS))" >&2; exit 2; }
	@$(BENCH) check $(ALGO)

check-size: $(BENCH)
	@test -n "$(ALGO)" -a -n "$(SIZE)" -a -n "$(EXPECTED)" || { echo "usage: make check-size ALGO=<algo> SIZE=<size> EXPECTED=<file>" >&2; exit 2; }
	@$(BENCH) check-size $(ALGO) "$(SIZE)" "$(abspath $(EXPECTED))"

versions: $(BENCH)
	@$(BENCH) versions

verify: $(BENCH)
	@$(BENCH) verify $(ALGO)

bench: $(BENCH)
	@test -n "$(ALGO)" || { echo "usage: make bench ALGO=<algo> [ARGS=...]   (algos: $(ALGOS))" >&2; exit 2; }
	@$(BENCH) bench $(ALGO) $(ARGS)

ifeq ($(ALGO),)
# The whole run. Builds in parallel; the checks and the measurements run one at a time, alone.
bench-all: $(BENCH)
	@echo "== build ($(JOBS) jobs) $$(date +%T)"
	@$(MAKE) --no-print-directory -j$(JOBS) build
	@n=$(words $(ALGOS)); i=0; failed=; for a in $(ALGOS); do i=$$((i+1)); \
		echo "== [$$i/$$n] check $$a $$(date +%T)"; $(BENCH) check-quick $$a || failed="$$failed $$a"; done; \
		if [ -n "$$failed" ]; then echo "check failed:$$failed (their programs are left out of the bench)"; fi
	@echo "== results/ erased (but the profiles of make foreign): the run measures every table again"; \
		for d in results/*/; do [ -d "$$d" ] || continue; a=$$(basename "$$d"); \
			case " $(ALGOS) " in *" $$a "*) find "$$d" -mindepth 1 -maxdepth 1 ! -name foreign.json ! -name foreign-fp.json -exec rm -rf {} +;; \
			*) rm -rf "$$d";; esac; done
	@n=$(words $(ALGOS)); i=0; for a in $(ALGOS); do i=$$((i+1)); \
		echo "== [$$i/$$n] bench-all $$a $$(date +%T)"; \
		$(MAKE) --no-print-directory bench-all ALGO=$$a || echo "bench-all $$a failed"; done
	@echo "== report $$(date +%T)"
	@$(MAKE) --no-print-directory report
else
bench-all:
	@$(MAKE) --no-print-directory bench
	@$(MAKE) --no-print-directory foreign
endif

bench-native:
	@$(MAKE) --no-print-directory bench LANGS="$(NATIVE_LANGS)"

calibrate: $(BENCH)
	@$(BENCH) calibrate $(ALGO)

# Share of the CPU time of every program spent in libraries of other languages (perf), for report.
foreign: $(BENCH)
	@$(BENCH) foreign $(ALGO)

# Decide whether a candidate program replaces the one in place (SPEC §10, point 2): make duel
# ALGO=fasta HELD=rust CANDIDATE=rust-2.
duel: $(BENCH)
	@test -n "$(ALGO)" -a -n "$(HELD)" -a -n "$(CANDIDATE)" || { echo "usage: make duel ALGO=<algo> HELD=<label> CANDIDATE=<label>" >&2; exit 2; }
	@$(BENCH) duel $(ALGO) $(HELD) $(CANDIDATE)

# One HTML page of the last bench results of every algorithm (those of the current BENCH_CPU).
report:
	go -C report run . "$(BENCH_CPU)"

# The programs that use a library outside the standard library of their language, and those libraries.
libs:
	@go -C report run . libs

# Tests of the report (Go); the page tests run in a headless Chrome or Chromium (chromedp,
# REPORT_BROWSER=/path/to/chromium to choose it), skipped without one.
test-report:
	go -C report vet ./...
	go -C report test ./...

# Tests of bench/: checks, measurements (rounds, order, padding, checks), calibration and builds on a temporary repository.
test-bench:
	go -C bench vet ./...
	go -C bench test ./...

# The toolchains pinned in toolchains.json, against the latest release at their official source.
toolchains:
	@go -C toolchains build -o bin/toolchains . && toolchains/bin/toolchains check

toolchains-update:
	@go -C toolchains build -o bin/toolchains . && toolchains/bin/toolchains update $(if $(ALL),--all)

# Tests of toolchains/: version comparison and the format of toolchains.json (no network).
test-toolchains:
	go -C toolchains vet ./...
	go -C toolchains test ./...

test: test-bench test-report test-toolchains

list:
	@echo $(ALGOS)

clean:
	rm -rf $(addprefix algos/,$(addsuffix /bin,$(ALGOS))) bench/bin
