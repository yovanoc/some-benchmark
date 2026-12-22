/* Document of the JSON benchmarks (see examples/algos/jsonparse/multi/tenor/JsonDocument.tenor), built with yyjson. */
#include <stdint.h>
#include <string.h>

#include "yyjson.h"

static uint64_t state;

static uint64_t next(void) {
    state = state * 6364136223846793005ULL + 1442695040888963407ULL;
    return state >> 33;
}

/* prefix followed by the decimal digits of v, copied into the document. */
static yyjson_mut_val *text(yyjson_mut_doc *d, const char *prefix, uint64_t v) {
    char b[48], digits[24];
    size_t p = strlen(prefix), n = 0;
    memcpy(b, prefix, p);
    do {
        digits[n++] = (char)('0' + v % 10);
        v /= 10;
    } while (v != 0);
    while (n > 0) b[p++] = digits[--n];
    return yyjson_mut_strncpy(d, b, p);
}

static yyjson_mut_val *record(yyjson_mut_doc *d, uint64_t i) {
    yyjson_mut_val *r = yyjson_mut_obj(d);
    yyjson_mut_obj_add_bool(d, r, "active", next() % 2 == 0);
    yyjson_mut_obj_add_int(d, r, "big", (int64_t)(next() % 1000000007) * 1000);
    yyjson_mut_obj_add_int(d, r, "id", (int64_t)i);
    yyjson_mut_obj_add_val(d, r, "name", text(d, "user-", next() % 1000000));
    yyjson_mut_val *depth = yyjson_mut_obj(d);
    yyjson_mut_obj_add_int(d, depth, "value", (int64_t)(i % 1000));
    yyjson_mut_val *nested = yyjson_mut_obj(d);
    yyjson_mut_obj_add_val(d, nested, "depth", depth);
    yyjson_mut_obj_add_val(d, r, "nested", nested);
    if (i % 16 == 0) {
        yyjson_mut_obj_add_str(d, r, "note", "line\n\"quoted\"\\end");
    } else {
        yyjson_mut_obj_add_val(d, r, "note", text(d, "note ", i));
    }
    yyjson_mut_val *scores = yyjson_mut_arr(d);
    for (int k = 0; k < 4; k++) yyjson_mut_arr_add_real(d, scores, (double)(2 * (next() % 200000) + 1) / 4.0);
    yyjson_mut_obj_add_val(d, r, "scores", scores);
    uint64_t count = next() % 4;
    yyjson_mut_val *tags = yyjson_mut_arr(d);
    for (uint64_t k = 0; k < count; k++) yyjson_mut_arr_append(tags, text(d, "t", next() % 50));
    yyjson_mut_obj_add_val(d, r, "tags", tags);
    return r;
}

static yyjson_mut_doc *build(uint64_t n) {
    state = 42;
    yyjson_mut_doc *d = yyjson_mut_doc_new(NULL);
    yyjson_mut_val *root = yyjson_mut_obj(d);
    yyjson_mut_doc_set_root(d, root);
    yyjson_mut_obj_add_int(d, root, "count", (int64_t)n);
    yyjson_mut_val *records = yyjson_mut_arr(d);
    for (uint64_t i = 0; i < n; i++) yyjson_mut_arr_append(records, record(d, i));
    yyjson_mut_obj_add_val(d, root, "records", records);
    return d;
}
