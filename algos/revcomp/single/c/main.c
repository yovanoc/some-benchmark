/* reverse-complement, single table (SPEC.md, annex A.12): the whole standard input read into one
 * buffer by a fread loop, then taken line by line. A header line is written as is; the lines of a
 * sequence are compacted in place in that buffer, end to end without their newlines, right after
 * their header line. At the next header and at the end, the sequence is complemented through the
 * 256-entry COMP table, one lookup per nucleotide read from its end, into an output buffer of lines
 * of 60, written in one fwrite. One thread. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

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

static void flush(const unsigned char *seq, size_t len) {
    size_t lines = (len + LINE - 1) / LINE;
    unsigned char *out = malloc(len + lines);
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
