/* jsonparse, table eco-single (SPEC.md, annex A.5), C: json-c, one of the three C libraries of §6.4
 * (json-glib, Jansson, json-c: one program each), used as its users use it, with its generic tree
 * of json_object. Builds the document of n records as a json-c tree (members added in alphabetical
 * order, the order json-c writes them in) and writes it once in json-c's compact form
 * (JSON_C_TO_STRING_PLAIN), then 10 times: parses the text with json_tokener_parse into a new tree,
 * walks it recursively and frees it (json_object_put). Prints the length of the text and the
 * counters summed over the 10 walks. */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <json-c/json.h>

/* state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33. */
static uint64_t state = 42;

static uint64_t next(void) {
    state = state * 6364136223846793005u + 1442695040888963407u;
    return state >> 33;
}

/* Record i, each draw of the generator in writing order (the count of tags before the tags). */
static json_object *record(uint64_t i) {
    char t[32];
    json_object *r = json_object_new_object();
    json_object_object_add(r, "active", json_object_new_boolean(next() % 2 == 0));
    json_object_object_add(r, "big", json_object_new_int64((int64_t)(next() % 1000000007) * 1000));
    json_object_object_add(r, "id", json_object_new_int64((int64_t)i));
    snprintf(t, sizeof t, "user-%" PRIu64, next() % 1000000);
    json_object_object_add(r, "name", json_object_new_string(t));
    json_object *depth = json_object_new_object();
    json_object_object_add(depth, "value", json_object_new_int64((int64_t)(i % 1000)));
    json_object *nested = json_object_new_object();
    json_object_object_add(nested, "depth", depth);
    json_object_object_add(r, "nested", nested);
    if (i % 16 == 0) {
        json_object_object_add(r, "note", json_object_new_string("line\n\"quoted\"\\end"));
    } else {
        snprintf(t, sizeof t, "note %" PRIu64, i);
        json_object_object_add(r, "note", json_object_new_string(t));
    }
    json_object *scores = json_object_new_array();
    for (int k = 0; k < 4; k++)
        json_object_array_add(scores, json_object_new_double((double)(2 * (next() % 200000) + 1) / 4.0));
    json_object_object_add(r, "scores", scores);
    json_object *tags = json_object_new_array();
    uint64_t count = next() % 4;
    for (uint64_t k = 0; k < count; k++) {
        snprintf(t, sizeof t, "t%" PRIu64, next() % 50);
        json_object_array_add(tags, json_object_new_string(t));
    }
    json_object_object_add(r, "tags", tags);
    return r;
}

static json_object *build(uint64_t n) {
    json_object *d = json_object_new_object();
    json_object_object_add(d, "count", json_object_new_int64((int64_t)n));
    json_object *records = json_object_new_array();
    for (uint64_t i = 0; i < n; i++) json_object_array_add(records, record(i));
    json_object_object_add(d, "records", records);
    return d;
}

typedef struct {
    uint64_t objects, arrays, strings, stringBytes, trues;
    int64_t integers, quarters;
} Counters;

/* A JSON null is a NULL json_object, of type json_type_null. */
static void visit(Counters *c, json_object *v) {
    switch (json_object_get_type(v)) {
    case json_type_object: {
        c->objects++;
        json_object_object_foreach(v, name, member) {
            c->stringBytes += strlen(name);
            visit(c, member);
        }
        break;
    }
    case json_type_array: {
        c->arrays++;
        size_t len = json_object_array_length(v);
        for (size_t k = 0; k < len; k++) visit(c, json_object_array_get_idx(v, k));
        break;
    }
    case json_type_string:
        c->strings++;
        c->stringBytes += (uint64_t)json_object_get_string_len(v);
        break;
    case json_type_int: c->integers += json_object_get_int64(v); break;
    case json_type_double:
        c->quarters += (int64_t)(json_object_get_double(v) * 4.0); /* the conversion truncates toward zero */
        break;
    case json_type_boolean:
        if (json_object_get_boolean(v)) c->trues++;
        break;
    case json_type_null: break;
    }
}

int main(int argc, char **argv) {
    uint64_t n = argc > 1 ? strtoull(argv[1], NULL, 10) : 1000;
    json_object *doc = build(n);
    size_t len;
    const char *s = json_object_to_json_string_length(doc, JSON_C_TO_STRING_PLAIN, &len);
    char *text = malloc(len + 1); /* the text outlives the tree that owns s */
    if (!text) {
        fputs("out of memory\n", stderr);
        return 1;
    }
    memcpy(text, s, len + 1);
    json_object_put(doc);
    Counters c = {0};
    for (int round = 0; round < 10; round++) {
        json_object *tree = json_tokener_parse(text);
        if (!tree) {
            fputs("invalid JSON\n", stderr);
            return 1;
        }
        visit(&c, tree);
        json_object_put(tree);
    }
    printf("bytes=%zu objects=%" PRIu64 " arrays=%" PRIu64 " strings=%" PRIu64 " stringBytes=%" PRIu64
           " trues=%" PRIu64 " integers=%" PRId64 " quarters=%" PRId64 "\n",
           10 * len, /* the bytes of the 10 analyses */
           c.objects, c.arrays, c.strings, c.stringBytes, c.trues, c.integers, c.quarters);
    free(text);
    return 0;
}
