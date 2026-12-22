/* jsonserialize, table eco-single (SPEC.md, annex A.6), C: Jansson (§6.4, level 3: one program per
 * library), with its generic tree, used as its users use it. 10 times: builds the document of n
 * records (generator from state 42) as a Jansson tree, members set in alphabetical order (Jansson
 * keeps the insertion order), writes it in compact form with json_dumps (JSON_COMPACT: "," and ":"
 * without spaces) into a text of its own, then frees the tree (json_decref). Prints the bytes of
 * the 10 texts and the CRC-32 (IEEE, the single's: hand-written on a 256-entry table) of the last
 * one.
 * Not verified: written without Jansson on the machine of its author. */
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <jansson.h>

/* state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33. */
static uint64_t state;

static uint64_t next(void) {
    state = state * 6364136223846793005u + 1442695040888963407u;
    return state >> 33;
}

/* prefix followed by the decimal digits of v, written into s. */
static const char *format(char *s, size_t size, const char *prefix, uint64_t v) {
    snprintf(s, size, "%s%" PRIu64, prefix, v);
    return s;
}

/* Record i, members in alphabetical order, each draw in writing order (the count of tags before
 * the tags). json_string copies its string; the *_new functions give the value to its parent. */
static json_t *record(uint64_t i) {
    char s[32];
    json_t *r = json_object();
    json_object_set_new(r, "active", json_boolean(next() % 2 == 0));
    json_object_set_new(r, "big", json_integer((json_int_t)(next() % 1000000007) * 1000));
    json_object_set_new(r, "id", json_integer((json_int_t)i));
    json_object_set_new(r, "name", json_string(format(s, sizeof s, "user-", next() % 1000000)));
    json_t *depth = json_object();
    json_object_set_new(depth, "value", json_integer((json_int_t)(i % 1000)));
    json_t *nested = json_object();
    json_object_set_new(nested, "depth", depth);
    json_object_set_new(r, "nested", nested);
    json_object_set_new(r, "note", json_string(i % 16 == 0 ? "line\n\"quoted\"\\end" : format(s, sizeof s, "note ", i)));
    json_t *scores = json_array();
    for (int k = 0; k < 4; k++) json_array_append_new(scores, json_real((double)(2 * (next() % 200000) + 1) / 4.0));
    json_object_set_new(r, "scores", scores);
    uint64_t count = next() % 4;
    json_t *tags = json_array();
    for (uint64_t k = 0; k < count; k++) json_array_append_new(tags, json_string(format(s, sizeof s, "t", next() % 50)));
    json_object_set_new(r, "tags", tags);
    return r;
}

static json_t *build(uint64_t n) {
    state = 42;
    json_t *records = json_array();
    for (uint64_t i = 0; i < n; i++) json_array_append_new(records, record(i));
    json_t *root = json_object();
    json_object_set_new(root, "count", json_integer((json_int_t)n));
    json_object_set_new(root, "records", records);
    return root;
}

/* CRC-32 (IEEE): the table of the reflected polynomial 0xEDB88320, then one step per byte. */
static uint32_t crc32(const char *text, size_t len) {
    uint32_t table[256];
    for (uint32_t k = 0; k < 256; k++) {
        uint32_t c = k;
        for (int j = 0; j < 8; j++) c = c & 1 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
        table[k] = c;
    }
    uint32_t crc = 0xFFFFFFFFu;
    for (size_t i = 0; i < len; i++) crc = table[(crc ^ (unsigned char)text[i]) & 0xFF] ^ (crc >> 8);
    return crc ^ 0xFFFFFFFFu;
}

int main(int argc, char **argv) {
    uint64_t n = argc > 1 ? strtoull(argv[1], NULL, 10) : 1000;
    size_t bytes = 0, len = 0;
    char *last = NULL;
    for (int round = 0; round < 10; round++) {
        json_t *tree = build(n);
        char *text = json_dumps(tree, JSON_COMPACT);
        len = strlen(text);
        bytes += len;
        free(last);
        last = text;
        json_decref(tree);
    }
    printf("bytes=%zu crc32=%" PRIu32 "\n", bytes, crc32(last, len));
    free(last);
    return 0;
}
