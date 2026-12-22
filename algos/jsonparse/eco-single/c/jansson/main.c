/* jsonparse, table eco-single (SPEC.md, annex A.5), C: Jansson, one of the three C libraries of §6.4
 * (json-glib, Jansson, json-c: one program each), used as its users use it, with its generic tree
 * of json_t. Builds the document of n records as a Jansson tree (members set in alphabetical order,
 * the order Jansson writes them in since 2.8) and writes it once in Jansson's compact form
 * (json_dumps with JSON_COMPACT), then 10 times: parses the text with json_loads into a new tree,
 * walks it recursively and frees it (json_decref). Prints the length of the text and the counters
 * summed over the 10 walks. */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <jansson.h>

/* state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33. */
static uint64_t state = 42;

static uint64_t next(void) {
    state = state * 6364136223846793005u + 1442695040888963407u;
    return state >> 33;
}

/* Record i, each draw of the generator in writing order (the count of tags before the tags). */
static json_t *record(uint64_t i) {
    char t[32];
    json_t *r = json_object();
    json_object_set_new(r, "active", json_boolean(next() % 2 == 0));
    json_object_set_new(r, "big", json_integer((json_int_t)(next() % 1000000007) * 1000));
    json_object_set_new(r, "id", json_integer((json_int_t)i));
    snprintf(t, sizeof t, "user-%" PRIu64, next() % 1000000);
    json_object_set_new(r, "name", json_string(t));
    json_t *depth = json_object();
    json_object_set_new(depth, "value", json_integer((json_int_t)(i % 1000)));
    json_t *nested = json_object();
    json_object_set_new(nested, "depth", depth);
    json_object_set_new(r, "nested", nested);
    if (i % 16 == 0) {
        json_object_set_new(r, "note", json_string("line\n\"quoted\"\\end"));
    } else {
        snprintf(t, sizeof t, "note %" PRIu64, i);
        json_object_set_new(r, "note", json_string(t));
    }
    json_t *scores = json_array();
    for (int k = 0; k < 4; k++)
        json_array_append_new(scores, json_real((double)(2 * (next() % 200000) + 1) / 4.0));
    json_object_set_new(r, "scores", scores);
    json_t *tags = json_array();
    uint64_t count = next() % 4;
    for (uint64_t k = 0; k < count; k++) {
        snprintf(t, sizeof t, "t%" PRIu64, next() % 50);
        json_array_append_new(tags, json_string(t));
    }
    json_object_set_new(r, "tags", tags);
    return r;
}

static json_t *build(uint64_t n) {
    json_t *d = json_object();
    json_object_set_new(d, "count", json_integer((json_int_t)n));
    json_t *records = json_array();
    for (uint64_t i = 0; i < n; i++) json_array_append_new(records, record(i));
    json_object_set_new(d, "records", records);
    return d;
}

typedef struct {
    uint64_t objects, arrays, strings, stringBytes, trues;
    int64_t integers, quarters;
} Counters;

static void visit(Counters *c, json_t *v) {
    switch (json_typeof(v)) {
    case JSON_OBJECT: {
        const char *name;
        json_t *member;
        c->objects++;
        json_object_foreach(v, name, member) {
            c->stringBytes += strlen(name);
            visit(c, member);
        }
        break;
    }
    case JSON_ARRAY: {
        size_t len = json_array_size(v);
        c->arrays++;
        for (size_t k = 0; k < len; k++) visit(c, json_array_get(v, k));
        break;
    }
    case JSON_STRING:
        c->strings++;
        c->stringBytes += json_string_length(v);
        break;
    case JSON_INTEGER: c->integers += json_integer_value(v); break;
    case JSON_REAL:
        c->quarters += (int64_t)(json_real_value(v) * 4.0); /* the conversion truncates toward zero */
        break;
    case JSON_TRUE: c->trues++; break;
    case JSON_FALSE: case JSON_NULL: break;
    }
}

int main(int argc, char **argv) {
    uint64_t n = argc > 1 ? strtoull(argv[1], NULL, 10) : 1000;
    json_t *doc = build(n);
    char *text = json_dumps(doc, JSON_COMPACT);
    if (!text) {
        fputs("cannot write the document\n", stderr);
        return 1;
    }
    json_decref(doc);
    size_t len = strlen(text);
    Counters c = {0};
    for (int round = 0; round < 10; round++) {
        json_error_t error;
        json_t *tree = json_loads(text, 0, &error);
        if (!tree) {
            fprintf(stderr, "invalid JSON at byte %d: %s\n", error.position, error.text);
            return 1;
        }
        visit(&c, tree);
        json_decref(tree);
    }
    printf("bytes=%zu objects=%" PRIu64 " arrays=%" PRIu64 " strings=%" PRIu64 " stringBytes=%" PRIu64
           " trues=%" PRIu64 " integers=%" PRId64 " quarters=%" PRId64 "\n",
           10 * len, /* the bytes of the 10 analyses */
           c.objects, c.arrays, c.strings, c.stringBytes, c.trues, c.integers, c.quarters);
    free(text);
    return 0;
}
