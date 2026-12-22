/*
 * Reference of examples/algos/zstd in C: the same corpora and work as ZstdBench.tenor, with the reference
 * implementation libzstd (contexts reused, one frame per corpus with its content size and checksum,
 * as the Tenor compressor). Arguments: corpus size in MiB (default 8), number of timed runs
 * (default 10). Standard output: corpus checksums and round trip checks (identical to the Tenor
 * program); standard error: sizes, ratios and best throughputs (MB = 10^6 bytes).
 */
#define ZSTD_STATIC_LINKING_ONLY
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <zstd.h>

#ifdef _WIN32
#include <windows.h>
static uint64_t now(void) {
    static LARGE_INTEGER f;
    LARGE_INTEGER c;
    if (f.QuadPart == 0) QueryPerformanceFrequency(&f);
    QueryPerformanceCounter(&c);
    return (uint64_t) ((double) c.QuadPart * 1e9 / (double) f.QuadPart);
}
#else
static uint64_t now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint64_t) t.tv_sec * 1000000000u + (uint64_t) t.tv_nsec;
}
#endif

static uint64_t state = 0x9E3779B97F4A7C15ull;

static uint64_t next(void) {
    state = state * 6364136223846793005ull + 1442695040888963407ull;
    return state >> 33;
}

static const char *WORDS[] = {"the", "of", "and", "to", "in", "a", "is", "that", "for", "it", "as", "was", "with", "be", "by",
    "on", "not", "he", "this", "are", "or", "his", "from", "at", "which", "but", "have", "an", "had", "they", "you", "were",
    "their", "one", "all", "we", "can", "her", "has", "there", "been", "if", "more", "when", "will", "would", "who", "so", "no",
    "compression", "stream", "window", "literal", "sequence", "offset", "entropy", "table", "state", "decoder", "encoder",
    "frame", "block", "Huffman", "checksum"};

static uint8_t *text(uint64_t size) {
    uint8_t *out = calloc(size, 1);
    uint64_t p = 0, column = 0, left = 0;
    int capital = 1;
    uint8_t digits[12];
    while (p < size) {
        if (left == 0) {
            left = 4 + next() % 16;
            capital = 1;
        }
        uint64_t r = next();
        const uint8_t *w = (const uint8_t *) WORDS[((r & 63) * ((r >> 6) & 63)) >> 6];
        uint64_t n = strlen((const char *) w);
        if ((r >> 12) % 16 == 0) {
            uint64_t v = (r >> 16) % 100000;
            n = 0;
            do {
                digits[n++] = (uint8_t) (48 + v % 10);
                v /= 10;
            } while (v != 0);
            for (uint64_t i = 0; i < n / 2; i++) {
                uint8_t t = digits[i];
                digits[i] = digits[n - 1 - i];
                digits[n - 1 - i] = t;
            }
            w = digits;
        }
        for (uint64_t i = 0; i < n && p < size; i++) {
            uint8_t c = w[i];
            if (i == 0 && capital && c >= 97) c -= 32;
            out[p++] = c;
        }
        capital = 0;
        column += n;
        left--;
        if (left == 0 && p < size) {
            out[p++] = 46;
            column++;
        }
        if (p < size) {
            if (column >= 72) {
                out[p] = 10;
                column = 0;
            } else {
                out[p] = 32;
                column++;
            }
            p++;
        }
    }
    return out;
}

static const char *TAGS[] = {"alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta", "iota", "kappa", "lambda",
    "mu", "nu", "xi", "omicron", "pi"};

static void put(uint8_t *b, uint64_t p, uint64_t v, uint64_t n) {
    for (uint64_t i = 0; i < n; i++) b[p + i] = (uint8_t) (v >> (8 * i));
}

static uint8_t *binary(uint64_t size) {
    uint8_t *out = calloc(size, 1);
    uint64_t time = 1700000000, value = (uint64_t) 1 << 31, records = size / 32;
    for (uint64_t i = 0; i < records; i++) {
        uint64_t p = i * 32, r = next();
        time += r % 1000;
        value = value + (r >> 10) % 201 - 100;
        put(out, p, i, 4);
        put(out, p + 4, time, 4);
        put(out, p + 8, value, 4);
        put(out, p + 12, ((r >> 18) % 8) * 257, 2);
        put(out, p + 14, (uint64_t) 1 << ((r >> 21) % 4), 2);
        const char *tag = TAGS[(r >> 23) % 16];
        for (uint64_t k = 0; tag[k] != 0 && k < 8; k++) out[p + 16 + k] = (uint8_t) tag[k];
        if ((r >> 27) % 2 == 0) {
            put(out, p + 24, next(), 4);
            put(out, p + 28, next(), 4);
        }
    }
    return out;
}

static uint64_t fnv(const uint8_t *b, uint64_t n) {
    uint64_t h = 0xCBF29CE484222325ull;
    for (uint64_t i = 0; i < n; i++) h = (h ^ b[i]) * 0x100000001B3ull;
    return h;
}

static void run(const char *name, const uint8_t *data, uint64_t size, uint64_t runs) {
    printf("%s: %llu bytes, fnv %016llx\n", name, (unsigned long long) size, (unsigned long long) fnv(data, size));
    uint8_t *back = malloc(size);
    size_t cap = ZSTD_compressBound(size);
    uint8_t *z = malloc(cap);
    ZSTD_DCtx *d = ZSTD_createDCtx();
    for (int level = 1; level <= 3; level += 2) {
        ZSTD_CCtx *c = ZSTD_createCCtx();
        ZSTD_CCtx_setParameter(c, ZSTD_c_compressionLevel, level);
        ZSTD_CCtx_setParameter(c, ZSTD_c_checksumFlag, 1);
        size_t zn = ZSTD_compress2(c, z, cap, data, size);
        uint64_t bestC = UINT64_MAX, bestD = UINT64_MAX;
        for (uint64_t k = 0; k < runs; k++) {
            uint64_t t0 = now();
            zn = ZSTD_compress2(c, z, cap, data, size);
            uint64_t t = now() - t0;
            if (t < bestC) bestC = t;
        }
        if (ZSTD_isError(zn)) {
            fprintf(stderr, "%s\n", ZSTD_getErrorName(zn));
            exit(1);
        }
        size_t n = ZSTD_decompressDCtx(d, back, size, z, zn);
        for (uint64_t k = 0; k < runs; k++) {
            uint64_t t0 = now();
            n = ZSTD_decompressDCtx(d, back, size, z, zn);
            uint64_t t = now() - t0;
            if (t < bestD) bestD = t;
        }
        int ok = n == size && memcmp(back, data, size) == 0;
        printf("  level %d: round trip %s\n", level, ok ? "ok" : "FAILED");
        fprintf(stderr, "c %s level %d: %llu -> %llu bytes, ratio %.3f, compress %.1f MB/s, decompress %.1f MB/s\n", name, level,
                (unsigned long long) size, (unsigned long long) zn, (double) size / (double) zn, size * 1000.0 / (double) bestC,
                size * 1000.0 / (double) bestD);
        ZSTD_freeCCtx(c);
    }
    ZSTD_freeDCtx(d);
    free(z);
    free(back);
}

int main(int argc, char **argv) {
    uint64_t mib = argc > 1 ? strtoull(argv[1], 0, 10) : 8;
    uint64_t runs = argc > 2 ? strtoull(argv[2], 0, 10) : 10;
    uint64_t size = mib * 1048576;
    uint8_t *t = text(size);
    run("text", t, size, runs);
    uint8_t *b = binary(size);
    run("binary", b, size, runs);
    free(t);
    free(b);
    return 0;
}
