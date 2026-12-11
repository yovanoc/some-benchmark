#!/usr/bin/env python3
"""make report: gathers the last `make bench` results (bin/results*-cpuN.json, .size, .slow) of
every algorithm into one self-contained HTML page, report.html: one row per benchmark, one column
per language, each cell the best program of that language, ranked in its row. The data of the
report.html of every git tag is embedded too, so that the page can show the earlier versions."""
import collections, io, json, os, pathlib, re, shlex, subprocess, sys, tarfile, tempfile, time

ROOT = pathlib.Path(__file__).resolve().parent
# Version of the report, shown on the page.
VERSION = '1.1'
CPU = sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] else ''
OUT = ROOT / (sys.argv[2] if len(sys.argv) > 2 else 'report.html')
SUFFIX = f'-cpu{CPU}' if CPU else ''
LANGS = [('tenor', 'Tenor'), ('c', 'C'), ('rust', 'Rust'), ('zig', 'Zig'), ('nim', 'Nim'),
         ('go', 'Go'), ('java', 'Java'), ('csharp', 'C#'), ('python', 'Python')]
ORDER = ['fannkuchredux', 'nbody', 'mandelbrot', 'fasta', 'knucleotide', 'revcomp', 'binarytrees',
         'pidigits', 'regexredux', 'virtualthreads', 'threadring', 'jsonparse', 'jsonserialize',
         'bignums', 'spectralnorm', 'zstd']


def read(path, default=''):
    return path.read_text().strip() if path.exists() else default


def table_rows(table):
    rows, newest = [], 0
    for algo in ORDER + sorted(p.name for p in ROOT.iterdir() if p.is_dir() and p.name not in ORDER):
        bins = ROOT / algo / 'bin'
        names = ['results-single'] if table == 'single' else ['results-multi', 'results']
        for name in names:
            f = bins / f'{name}{SUFFIX}.json'
            if not f.exists():
                continue
            try:
                d = json.loads(f.read_text())
            except ValueError:
                continue   # being written by a bench in progress
            newest = max(newest, f.stat().st_mtime)
            progs = []
            for r in d['results']:
                s, runs = r['summary'], r['measurements']
                progs.append({'name': r['name'], 'lang': r['name'].split('-')[0],
                              'wall': s['time_wall_clock']['median'], 'cpu': s['time_cpu']['median'],
                              'mem': s['memory_peak_resident']['median'] / 2**20, 'runs': len(runs),
                              'failed': sum(1 for x in runs if x.get('exit_code', 0) != 0),
                              'build': read(bins / f"{r['name']}.cmd"),
                              'run': read(bins / f"{r['name']}.run").replace(f'{ROOT}/', '')})
            base = bins / f'{name}{SUFFIX}'
            digest = read(base.with_suffix('.stdout-sha256'))
            if digest and not re.fullmatch(r'[0-9a-f]{64}', digest):
                sys.exit(f'{base}: invalid stdout SHA-256')
            slow = read(base.with_suffix('.slow')).split()
            env = dict(l.split('=', 1) for l in read(base.with_suffix('.env')).splitlines() if '=' in l)
            rows.append({'algo': algo, 'size': read(base.with_suffix('.size')), 'programs': progs, 'env': env,
                         'model': read(base.with_suffix('.model')), 'stdoutSha256': digest,
                         'slow': [{'name': n, 'lang': n.split('-')[0]} for n in slow]})
            break
    return rows, newest


def git(*args):
    """Output of a git command run in ROOT, or None outside a repository or on failure."""
    try:
        r = subprocess.run(['git', '-C', str(ROOT), *args], capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.SubprocessError):
        return None
    return r.stdout if r.returncode == 0 else None


# Where bench.sh finds the sources of each language: directory of the algorithm, extension (None:
# one directory per program, a Cargo crate) and the word that precedes the variant in the name.
SOURCES = {'c': ('reference', '.c', 'clang'), 'rust': ('reference-rust', None, 'rust'),
           'go': ('reference-go', '.go', 'go'), 'zig': ('reference-zig', '.zig', 'zig'),
           'nim': ('reference-nim', '.nim', 'nim'), 'csharp': ('reference-csharp', '.cs', 'csharp'),
           'java': ('reference-java', '.java', 'java'), 'python': ('reference-python', '.py', 'python')}


def variant_of(name, algo, word):
    """bench.sh variant_of: fasta-clang-3.c -> 3, fasta_nim_1.nim -> 1, binarytrees.c -> ''."""
    base = name.rsplit('.', 1)[0] if '.' in name else name
    for strip in (algo, word):
        base = base[len(strip):] if base.startswith(strip) else base
        base = base[1:] if base[:1] in ('-', '_') else base
    return base


