/* reverse-complement, single-threaded, the plain algorithm of the single-thread table (see
 * single/README.md): the whole standard input read into memory, each sequence gathered without its
 * newlines, then complemented one byte at a time through a 256-entry table, from the end, into an
 * output buffer of lines of 60, written with one fwrite. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define LINE 60

static unsigned char comp[256];

static void fill(const unsigned char *seq, long len, unsigned char *out, long first, long last) {
    for (long l = first; l < last; l++) {
        long end = (l + 1) * LINE < len ? (l + 1) * LINE : len;
        for (long i = l * LINE; i < end; i++) out[i + l] = comp[seq[len - 1 - i]];
        out[end + l] = '\n';
    }
}

static void flush(const unsigned char *seq, long len) {
    long lines = (len + LINE - 1) / LINE;
    unsigned char *out = malloc(len + lines + 1);
    fill(seq, len, out, 0, lines);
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
