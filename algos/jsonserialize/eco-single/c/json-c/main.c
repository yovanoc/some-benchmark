/* jsonserialize, table eco-single (SPEC.md, annex A.6), C: json-c (§6.4, level 3: one program per
 * library), with its generic tree, used as its users use it. 10 times: builds the document of n
 * records (generator from state 42) as a json-c tree, members added in alphabetical order (json-c
 * keeps the insertion order), writes it in compact form (JSON_C_TO_STRING_PLAIN: no whitespace)
 * with json_object_to_json_string_length, into a text that the tree owns, freed with it at the
 * next round. Prints the bytes of the 10 texts and the CRC-32 (IEEE, the single's: hand-written on
 * a 256-entry table) of the last one. */
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <json-c/json.h>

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
 * the tags). json_object_new_string copies its string. */
static json_object *record(uint64_t i) {
    char s[32];
    json_object *r = json_object_new_object();
    json_object_object_add(r, "active", json_object_new_boolean(next() % 2 == 0));
    json_object_object_add(r, "big", json_object_new_int64((int64_t)(next() % 1000000007) * 1000));
    json_object_object_add(r, "id", json_object_new_int64((int64_t)i));
    json_object_object_add(r, "name", json_object_new_string(format(s, sizeof s, "user-", next() % 1000000)));
    json_object *depth = json_object_new_object();
    json_object_object_add(depth, "value", json_object_new_int64((int64_t)(i % 1000)));
    json_object *nested = json_object_new_object();
    json_object_object_add(nested, "depth", depth);
    json_object_object_add(r, "nested", nested);
    json_object_object_add(r, "note", json_object_new_string(i % 16 == 0 ? "line\n\"quoted\"\\end" : format(s, sizeof s, "note ", i)));
    json_object *scores = json_object_new_array();
    for (int k = 0; k < 4; k++) json_object_array_add(scores, json_object_new_double((double)(2 * (next() % 200000) + 1) / 4.0));
    json_object_object_add(r, "scores", scores);
    uint64_t count = next() % 4;
    json_object *tags = json_object_new_array();
    for (uint64_t k = 0; k < count; k++) json_object_array_add(tags, json_object_new_string(format(s, sizeof s, "t", next() % 50)));
    json_object_object_add(r, "tags", tags);
    return r;
}

static json_object *build(uint64_t n) {
    state = 42;
    json_object *records = json_object_new_array();
    for (uint64_t i = 0; i < n; i++) json_object_array_add(records, record(i));
    json_object *root = json_object_new_object();
    json_object_object_add(root, "count", json_object_new_int64((int64_t)n));
    json_object_object_add(root, "records", records);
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
    const char *text = NULL;
    json_object *tree = NULL;
    for (int round = 0; round < 10; round++) {
        json_object_put(tree); /* the tree of the previous round, with its text */
        tree = build(n);
        text = json_object_to_json_string_length(tree, JSON_C_TO_STRING_PLAIN, &len);
        bytes += len;
    }
    printf("bytes=%zu crc32=%" PRIu32 "\n", bytes, crc32(text, len));
    json_object_put(tree);
    return 0;
}
