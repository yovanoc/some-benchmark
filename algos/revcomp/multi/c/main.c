/* reverse-complement, multi table (SPEC.md, annex A.12): the single program's algorithm (the whole
 * input read into one buffer by a fread loop, each sequence compacted in place after its header
 * line, one COMP lookup per nucleotide read from the end, each sequence written in one fwrite), with
 * the output of each sequence filled by T threads (BENCH_CPU, pthread_create then pthread_join for
 * each sequence), thread t taking the contiguous output lines L*t/T to L*(t+1)/T. Reading,
 * splitting into lines and writing stay on the main thread. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define LINE 60

static unsigned char comp[256];
static size_t nt; /* T */

/* Output lines first..last-1 of the reverse complement of seq. */
static void fill(const unsigned char *seq, size_t len, unsigned char *out, size_t first, size_t last) {
    for (size_t l = first; l < last; l++) {
        size_t end = LINE * (l + 1) < len ? LINE * (l + 1) : len;
        for (size_t i = LINE * l; i < end; i++) out[i + l] = comp[seq[len - 1 - i]];
        out[end + l] = '\n';
    }
}

typedef struct { const unsigned char *seq; size_t len; unsigned char *out; size_t first, last; } Job;

static void *run(void *arg) {
    Job *job = arg;
    fill(job->seq, job->len, job->out, job->first, job->last);
    return NULL;
}

/* BENCH_CPU when it holds a positive integer, else the number of logical processors. */
static size_t threads(void) {
    const char *e = getenv("BENCH_CPU");
    char *rest = "";
    long t = e ? strtol(e, &rest, 10) : 0;
    if (t <= 0 || *rest) t = sysconf(_SC_NPROCESSORS_ONLN);
    return t > 0 ? (size_t)t : 1;
}

static void flush(const unsigned char *seq, size_t len) {
    size_t lines = (len + LINE - 1) / LINE;
    unsigned char *out = malloc(len + lines);
    pthread_t th[nt];
    Job jobs[nt];
    for (size_t t = 0; t < nt; t++) {
        jobs[t] = (Job){seq, len, out, lines * t / nt, lines * (t + 1) / nt};
        if (pthread_create(&th[t], NULL, run, &jobs[t]) != 0) {
            fputs("pthread_create failed\n", stderr);
            exit(1);
        }
    }
    for (size_t t = 0; t < nt; t++) pthread_join(th[t], NULL);
    fwrite(out, 1, len + lines, stdout);
    free(out);
}

int main(void) {
    nt = threads();
    const char *from = "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy", *to = "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR";
    for (int i = 0; i < 256; i++) comp[i] = (unsigned char)i;
    for (int i = 0; from[i]; i++) comp[(unsigned char)from[i]] = (unsigned char)to[i];
    size_t size = 0, cap = 1 << 16;
    unsigned char *in = malloc(cap);
    for (size_t n; (n = fread(in + size, 1, cap - size, stdin)) > 0;) {
        size += n;
        if (size == cap) in = realloc(in, cap *= 2);
    }
    /* The sequence being read, compacted in in[start..end); started once a header line is seen. */
    size_t start = 0, end = 0;
    int started = 0;
    for (size_t pos = 0; pos < size;) {
        unsigned char *nl = memchr(in + pos, '\n', size - pos);
        size_t eol = nl ? (size_t)(nl - in) : size, next = nl ? eol + 1 : size;
        if (in[pos] == '>') {
            if (started) flush(in + start, end - start);
            fwrite(in + pos, 1, next - pos, stdout);
            started = 1;
            start = end = next;
        } else if (started) {
            memmove(in + end, in + pos, eol - pos);
            end += eol - pos;
        }
        pos = next;
    }
    if (started) flush(in + start, end - start);
    return fflush(stdout) != 0 || ferror(stdout);
}
