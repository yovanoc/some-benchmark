/* reverse-complement, multithreaded, the plain algorithm of the multi-thread table (see
 * multi/README.md): the single-thread algorithm, whose complement of each sequence is split into
 * BENCH_CPU contiguous runs of output lines, one thread per run, created then joined for every
 * sequence; reading, gathering and writing stay on the main thread. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define LINE 60

static unsigned char comp[256];

static void fill(const unsigned char *seq, long len, unsigned char *out, long first, long last) {
    for (long l = first; l < last; l++) {
        long end = (l + 1) * LINE < len ? (l + 1) * LINE : len;
        for (long i = l * LINE; i < end; i++) out[i + l] = comp[seq[len - 1 - i]];
        out[end + l] = '\n';
    }
}

typedef struct { const unsigned char *seq; long len; unsigned char *out; long first, last; } Job;

static void *run(void *arg) {
    Job *job = arg;
    fill(job->seq, job->len, job->out, job->first, job->last);
    return NULL;
}

static int threads(void) {
    const char *e = getenv("BENCH_CPU");
    int t = e ? atoi(e) : 0;
    return t > 0 ? t : (int)sysconf(_SC_NPROCESSORS_ONLN);
}

static void flush(const unsigned char *seq, long len) {
    long lines = (len + LINE - 1) / LINE;
    unsigned char *out = malloc(len + lines + 1);
    int nt = threads();
    pthread_t th[nt];
    Job jobs[nt];
    for (int t = 0; t < nt; t++) {
        jobs[t] = (Job){seq, len, out, lines * t / nt, lines * (t + 1) / nt};
        pthread_create(&th[t], NULL, run, &jobs[t]);
    }
    for (int t = 0; t < nt; t++) pthread_join(th[t], NULL);
    fwrite(out, 1, len + lines, stdout);
    free(out);
}

int main(void) {
    const char *from = "ACBDGHKMNSRUTWVYacbdghkmnsrutwvy", *to = "TGVHCDMKNSYAAWBRTGVHCDMKNSYAAWBR";
    for (int i = 0; i < 256; i++) comp[i] = (unsigned char)i;
    for (int i = 0; from[i]; i++) comp[(unsigned char)from[i]] = (unsigned char)to[i];
    size_t size = 0, cap = 1 << 16;
    unsigned char *in = malloc(cap);
    for (size_t n; (n = fread(in + size, 1, cap - size, stdin)) > 0;) {
        size += n;
        if (size == cap) in = realloc(in, cap *= 2);
    }
    unsigned char *seq = malloc(size + 1);
    long len = 0;
    int started = 0;
    for (size_t pos = 0; pos < size;) {
        unsigned char *nl = memchr(in + pos, '\n', size - pos);
        size_t end = nl ? (size_t)(nl - in) : size;
        if (in[pos] == '>') {
            if (started) flush(seq, len);
            started = 1;
            len = 0;
            fwrite(in + pos, 1, end - pos, stdout);
            fputc('\n', stdout);
        } else {
            memcpy(seq + len, in + pos, end - pos);
            len += end - pos;
        }
        pos = end + 1;
    }
    if (started) flush(seq, len);
    return 0;
}
