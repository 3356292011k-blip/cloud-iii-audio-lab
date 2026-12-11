#pragma once
#include <CoreAudio/CoreAudio.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
typedef struct HSQueue HSQueue;
HSQueue *HSCreateQueue(void);
void HSDestroyQueue(HSQueue *queue);
void HSSetRunning(HSQueue *queue, bool running);
bool HSIsRunning(HSQueue *queue);
void HSSetGain(HSQueue *queue, float gain);
size_t HSPushPlanar(HSQueue *queue, const float *left, const float *right, size_t frames);
bool HSPopPlanar(HSQueue *queue, float *left, float *right, size_t frames);
void HSCapture(HSQueue *queue, const AudioBufferList *buffers);
void HSRender(HSQueue *queue, AudioBufferList *buffers, uint32_t frames);
uint64_t HSFrameCount(HSQueue *queue);
uint64_t HSDroppedFrames(HSQueue *queue);
size_t HSAvailableFrames(HSQueue *queue);

#include "NativeFX.h"
void HSRenderMono(HSQueue *queue, AudioBufferList *buffers, uint32_t frames);
