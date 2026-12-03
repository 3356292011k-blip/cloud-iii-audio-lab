#include "AudioQueue.h"
#include <assert.h>
#include <math.h>
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
static HSQueue *q;
static const unsigned total = 200000;
static void *produce(void *unused) {
    (void)unused;
    for (unsigned i = 0; i < total;) {
        float l = (float)i, r = -(float)i;
        if (HSPushPlanar(q, &l, &r, 1)) ++i;
        else sched_yield();
    }
    return NULL;
}
int main(void) {
    q = HSCreateQueue(); assert(q);
    float l = 99, r = 99;
    assert(!HSPopPlanar(q, &l, &r, 1));
    pthread_t writer; assert(pthread_create(&writer, NULL, produce, NULL) == 0);
    for (unsigned i = 0; i < total;) {
        if (!HSPopPlanar(q, &l, &r, 1)) { sched_yield(); continue; }
        assert(l == (float)i && r == -(float)i); ++i;
    }
    pthread_join(writer, NULL);
    assert(HSAvailableFrames(q) == 0);
    float invalid = NAN;
    HSPushPlanar(q, &invalid, &invalid, 1);
    float output[8] = {1,1,1,1,1,1,1,1};
    AudioBufferList buffers = {1, {{2, sizeof(output), output}}};
    HSRender(q, &buffers, 4);
    for (unsigned i = 0; i < 8; ++i) assert(output[i] == 0);
    HSDestroyQueue(q);
    puts("Audio queue: 200000 ordered concurrent frames, wraparound, underflow and nonfinite output passed");
    return 0;
}