MAIN = re.compile(r'\bstatic\s+void\s+main\s*\(')


def main_source(directory, files, content_of):
    """The file of a Tenor source directory that holds the program: its only .tenor file, or the
    one that defines main; (directory, True) when there is none."""
    sources = sorted(f for f in files if f.startswith(directory + '/') and f.endswith('.tenor'))
    if len(sources) > 1:
        sources = [f for f in sources if MAIN.search(content_of(f) or '')]
    return (sources[0], False) if len(sources) == 1 else (directory, True)


def source_paths(algo, files, content_of):
    """Label -> (path of its source, True if a directory), from the files of an algorithm (paths
    relative to the examples directory), with the labels bench.sh gives (-single suffix ignored);
    content_of(path) reads a file. A program of several files links to the one that holds it:
    the main .tenor file of a Tenor directory, src/main.rs of a Cargo crate."""
    out = {}
    dirs = {f.split('/')[1] for f in files if f.count('/') >= 2}
    for d in dirs:
        if d == 'src':
            out['tenor'] = main_source(f'{algo}/src', files, content_of)
        elif d.startswith('src-'):
            out['tenor-' + d[4:]] = main_source(f'{algo}/{d}', files, content_of)
    for lang, (sub, ext, word) in SOURCES.items():
        if ext is None:
            crates = {f.split('/')[2] for f in files if f.startswith(f'{algo}/{sub}/') and f.count('/') >= 3}
            for c in crates:
                v = variant_of(c, algo, word)
                crate = f'{algo}/{sub}/{c}'
                out[f'{lang}-{v}' if v else lang] = (f'{crate}/src/main.rs', False) if f'{crate}/src/main.rs' in files else (crate, True)
            continue
        for f in files:
            if f.startswith(f'{algo}/{sub}/') and f.count('/') == 2 and f.endswith(ext):
                v = variant_of(f.rsplit('/', 1)[1], algo, word)
                label = f'{lang}-{v}' if v else lang
                label = {'java-ZstdBench': 'java', 'python-zstd_bench': 'python'}.get(label, label)
                out[label.replace('c-gcc-', 'c-')] = (f, False)
    return out


def attach_sources(data, files_of, content_of):
    """Sets src (path of the source) and srcDir on every program of data; files_of(algo) lists the
    files of an algorithm, content_of(path) reads one."""
    cache = {}
    for rows in data.get('tables', {}).values():
        for r in rows:
            if r['algo'] not in cache:
                cache[r['algo']] = source_paths(r['algo'], files_of(r['algo']), content_of)
            for p in r['programs']:
                hit = cache[r['algo']].get(p['name']) or cache[r['algo']].get(p['name'].removesuffix('-single'))
                if hit:
                    p['src'], p['srcDir'] = hit


def web_source():
    """Web address of the repository (origin remote) and the ref of the working tree."""
    url = (git('remote', 'get-url', 'origin') or '').strip()
    m = re.match(r'^(?:git@([^:]+):|ssh://git@([^/]+)/|https?://(?:[^@/]+@)?([^/]+)/)(.+?)(?:\.git)?/?$', url)
    if not m:
        return None
    host = m.group(1) or m.group(2) or m.group(3)
    ref = (git('rev-parse', '--abbrev-ref', 'HEAD') or '').strip()
    if not ref or ref == 'HEAD':
        ref = (git('rev-parse', 'HEAD') or '').strip()
    return {'web': f'https://{host}/{m.group(4)}', 'gitlab': 'gitlab' in host, 'ref': ref,
            'prefix': (git('rev-parse', '--show-prefix') or '').strip()}


def tagged_reports():
    """The data of report.html at each x.y git tag that has one, most recent tag first."""
    tags = git('tag', '--list', '--sort=-creatordate', '--format=%(refname:short)\t%(creatordate:short)')
    prefix = (git('rev-parse', '--show-prefix') or '').strip()
    out = []
    for line in (tags or '').splitlines():
        tag, _, date = line.partition('\t')
        # Only x.y tags (v optional) are versions of the results; x.y.z tags only change the report.
        if not re.fullmatch(r'v?\d+\.\d+', tag):
            continue
        page = git('show', f'{tag}:{prefix}report.html')
        m = page and re.search(r'<script type="application/json" id="data">(.*?)</script>', page, re.S)
        if not m:
            continue
        try:
            d = json.loads(m.group(1).replace('<\\/', '</'))
        except ValueError:
            continue
        if not isinstance(d, dict) or 'tables' not in d:
            continue
        d.pop('history', None)
        tree = (git('ls-tree', '-r', '--name-only', tag, '--', prefix or '.') or '').splitlines()
        tree = [f[len(prefix):] for f in tree if f.startswith(prefix)]
        attach_sources(d, lambda algo: [f for f in tree if f.startswith(algo + '/')],
                       lambda path: git('show', f'{tag}:{prefix}{path}'))
        if 'langInfo' not in d:
            replay_tag(tag, prefix, d)
        out.append({'tag': tag, 'tagDate': date, 'data': d})
    return out


