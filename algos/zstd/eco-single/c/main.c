/*
 * zstd, écosystème eco-single (SPEC.md, annexe A.16), with libzstd, the reference implementation
 * (the system's, linked with -lzstd) and its context API. One 64-bit LCG generates a text corpus
 * (words and numbers, sentences, lines of about 72 columns), then a binary corpus (32-byte records),
 * of m MiB each. For each corpus: its FNV-1a hash, then for level 1 and level 3 a ZSTD_CCtx (the
 * level's default parameters, checksum on, content size by default, ZSTD_c_nbWorkers left at its
 * default 0: one thread) compresses it with ZSTD_compress2 once, then r times (timed), each time into
 * a frame of its own, kept; the corpus's ZSTD_DCtx, reused, decompresses the first frame, then the r
 * others (timed), into one preallocated buffer, compared with the corpus after each decompression.
 * The round trip is ok if every output equals the corpus and every frame descriptor declares the
 * checksum and the content size. Arguments: m and r. Standard output: hashes and round trip checks;
 * standard error: libzstd version, sizes, ratios and best throughputs (MB = 10^6 bytes).
 */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <zstd.h>

static uint64_t state = 0x9E3779B97F4A7C15ull;

/* Next 31 random bits (64-bit LCG of Knuth's MMIX, high bits). */
static uint64_t next(void) {
    state = state * 6364136223846793005ull + 1442695040888963407ull;
    return state >> 33;
}

static const char *WORDS[64] = {"the", "of", "and", "to", "in", "a", "is", "that", "for", "it", "as", "was", "with", "be",
    "by", "on", "not", "he", "this", "are", "or", "his", "from", "at", "which", "but", "have", "an", "had", "they", "you",
    "were", "their", "one", "all", "we", "can", "her", "has", "there", "been", "if", "more", "when", "will", "would", "who",
    "so", "no", "compression", "stream", "window", "literal", "sequence", "offset", "entropy", "table", "state", "decoder",
    "encoder", "frame", "block", "Huffman", "checksum"};

static uint8_t *text(size_t size) {
    uint8_t *out = malloc(size);
    size_t p = 0;
    uint64_t column = 0, left = 0;
    int capital = 1;
    uint8_t digits[12];
    while (p < size) {
        if (left == 0) {
            left = 4 + next() % 16;
            capital = 1;
        }
        uint64_t r = next();
        const uint8_t *w = (const uint8_t *) WORDS[((r & 63) * ((r >> 6) & 63)) >> 6];
        size_t n = strlen((const char *) w);
        if ((r >> 12) % 16 == 0) {
            uint64_t v = (r >> 16) % 100000;
            size_t start = sizeof digits;
            do {
                digits[--start] = (uint8_t) ('0' + v % 10);
                v /= 10;
            } while (v != 0);
            w = digits + start;
            n = sizeof digits - start;
        }
        for (size_t i = 0; i < n && p < size; i++) {
            uint8_t c = w[i];
            if (i == 0 && capital && c >= 97) c -= 32;
            out[p++] = c;
        }
        capital = 0;
        column += n;
        left--;
        if (left == 0 && p < size) {
            out[p++] = '.';
            column++;
        }
        if (p < size) {
            if (column >= 72) {
                out[p] = '\n';
                column = 0;
            } else {
                out[p] = ' ';
                column++;
            }
            p++;
        }
    }
    return out;
}

static const char *TAGS[16] = {"alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa",
    "lambda", "mu", "nu", "xi", "omicron", "pi"};

/* Writes the n low bytes of v at b + p, little-endian. */
static void put(uint8_t *b, size_t p, uint64_t v, int n) {
    for (int i = 0; i < n; i++) b[p + i] = (uint8_t) (v >> (8 * i));
}

