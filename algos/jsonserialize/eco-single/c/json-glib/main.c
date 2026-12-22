/* jsonserialize, table eco-single (SPEC.md, annex A.6), C: json-glib (§6.4, level 3: one program
 * per library), with its generic tree, used as its users use it. 10 times: builds the document of
 * n records (generator from state 42) as a json-glib tree (JsonObject, JsonArray in a JsonNode),
 * members set in alphabetical order (json-glib keeps the insertion order), writes it with a
 * JsonGenerator, compact by default, into a text of its own, then frees the tree. Prints the bytes
 * of the 10 texts and the CRC-32 (IEEE, the single's: hand-written on a 256-entry table) of the
 * last one.
 * Not verified: written without json-glib on the machine of its author. */
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <json-glib/json-glib.h>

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
 * the tags). The string setters copy their string; the object and array setters take ownership. */
static JsonObject *record(uint64_t i) {
    char s[32];
    JsonObject *r = json_object_new();
    json_object_set_boolean_member(r, "active", next() % 2 == 0);
    json_object_set_int_member(r, "big", (gint64)(next() % 1000000007) * 1000);
    json_object_set_int_member(r, "id", (gint64)i);
    json_object_set_string_member(r, "name", format(s, sizeof s, "user-", next() % 1000000));
    JsonObject *depth = json_object_new();
    json_object_set_int_member(depth, "value", (gint64)(i % 1000));
    JsonObject *nested = json_object_new();
    json_object_set_object_member(nested, "depth", depth);
    json_object_set_object_member(r, "nested", nested);
    json_object_set_string_member(r, "note", i % 16 == 0 ? "line\n\"quoted\"\\end" : format(s, sizeof s, "note ", i));
    JsonArray *scores = json_array_new();
    for (int k = 0; k < 4; k++) json_array_add_double_element(scores, (double)(2 * (next() % 200000) + 1) / 4.0);
    json_object_set_array_member(r, "scores", scores);
    uint64_t count = next() % 4;
    JsonArray *tags = json_array_new();
    for (uint64_t k = 0; k < count; k++) json_array_add_string_element(tags, format(s, sizeof s, "t", next() % 50));
    json_object_set_array_member(r, "tags", tags);
    return r;
}

static JsonNode *build(uint64_t n) {
    state = 42;
    JsonArray *records = json_array_new();
    for (uint64_t i = 0; i < n; i++) json_array_add_object_element(records, record(i));
    JsonObject *root = json_object_new();
    json_object_set_int_member(root, "count", (gint64)n);
    json_object_set_array_member(root, "records", records);
    JsonNode *tree = json_node_new(JSON_NODE_OBJECT);
    json_node_take_object(tree, root);
    return tree;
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
    size_t bytes = 0;
    gsize len = 0;
    gchar *last = NULL;
    for (int round = 0; round < 10; round++) {
        JsonNode *tree = build(n);
        JsonGenerator *generator = json_generator_new();
        json_generator_set_root(generator, tree);
        gchar *text = json_generator_to_data(generator, &len);
        g_object_unref(generator);
        bytes += len;
        g_free(last);
        last = text;
        json_node_unref(tree);
    }
    printf("bytes=%zu crc32=%" PRIu32 "\n", bytes, crc32(last, len));
    g_free(last);
    return 0;
}
