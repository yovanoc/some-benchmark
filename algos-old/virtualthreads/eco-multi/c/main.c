// Virtual threads benchmark, C version: C has no standard lightweight tasks, so one POSIX thread
// per task. n detached threads each yield 10 times (sched_yield), sleep 1 ms (nanosleep), then add
// their index to the sum; main waits until a counter, under a mutex, has seen the n threads end.
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t all_done = PTHREAD_COND_INITIALIZER;
static long long sum;
static long finished;

static void *task(void *arg) {
    long long i = (long long) (long) arg;
    for (int k = 0; k < 10; k++) sched_yield();
    struct timespec ms = {0, 1000000};
    nanosleep(&ms, NULL);
    pthread_mutex_lock(&lock);
    sum += i;
    finished++;
    pthread_cond_signal(&all_done);
    pthread_mutex_unlock(&lock);
    return NULL;
}

int main(int argc, char **argv) {
    long n = argc > 1 ? atol(argv[1]) : 100000;
    // Detached: a thread that is never joined would keep its stack until the end.
    pthread_attr_t attr;
    pthread_attr_init(&attr);
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    for (long i = 0; i < n; i++) {
        pthread_t t;
        if (pthread_create(&t, &attr, task, (void *) i) != 0) abort();
    }
    pthread_mutex_lock(&lock);
    while (finished < n) pthread_cond_wait(&all_done, &lock);
    pthread_mutex_unlock(&lock);
    printf("virtual threads: %ld, sum: %lld\n", n, sum);
    return 0;
}