static uint8_t *binary(size_t size) {
    uint8_t *out = calloc(size, 1);
    uint64_t t = 1700000000, v = (uint64_t) 1 << 31;
    for (size_t i = 0; i < size / 32; i++) {
        size_t p = i * 32;
        uint64_t r = next();
        t += r % 1000;
        v = v + (r >> 10) % 201 - 100;
        put(out, p, i, 4);
        put(out, p + 4, t, 4);
        put(out, p + 8, v, 4);
        put(out, p + 12, ((r >> 18) % 8) * 257, 2);
        put(out, p + 14, (uint64_t) 1 << ((r >> 21) % 4), 2);
        const char *tag = TAGS[(r >> 23) % 16];
        for (size_t k = 0; tag[k] != 0 && k < 8; k++) out[p + 16 + k] = (uint8_t) tag[k];
        if ((r >> 27) % 2 == 0) {
            put(out, p + 24, next(), 4);
            put(out, p + 28, next(), 4);
        }
    }
    return out;
}

static uint64_t fnv(const uint8_t *b, size_t n) {
    uint64_t h = 0xCBF29CE484222325ull;
    for (size_t i = 0; i < n; i++) h = (h ^ b[i]) * 0x100000001B3ull;
    return h;
}

/* The frame descriptor (5th byte, RFC 8878) declares the checksum (bit 2) and the content size
 * (Frame_Content_Size_flag, bits 7-6, or Single_Segment_flag, bit 5). */
static int declares_checksum_and_size(const uint8_t *frame) {
    uint8_t d = frame[4];
    return (d & 0x04) != 0 && ((d >> 6) != 0 || (d & 0x20) != 0);
}

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double) t.tv_sec + (double) t.tv_nsec * 1e-9;
}

static void run(const char *name, const uint8_t *data, size_t size, size_t runs) {
    printf("%s: %zu bytes, fnv %016llx\n", name, size, (unsigned long long) fnv(data, size));
    ZSTD_DCtx *d = ZSTD_createDCtx();
    uint8_t *back = malloc(size);
    size_t bound = ZSTD_compressBound(size);
    uint8_t **frames = malloc((runs + 1) * sizeof *frames);
    size_t *lengths = malloc((runs + 1) * sizeof *lengths);
    for (int level = 1; level <= 3; level += 2) {
        ZSTD_CCtx *c = ZSTD_createCCtx();
        ZSTD_CCtx_setParameter(c, ZSTD_c_compressionLevel, level);
        ZSTD_CCtx_setParameter(c, ZSTD_c_checksumFlag, 1);
        for (size_t k = 0; k <= runs; k++) frames[k] = malloc(bound);
        double best_c = INFINITY, best_d = INFINITY;
        for (size_t k = 0; k <= runs; k++) {
            double t0 = now();
            lengths[k] = ZSTD_compress2(c, frames[k], bound, data, size);
            double t = now() - t0;
            if (ZSTD_isError(lengths[k])) {
                fprintf(stderr, "ZSTD_compress2: %s\n", ZSTD_getErrorName(lengths[k]));
                exit(1);
            }
            if (k > 0 && t < best_c) best_c = t;
        }
        int ok = 1;
        for (size_t k = 0; k <= runs; k++) {
            double t0 = now();
            size_t n = ZSTD_decompressDCtx(d, back, size, frames[k], lengths[k]);
            double t = now() - t0;
            if (k > 0 && t < best_d) best_d = t;
            ok &= n == size && memcmp(back, data, size) == 0 && declares_checksum_and_size(frames[k]);
        }
        printf("  level %d: round trip %s\n", level, ok ? "ok" : "FAILED");
        fprintf(stderr, "c %s level %d: %zu -> %zu bytes, ratio %.3f, compress %.1f MB/s, decompress %.1f MB/s\n", name,
                level, size, lengths[0], (double) size / (double) lengths[0], (double) size / best_c / 1e6,
                (double) size / best_d / 1e6);
        for (size_t k = 0; k <= runs; k++) free(frames[k]);
        ZSTD_freeCCtx(c);
    }
    free(lengths);
    free(frames);
    free(back);
    ZSTD_freeDCtx(d);
}

int main(int argc, char **argv) {
    size_t mib = argc > 1 ? strtoull(argv[1], NULL, 10) : 8;
    size_t runs = argc > 2 ? strtoull(argv[2], NULL, 10) : 10;
    fprintf(stderr, "libzstd %u\n", ZSTD_versionNumber());
    size_t size = mib * 1048576;
    uint8_t *t = text(size);
    run("text", t, size, runs);
    uint8_t *b = binary(size);
    run("binary", b, size, runs);
    free(t);
    free(b);
    return 0;
}