# Overrides appended to the bench.sh of a tag before its dispatch: each build step records its
# command line (bin/LABEL.cmd, as bench.sh does now) and is not run; REPLAY_CPU=N prints the run
# environment that bench.sh sets up for BENCH_CPU=N.
REPLAY = r"""
write_cmd() { # label command...
    local label=$1; shift
    local text
    if [[ $1 == bash && $2 == -c ]]; then text=$3
    else text=$(printf '%q ' "$@"); text=${text% }; fi
    printf '%s\n' "${text//$ROOT\//}" >"$BIN/$label.cmd"
}
run_logged() { local label=$1; shift; write_cmd "$label" "$@"; return 0; }
go() { [[ ${1:-} == build ]] && write_cmd "$label" env GOAMD64="${GOAMD64:-}" go "$@"; return 0; }
if [[ -n ${REPLAY_CPU:-} ]]; then
    BENCH_CPU=$REPLAY_CPU; setup_cpu
    for v in BENCH_CPU OMP_NUM_THREADS RAYON_NUM_THREADS TOKIO_WORKER_THREADS GOMAXPROCS \
        DOTNET_PROCESSOR_COUNT JAVA_TOOL_OPTIONS TENOR_VT_STACK_RESERVE; do
        [[ -n ${!v:-} ]] && printf '%s=%s\n' "$v" "${!v}"
    done
    ((${#RUN_PREFIX[@]})) && printf 'PIN=%s\n' "${RUN_PREFIX[*]}"
    exit 0
fi
"""


def replay_tag(tag, prefix, d):
    """Gives the data of a tag whose report.html predates langInfo the build commands, run
    commands and run environment of the code at that tag: its bench.sh is run on a copy of the
    tag's files with the build steps recorded instead of run (REPLAY), and the variables of its
    Makefile."""
    archive = subprocess.run(['git', '-C', str(ROOT), '-c', 'core.excludesFile=', 'archive', '--format=tar', tag, '--', prefix or '.'],
                             capture_output=True)
    if archive.returncode != 0:
        return
    with tempfile.TemporaryDirectory(prefix='report-replay-') as tmp:
        with tarfile.open(fileobj=io.BytesIO(archive.stdout)) as t:
            t.extractall(tmp, filter='data')
        root = pathlib.Path(tmp) / prefix
        script = root / 'bench.sh'
        text = script.read_text() if script.exists() else ''
        at = text.rfind('\ncase ${1:-} in')
        if at < 0:
            return
        script.write_text(text[:at] + REPLAY + text[at:])
        # The variables the Makefile of the tag exports with a default value (BENCH_CPU ?= 8...).
        make = read(root / 'Makefile')
        env = {'PATH': os.environ.get('PATH', ''), 'HOME': os.environ.get('HOME', '')}
        exported = set(w for l in make.splitlines() if l.startswith('export ') for w in l.split()[1:])
        for m in re.finditer(r'^(\w+)\s*\?=\s*(\S*)\s*$', make, re.M):
            if m.group(1) in exported and m.group(1) != 'BENCH_CPU':
                env[m.group(1)] = m.group(2)
        run = lambda *a, **kw: subprocess.run(['bash', str(script), *a], cwd=root, capture_output=True,
                                              text=True, timeout=600, env={**env, **kw})
        run('build')
        cpu = d.get('cpu') or ''
        envs = dict(l.split('=', 1) for l in run(REPLAY_CPU=cpu).stdout.splitlines() if '=' in l) if cpu else {}
        for rows in d['tables'].values():
            for r in rows:
                bins = root / r['algo'] / 'bin'
                r.setdefault('env', envs)
                for p in r['programs']:
                    p.setdefault('build', read(bins / f"{p['name']}.cmd"))
                    p.setdefault('run', read(bins / f"{p['name']}.run").replace(f'{root}/', ''))
        rows = [r for t in d['tables'].values() for r in t]
        d['langInfo'] = lang_info(rows)
        for p in (p for r in rows for p in r['programs']):
            p.pop('build', None)


# Variables of the run environment (bench.sh) that each language reads; BENCH_CPU and the pinning
# apply to every language.
RUN_VARS = {'tenor': ['TENOR_VT_STACK_RESERVE'], 'c': ['OMP_NUM_THREADS'],
            'rust': ['RAYON_NUM_THREADS', 'TOKIO_WORKER_THREADS'], 'go': ['GOMAXPROCS'],
            'csharp': ['DOTNET_PROCESSOR_COUNT'], 'java': ['JAVA_TOOL_OPTIONS']}
