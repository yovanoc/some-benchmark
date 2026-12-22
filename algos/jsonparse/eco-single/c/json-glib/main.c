/* jsonparse, table eco-single (SPEC.md, annex A.5), C: json-glib, one of the three C libraries of
 * §6.4 (json-glib, Jansson, json-c: one program each), used as its users use it, with its generic
 * tree of JsonNode. Builds the document of n records as JsonObject and JsonArray values (members
 * set in alphabetical order, the order json-glib writes them in) and writes it once with a
 * JsonGenerator (compact by default), then 10 times: parses the text with a new JsonParser, walks
 * its tree recursively and frees it with the parser that owns it (g_object_unref). Prints the
 * length of the text and the counters summed over the 10 walks. */
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <json-glib/json-glib.h>

/* state = state × 6364136223846793005 + 1442695040888963407 (mod 2^64), r = state >> 33. */
static uint64_t state = 42;

static uint64_t next(void) {
    state = state * 6364136223846793005u + 1442695040888963407u;
    return state >> 33;
}

/* Record i, each draw of the generator in writing order (the count of tags before the tags). */
static JsonObject *record(uint64_t i) {
    char t[32];
    JsonObject *r = json_object_new();
    json_object_set_boolean_member(r, "active", next() % 2 == 0);
    json_object_set_int_member(r, "big", (gint64)(next() % 1000000007) * 1000);
    json_object_set_int_member(r, "id", (gint64)i);
    snprintf(t, sizeof t, "user-%" PRIu64, next() % 1000000);
    json_object_set_string_member(r, "name", t);
    JsonObject *depth = json_object_new();
    json_object_set_int_member(depth, "value", (gint64)(i % 1000));
    JsonObject *nested = json_object_new();
    json_object_set_object_member(nested, "depth", depth);
    json_object_set_object_member(r, "nested", nested);
    if (i % 16 == 0) {
        json_object_set_string_member(r, "note", "line\n\"quoted\"\\end");
    } else {
        snprintf(t, sizeof t, "note %" PRIu64, i);
        json_object_set_string_member(r, "note", t);
    }
    JsonArray *scores = json_array_new();
    for (int k = 0; k < 4; k++)
        json_array_add_double_element(scores, (double)(2 * (next() % 200000) + 1) / 4.0);
    json_object_set_array_member(r, "scores", scores);
    JsonArray *tags = json_array_new();
    uint64_t count = next() % 4;
    for (uint64_t k = 0; k < count; k++) {
        snprintf(t, sizeof t, "t%" PRIu64, next() % 50);
        json_array_add_string_element(tags, t);
    }
    json_object_set_array_member(r, "tags", tags);
    return r;
}

static JsonNode *build(uint64_t n) {
    JsonObject *d = json_object_new();
    json_object_set_int_member(d, "count", (gint64)n);
    JsonArray *records = json_array_new();
    for (uint64_t i = 0; i < n; i++) json_array_add_object_element(records, record(i));
    json_object_set_array_member(d, "records", records);
    JsonNode *root = json_node_new(JSON_NODE_OBJECT);
    json_node_take_object(root, d);
    return root;
}

typedef struct {
    uint64_t objects, arrays, strings, stringBytes, trues;
    int64_t integers, quarters;
} Counters;

static void visit(Counters *c, JsonNode *node);

/* A member of an object: the bytes of its name, then its value. */
static void visitMember(JsonObject *object, const gchar *name, JsonNode *value, gpointer data) {
    (void)object;
    Counters *c = data;
    c->stringBytes += strlen(name);
    visit(c, value);
}

static void visit(Counters *c, JsonNode *node) {
    switch (json_node_get_node_type(node)) {
    case JSON_NODE_OBJECT:
        c->objects++;
        json_object_foreach_member(json_node_get_object(node), visitMember, c);
        break;
    case JSON_NODE_ARRAY: {
        JsonArray *a = json_node_get_array(node);
        guint len = json_array_get_length(a);
        c->arrays++;
        for (guint k = 0; k < len; k++) visit(c, json_array_get_element(a, k));
        break;
    }
    case JSON_NODE_VALUE: {
        GType type = json_node_get_value_type(node);
        if (type == G_TYPE_STRING) {
            c->strings++;
            c->stringBytes += strlen(json_node_get_string(node));
        } else if (type == G_TYPE_INT64) {
            c->integers += json_node_get_int(node);
        } else if (type == G_TYPE_DOUBLE) {
            c->quarters += (int64_t)(json_node_get_double(node) * 4.0); /* the conversion truncates toward zero */
        } else if (type == G_TYPE_BOOLEAN) {
            if (json_node_get_boolean(node)) c->trues++;
        }
        break;
    }
    case JSON_NODE_NULL: break;
    }
}

int main(int argc, char **argv) {
    uint64_t n = argc > 1 ? strtoull(argv[1], NULL, 10) : 1000;
    JsonNode *doc = build(n);
    JsonGenerator *generator = json_generator_new();
    json_generator_set_root(generator, doc);
    gsize len;
    gchar *text = json_generator_to_data(generator, &len);
    g_object_unref(generator);
    json_node_unref(doc);
    Counters c = {0};
    for (int round = 0; round < 10; round++) {
        JsonParser *parser = json_parser_new();
        GError *error = NULL;
        if (!json_parser_load_from_data(parser, text, (gssize)len, &error)) {
            fprintf(stderr, "invalid JSON: %s\n", error->message);
            return 1;
        }
        visit(&c, json_parser_get_root(parser));
        g_object_unref(parser); /* frees the tree, which the parser owns */
    }
    printf("bytes=%zu objects=%" PRIu64 " arrays=%" PRIu64 " strings=%" PRIu64 " stringBytes=%" PRIu64
           " trues=%" PRIu64 " integers=%" PRId64 " quarters=%" PRId64 "\n",
           (size_t)(10 * len), /* the bytes of the 10 analyses */
           c.objects, c.arrays, c.strings, c.stringBytes, c.trues, c.integers, c.quarters);
    g_free(text);
    return 0;
}
