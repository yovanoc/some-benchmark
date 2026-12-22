/* jsonparse, single-threaded, the plain algorithm of the single-thread table (see single/README.md),
 * C version: yyjson 0.10.0 (examples/algos/jsonparse/single/c/include).
 * Builds the document of n records, writes it once, then parses the text 10 times into a tree
 * and walks each tree; prints the size of the text and the totals of the last walk. */
#include <fcntl.h>
#include <io.h>
#include <stdio.h>
#include <stdlib.h>

#include "jsondoc.h"

typedef struct {
    uint64_t objects, arrays, strings, stringBytes, trues;
    int64_t integers, quarters;
} Walk;

static void visit(yyjson_val *v, Walk *w) {
    switch (yyjson_get_type(v)) {
    case YYJSON_TYPE_OBJ: {
        w->objects++;
        size_t idx, max;
        yyjson_val *key, *val;
        yyjson_obj_foreach(v, idx, max, key, val) {
            w->stringBytes += yyjson_get_len(key);
            visit(val, w);
        }
        break;
    }
    case YYJSON_TYPE_ARR: {
        w->arrays++;
        size_t idx, max;
        yyjson_val *val;
        yyjson_arr_foreach(v, idx, max, val) visit(val, w);
        break;
    }
    case YYJSON_TYPE_STR:
        w->strings++;
        w->stringBytes += yyjson_get_len(v);
        break;
    case YYJSON_TYPE_NUM:
        if (yyjson_is_uint(v)) {
            w->integers += (int64_t)yyjson_get_uint(v);
        } else if (yyjson_is_sint(v)) {
            w->integers += yyjson_get_sint(v);
        } else {
            w->quarters += (int64_t)(yyjson_get_real(v) * 4.0);
        }
        break;
    case YYJSON_TYPE_BOOL:
        if (yyjson_get_bool(v)) w->trues++;
        break;
    default:
        break;
    }
}

int main(int argc, char **argv) {
    _setmode(_fileno(stdout), _O_BINARY);
    uint64_t n = argc > 1 ? strtoull(argv[1], NULL, 10) : 1000;
    yyjson_mut_doc *built = build(n);
    size_t length;
    char *text = yyjson_mut_write(built, 0, &length);
    yyjson_mut_doc_free(built);
    Walk last = {0};
    for (int round = 0; round < 10; round++) {
        yyjson_doc *doc = yyjson_read(text, length, 0);
        Walk w = {0};
        visit(yyjson_doc_get_root(doc), &w);
        yyjson_doc_free(doc);
        last = w;
    }
    printf("bytes=%llu objects=%llu arrays=%llu strings=%llu stringBytes=%llu trues=%llu integers=%lld quarters=%lld\n",
           (unsigned long long)length, (unsigned long long)last.objects, (unsigned long long)last.arrays,
           (unsigned long long)last.strings, (unsigned long long)last.stringBytes, (unsigned long long)last.trues,
           (long long)last.integers, (long long)last.quarters);
    free(text);
    return 0;
}