# Flags whose value is a path (dropped with it from the summaries).
PATH_FLAGS = {'-o', '-d', '-cp', '--manifest-path', '--cache-dir', '--global-cache-dir'}


def options(command):
    """The tool and the options of a command line, without file paths: (tool, [option...])."""
    try:
        words = shlex.split(command)
    except ValueError:
        words = command.split()
    tool, opts = '', []
    for w in words:
        if w == 'env' or w == '.':
            continue
        if '/' in w or w.endswith(('.c', '.zig', '.nim', '.java', '.py', '.cs')):
            if opts and opts[-1] in PATH_FLAGS:
                opts.pop()
            continue
        if not tool and not re.match(r'^[A-Z_][A-Z0-9_]*=', w):
            tool = w
            continue
        opts.append(w)
    return tool, opts


def summary(commands):
    """Common command of a language: the options found in at least half of its commands, in the
    order of the most frequent command, then the others (used by some programs only)."""
    parsed = [options(c) for c in commands if c]
    if not parsed:
        return None
    tool = collections.Counter(t for t, _ in parsed).most_common(1)[0][0]
    count = collections.Counter(o for _, opts in parsed for o in dict.fromkeys(opts))
    common_cmd = collections.Counter(tuple(o) for _, o in parsed).most_common(1)[0][0]
    common = [o for o in common_cmd if count[o] * 2 >= len(parsed)]
    for o in (o for _, opts in parsed for o in opts):
        if count[o] * 2 >= len(parsed) and o not in common:
            common.append(o)
    some = sorted({o for _, opts in parsed for o in opts if count[o] * 2 < len(parsed)})
    return {'tool': tool, 'common': common, 'some': some, 'programs': len(parsed)}


def lang_info(rows):
    """Per language: build summary, typical run command, and the run environment it reads."""
    info = {}
    for lang, _ in LANGS:
        progs = [p for r in rows for p in r['programs'] if p['lang'] == lang]
        if not progs:
            continue
        runs = [' '.join([options(p['run'])[0]] + [o for o in options(p['run'])[1] if o.startswith('-')])
                for p in progs if p['run'] and len(p['run'].split()) > 1]
        env = {}
        for r in rows:
            if any(p['lang'] == lang for p in r['programs']):
                for k in ['BENCH_CPU'] + RUN_VARS.get(lang, []) + ['PIN']:
                    if k in r.get('env', {}):
                        env.setdefault(k, set()).add(r['env'][k])
        info[lang] = {'build': summary([p['build'] for p in progs]),
                      'run': collections.Counter(runs).most_common(1)[0][0].strip() if runs else '',
                      'env': {k: sorted(v) for k, v in env.items()}}
    return info


multi, t1 = table_rows('multi')
single, t2 = table_rows('single')
if not multi and not single:
    sys.exit(f'no results{SUFFIX}.json found: run make bench first')
models = {row['model'] for row in multi + single}
model = models.pop() if len(models) == 1 else 'modèles multiples ou non renseignés'
data = {'version': VERSION, 'cpu': CPU, 'model': model or 'modèle CPU non renseigné',
        'date': time.strftime('%Y-%m-%d', time.localtime(max(t1, t2))),
        'maxTime': 5, 'langs': LANGS, 'tables': {'multi': multi, 'single': single}}
# Notes of report-notes.txt ("algo label: text"), attached to their programs.
notes = {}
for line in read(ROOT / 'report-notes.txt').splitlines():
    m = re.match(r'^\s*([\w-]+)\s+([\w.-]+)\s*:\s*(.+)$', line)
    if m and not line.lstrip().startswith('#'):
        notes[(m.group(1), m.group(2))] = m.group(3).strip()
for r in multi + single:
    for p in r['programs']:
        if (r['algo'], p['name']) in notes:
            p['note'] = notes[(r['algo'], p['name'])]

data['langInfo'] = lang_info(multi + single)
for p in (p for r in multi + single for p in r['programs']):
    p.pop('build', None)   # summarized per language in langInfo; not shown per program
attach_sources(data, lambda algo: [str(f.relative_to(ROOT)) for f in (ROOT / algo).rglob('*')
                                   if f.is_file() and 'bin' not in f.relative_to(ROOT).parts[1:2]
                                   and 'target' not in f.parts],
               lambda path: read(ROOT / path))
data['source'] = web_source()
data['history'] = tagged_reports()
payload = json.dumps(data, separators=(',', ':')).replace('</', '<\\/')
OUT.write_text((ROOT / 'report.template.html').read_text().replace('/*DATA*/null', payload))
print(OUT)
