/* jsonserialize, single-threaded, the plain algorithm of the single-thread table (see single/README.md),
 * C version: yyjson 0.10.0 (examples/algos/jsonparse/single/c/include).
 * 10 times, builds the document of n records and writes it in compact form; prints the size
 * and the CRC-32 (IEEE) of the last text. */
#include <fcntl.h>
#include <io.h>
#include <stdio.h>
#include <stdlib.h>

#include "jsondoc.h"

int main(int argc, char **argv) {
    _setmode(_fileno(stdout), _O_BINARY);
    uint64_t n = argc > 1 ? strtoull(argv[1], NULL, 10) : 1000;
    char *text = NULL;
    size_t length = 0;
    for (int round = 0; round < 10; round++) {
        free(text);
        yyjson_mut_doc *doc = build(n);
        text = yyjson_mut_write(doc, 0, &length);
        yyjson_mut_doc_free(doc);
    }
    uint32_t table[256];
    for (uint32_t k = 0; k < 256; k++) {
        uint32_t c = k;
        for (int j = 0; j < 8; j++) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
        table[k] = c;
    }
    uint32_t crc = 0xFFFFFFFFu;
    for (size_t i = 0; i < length; i++) crc = table[(crc ^ (unsigned char)text[i]) & 0xFF] ^ (crc >> 8);
    printf("bytes=%llu crc32=%lu\n", (unsigned long long)length, (unsigned long)(crc ^ 0xFFFFFFFFu));
    free(text);
    return 0;
}
