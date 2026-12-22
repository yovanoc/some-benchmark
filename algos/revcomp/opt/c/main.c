/* reverse-complement, opt table (SPEC.md §5.4, annex A.12): the single program's algorithm and
 * structure (the whole input read into one buffer by a fread loop, each sequence compacted in place
 * after its header line, one COMP lookup per nucleotide read from the end, each sequence written in
 * one fwrite), with standard threads in a free split (family 1) and processing overlapped with the
 * splitting into lines, which opt allows: once a sequence is complete, a thread fills and writes
 * it, with its header, while the main thread compacts the next one; each such thread is joined
 * before the next starts, so the output keeps the input's order. The output lines of a sequence
 * are split into contiguous runs, one per thread, the calling thread taking the last. At most
 * BENCH_CPU threads: T-1 fill a sequence while the main thread compacts the next, T fill the last
 * one; with one, everything runs in turn on the main thread. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define LINE 60

static unsigned char comp[256];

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

static void spawn(pthread_t *th, void *(*f)(void *), void *arg) {
    if (pthread_create(th, NULL, f, arg) != 0) {
        fputs("pthread_create failed\n", stderr);
        exit(1);
    }
}

/* BENCH_CPU when it holds a positive integer, else the number of logical processors. */
static size_t threads(void) {
    const char *e = getenv("BENCH_CPU");
    char *rest = "";
    long t = e ? strtol(e, &rest, 10) : 0;
    if (t <= 0 || *rest) t = sysconf(_SC_NPROCESSORS_ONLN);
    return t > 0 ? (size_t)t : 1;
}

/* A complete sequence: its header line, then the sequence, filled by nt threads. */
typedef struct { const unsigned char *header; size_t header_len; const unsigned char *seq; size_t len, nt; } Task;

/* Writes the header, then the reverse complement of the sequence filled by task->nt threads, the
 * calling one included. */
static void *flush(void *arg) {
    const Task *task = arg;
    size_t nt = task->nt, lines = (task->len + LINE - 1) / LINE;
    unsigned char *out = malloc(task->len + lines);
    pthread_t th[nt];
    Job jobs[nt];
    for (size_t t = 0; t < nt; t++) {
        jobs[t] = (Job){task->seq, task->len, out, lines * t / nt, lines * (t + 1) / nt};
        if (t + 1 < nt) spawn(&th[t], run, &jobs[t]);
    }
    run(&jobs[nt - 1]);
    for (size_t t = 0; t + 1 < nt; t++) pthread_join(th[t], NULL);
    fwrite(task->header, 1, task->header_len, stdout);
    fwrite(out, 1, task->len + lines, stdout);
    free(out);
    return NULL;
}

int main(void) {
    size_t nt = threads();
    const char *from = "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy", *to = "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR";
    for (int i = 0; i < 256; i++) comp[i] = (unsigned char)i;
    for (int i = 0; from[i]; i++) comp[(unsigned char)from[i]] = (unsigned char)to[i];
    size_t size = 0, cap = 1 << 16;
    unsigned char *in = malloc(cap);
    for (size_t n; (n = fread(in + size, 1, cap - size, stdin)) > 0;) {
        size += n;
        if (size == cap) in = realloc(in, cap *= 2);
    }
    /* The current sequence: its header line in[header..start), compacted in in[start..end);
     * started once a header line is seen. The writer thread, when writing, works on task. */
    size_t header = 0, start = 0, end = 0;
    int started = 0, writing = 0;
    pthread_t writer;
    Task task;
    for (size_t pos = 0; pos < size;) {
        unsigned char *nl = memchr(in + pos, '\n', size - pos);
        size_t eol = nl ? (size_t)(nl - in) : size, next = nl ? eol + 1 : size;
        if (in[pos] == '>') {
            if (started) {
                if (writing) pthread_join(writer, NULL);
                task = (Task){in + header, start - header, in + start, end - start, nt > 1 ? nt - 1 : 1};
                writing = nt > 1;
                if (writing) spawn(&writer, flush, &task);
                else flush(&task);
            }
            started = 1;
            header = pos;
            start = end = next;
        } else if (started) {
            memmove(in + end, in + pos, eol - pos);
            end += eol - pos;
        }
        pos = next;
    }
    if (writing) pthread_join(writer, NULL);
    if (started) flush(&(Task){in + header, start - header, in + start, end - start, nt});
    return fflush(stdout) != 0 || ferror(stdout);
}
