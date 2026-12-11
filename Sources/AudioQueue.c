#include "AudioQueue.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <math.h>
#include <string.h>
#define CAPACITY 8192u
#define MASK (CAPACITY - 1u)
struct HSQueue {
    float left[CAPACITY], right[CAPACITY];
    _Atomic uint64_t read, write, frames, dropped;
    _Atomic bool running;
    _Atomic float gain;
};
HSQueue *HSCreateQueue(void) {
    HSQueue *q = calloc(1, sizeof(*q));
    if (q) {
        atomic_init(&q->read, 0); atomic_init(&q->write, 0);
        atomic_init(&q->frames, 0); atomic_init(&q->dropped, 0);
        atomic_init(&q->running, true); atomic_init(&q->gain, 1.0f);
    }
    return q;
}
void HSDestroyQueue(HSQueue *q) { free(q); }
void HSSetRunning(HSQueue *q, bool value) { atomic_store(&q->running, value); }
bool HSIsRunning(HSQueue *q) { return atomic_load(&q->running); }
void HSSetGain(HSQueue *q, float value) { atomic_store(&q->gain, fmaxf(0, fminf(1, value))); }
size_t HSAvailableFrames(HSQueue *q) {
    uint64_t w = atomic_load_explicit(&q->write, memory_order_acquire);
    uint64_t r = atomic_load_explicit(&q->read, memory_order_acquire);
    return w >= r ? (size_t)(w - r) : 0;
}
uint64_t HSFrameCount(HSQueue *q) { return atomic_load(&q->frames); }
uint64_t HSDroppedFrames(HSQueue *q) { return atomic_load(&q->dropped); }
size_t HSPushPlanar(HSQueue *q, const float *l, const float *r, size_t n) {
    uint64_t w = atomic_load_explicit(&q->write, memory_order_relaxed);
    uint64_t rd = atomic_load_explicit(&q->read, memory_order_acquire);
    size_t available = CAPACITY - (size_t)(w - rd);
    size_t take = n < available ? n : available;
    for (size_t i = 0; i < take; ++i) {
        q->left[(w + i) & MASK] = l[i]; q->right[(w + i) & MASK] = r[i];
    }
    atomic_fetch_add(&q->frames, n);
    atomic_fetch_add(&q->dropped, n - take);
    atomic_store_explicit(&q->write, w + take, memory_order_release);
    return take;
}
bool HSPopPlanar(HSQueue *q, float *l, float *r, size_t n) {
    uint64_t rd = atomic_load_explicit(&q->read, memory_order_relaxed);
    uint64_t w = atomic_load_explicit(&q->write, memory_order_acquire);
    if (w - rd < n) return false;
    for (size_t i = 0; i < n; ++i) {
        l[i] = q->left[(rd + i) & MASK]; r[i] = q->right[(rd + i) & MASK];
    }
    atomic_store_explicit(&q->read, rd + n, memory_order_release);
    return true;
}
void HSCapture(HSQueue *q, const AudioBufferList *b) {
    if (!HSIsRunning(q) || !b->mNumberBuffers || !b->mBuffers[0].mData) return;
    uint32_t channels = b->mBuffers[0].mNumberChannels;
    if (!channels) return;
    size_t n = b->mBuffers[0].mDataByteSize / (sizeof(float) * channels);
    uint64_t w = atomic_load_explicit(&q->write, memory_order_relaxed);
    uint64_t rd = atomic_load_explicit(&q->read, memory_order_acquire);
    size_t freeFrames = CAPACITY - (size_t)(w - rd), take = n < freeFrames ? n : freeFrames;
    const float *l = b->mBuffers[0].mData;
    const float *r = channels >= 2 ? l + 1 :
        (b->mNumberBuffers >= 2 && b->mBuffers[1].mData ? b->mBuffers[1].mData : l);
    size_t stride = channels >= 2 ? channels : 1;
    if (b->mNumberBuffers >= 2 && channels == 1 && b->mBuffers[1].mDataByteSize < n * sizeof(float)) return;
    for (size_t i = 0; i < take; ++i) {
        q->left[(w + i) & MASK] = l[i * stride]; q->right[(w + i) & MASK] = r[i * stride];
    }
    atomic_fetch_add(&q->frames, n);
    atomic_fetch_add(&q->dropped, n - take);
    atomic_store_explicit(&q->write, w + take, memory_order_release);
}
static float safeSample(float value, float gain) {
    return isfinite(value) ? value * gain : 0; // Final post-effect limiter handles peaks.
}
void HSRender(HSQueue *q, AudioBufferList *b, uint32_t n) {
    uint64_t rd = atomic_load_explicit(&q->read, memory_order_relaxed);
    uint64_t w = atomic_load_explicit(&q->write, memory_order_acquire);
    size_t available = (size_t)(w - rd), take = n < available ? n : available;
    float gain = atomic_load_explicit(&q->gain, memory_order_relaxed);
    for (uint32_t buffer = 0; buffer < b->mNumberBuffers; ++buffer) {
        AudioBuffer *a = &b->mBuffers[buffer];
        if (!a->mData) continue;
        float *samples = a->mData;
        uint32_t ch = a->mNumberChannels;
        size_t capacity = a->mDataByteSize / sizeof(float);
        for (uint32_t i = 0; i < n; ++i) {
            for (uint32_t c = 0; c < ch && (size_t)i * ch + c < capacity; ++c) {
                bool right = b->mNumberBuffers == 1 ? c == 1 : buffer == 1;
                float value = i < take ? (right ? q->right[(rd + i) & MASK] : q->left[(rd + i) & MASK]) : 0;
                samples[(size_t)i * ch + c] = safeSample(value, gain);
            }
        }
    }
    atomic_store_explicit(&q->read, rd + take, memory_order_release);
}

// One mono HRTF source consumes both channels at the same sample position.
void HSRenderMono(HSQueue *q, AudioBufferList *b, uint32_t n) {
    uint64_t rd=atomic_load_explicit(&q->read,memory_order_relaxed);
    uint64_t w=atomic_load_explicit(&q->write,memory_order_acquire);
    size_t take=n<(w-rd)?n:(size_t)(w-rd);
    float gain=atomic_load_explicit(&q->gain,memory_order_relaxed);
    for(uint32_t buffer=0;buffer<b->mNumberBuffers;++buffer) {
        AudioBuffer *a=&b->mBuffers[buffer];
        if(!a->mData) continue;
        float *samples=a->mData;
        size_t capacity=a->mDataByteSize/sizeof(float);
        for(uint32_t i=0;i<n;++i) {
            float v=i<take?(q->left[(rd+i)&MASK]+q->right[(rd+i)&MASK])*0.5f:0;
            for(uint32_t c=0;c<a->mNumberChannels && i*a->mNumberChannels+c<capacity;++c)
                samples[i*a->mNumberChannels+c]=safeSample(v,gain);
        }
    }
    atomic_store_explicit(&q->read,rd+take,memory_order_release);
}
