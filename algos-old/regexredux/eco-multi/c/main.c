/* regex-redux, multithreaded, the plain algorithm of the multi-thread table (see
 * multi/README.md): the single-thread algorithm, whose ten tasks (task 0: the five replacements one
 * after the other; tasks 1 to 9: the nine variant counts) are split into BENCH_CPU contiguous runs,
 * one thread per run, created then joined once; reading and cleaning stay on the main thread.
 * Regular expressions of the C library (POSIX regex.h, extended syntax). */
#include <pthread.h>
#include <regex.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef struct { char *data; size_t len, cap; } Buffer;

static void append(Buffer *b, const char *s, size_t n) {
    if (b->len + n + 1 > b->cap) {
        while (b->len + n + 1 > b->cap) b->cap = b->cap ? b->cap * 2 : 1 << 16;
        b->data = realloc(b->data, b->cap);
    }
    memcpy(b->data + b->len, s, n);
    b->len += n;
    b->data[b->len] = 0;
}

static regex_t compile(const char *pattern) {
    regex_t re;
    if (regcomp(&re, pattern, REG_EXTENDED) != 0) {
        fprintf(stderr, "bad pattern %s\n", pattern);
        exit(1);
    }
    return re;
}

/* Number of non-overlapping matches of pattern in s. */
static long count(const char *pattern, const Buffer *s) {
    regex_t re = compile(pattern);
    regmatch_t m;
    long n = 0;
    for (size_t pos = 0; pos < s->len;) {
        m.rm_so = (regoff_t)pos;
        m.rm_eo = (regoff_t)s->len;
        if (regexec(&re, s->data, 1, &m, REG_STARTEND) != 0) break;
        n++;
        pos = m.rm_eo > m.rm_so ? (size_t)m.rm_eo : (size_t)m.rm_eo + 1;
    }
    regfree(&re);
    return n;
}

/* s with every non-overlapping match of pattern replaced by replacement. */
static Buffer replace(const char *pattern, const char *replacement, const Buffer *s) {
    regex_t re = compile(pattern);
    regmatch_t m;
    Buffer out = {0};
    append(&out, "", 0);
    size_t pos = 0, r = strlen(replacement);
    while (pos <= s->len) {
        m.rm_so = (regoff_t)pos;
        m.rm_eo = (regoff_t)s->len;
        if (regexec(&re, s->data, 1, &m, REG_STARTEND) != 0) break;
        append(&out, s->data + pos, (size_t)m.rm_so - pos);
        append(&out, replacement, r);
        if (m.rm_eo == m.rm_so) {
            if ((size_t)m.rm_eo < s->len) append(&out, s->data + m.rm_eo, 1);
            pos = (size_t)m.rm_eo + 1;
        } else {
            pos = (size_t)m.rm_eo;
        }
    }
    if (pos < s->len) append(&out, s->data + pos, s->len - pos);
    regfree(&re);
    return out;
}

static const char *VARIANTS[] = {
    "agggtaaa|tttaccct", "[cgt]gggtaaa|tttaccc[acg]", "a[act]ggtaaa|tttacc[agt]t",
    "ag[act]gtaaa|tttac[agt]ct", "agg[act]taaa|ttta[agt]cct", "aggg[acg]aaa|ttt[cgt]ccct",
    "agggt[cgt]aa|tt[acg]accct", "agggta[cgt]a|t[acg]taccct", "agggtaa[cgt]|[acg]ttaccct"};
static const char *IUB[][2] = {
    {"tHa[Nt]", "<4>"}, {"aND|caN|Ha[DS]|WaS", "<3>"}, {"a[NSt]|BY", "<2>"},
    {"<[^>]*>", "|"}, {"\\|[^|][^|]*\\|", "-"}};

/* Task 0: the five replacements, one after the other; task i (1 to 9): variant i - 1. */
static long task(int i, const Buffer *seq) {
    if (i != 0) return count(VARIANTS[i - 1], seq);
    Buffer s = *seq;
    for (int r = 0; r < 5; r++) {
        Buffer next = replace(IUB[r][0], IUB[r][1], &s);
        if (s.data != seq->data) free(s.data);
        s = next;
    }
    free(s.data);
    return (long)s.len;
}

typedef struct { const Buffer *seq; long *results; int first, last; } Job;

static void *run(void *arg) {
    Job *job = arg;
    for (int i = job->first; i < job->last; i++) job->results[i] = task(i, job->seq);
    return NULL;
}

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

int main(void) {
    Buffer input = {0};
    char chunk[1 << 16];
    for (size_t n; (n = fread(chunk, 1, sizeof chunk, stdin)) > 0;) append(&input, chunk, n);
    if (!input.data) append(&input, "", 0);
    Buffer seq = replace(">[^\n]*\n|\n", "", &input);
    long results[10];
    int nt = threads();
    pthread_t th[nt];
    Job jobs[nt];
    for (int t = 0; t < nt; t++) {
        jobs[t] = (Job){&seq, results, 10 * t / nt, 10 * (t + 1) / nt};
        pthread_create(&th[t], NULL, run, &jobs[t]);
    }
    for (int t = 0; t < nt; t++) pthread_join(th[t], NULL);
    for (int i = 0; i < 9; i++) printf("%s %ld\n", VARIANTS[i], results[i + 1]);
    printf("\n%zu\n%zu\n%ld\n", input.len, seq.len, results[0]);
    return 0;
}
