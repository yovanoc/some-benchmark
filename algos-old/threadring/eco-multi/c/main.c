// Thread ring, C version: C has no standard lightweight tasks, so one POSIX thread per task. 503
// threads linked by channels of capacity 1 (a slot, a mutex and a condition variable) pass a token
// n times; the thread that receives 0 is written.
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

#define RING 503

typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t changed; // one reader and one writer: the slot is either full or empty
    int full;
    int value;
} Chan;

static Chan chans[RING];
static Chan done;

static int take(Chan *c) {
    pthread_mutex_lock(&c->lock);
    while (!c->full) pthread_cond_wait(&c->changed, &c->lock);
    int v = c->value;
    c->full = 0;
    pthread_cond_signal(&c->changed);
    pthread_mutex_unlock(&c->lock);
    return v;
}

static void put(Chan *c, int v) {
    pthread_mutex_lock(&c->lock);
    while (c->full) pthread_cond_wait(&c->changed, &c->lock);
    c->value = v;
    c->full = 1;
    pthread_cond_signal(&c->changed);
    pthread_mutex_unlock(&c->lock);
}

static void init(Chan *c) {
    pthread_mutex_init(&c->lock, NULL);
    pthread_cond_init(&c->changed, NULL);
    c->full = 0;
}

static void *task(void *arg) {
    int i = (int) (long) arg; // reads channel i, writes channel i + 1; its number is i + 1
    for (;;) {
        int token = take(&chans[i]);
        if (token == 0) {
            put(&done, i + 1);
            return NULL;
        }
        put(&chans[(i + 1) % RING], token - 1);
    }
}

int main(int argc, char **argv) {
    int n = argc > 1 ? atoi(argv[1]) : 5000000;
    init(&done);
    for (int i = 0; i < RING; i++) init(&chans[i]);
    for (int i = 0; i < RING; i++) {
        pthread_t t;
        if (pthread_create(&t, NULL, task, (void *) (long) i) != 0) abort();
        pthread_detach(t);
    }
    put(&chans[0], n);
    printf("%d\n", take(&done));
    return 0; // the other threads stay blocked on their channel: exit ends them
}
