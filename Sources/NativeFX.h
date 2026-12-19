#pragma once
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct HSFX HSFX;
HSFX *HSFXCreate(int preset);
void HSFXDestroy(HSFX *fx);
// Gains are ten half-dB stepped values in dB, lowest band first.
void HSFXSetEQ(HSFX *fx, const float *gains, int bypass);
void HSFXEQCurve(const float *gains, float *responseDB, size_t count);
float HSFXEQGainDB(HSFX *fx);
void HSFXSetAmount(HSFX *fx, float amount);
float HSFXBassEnergy(HSFX *fx);
void HSFXProcess(HSFX *fx, float *left, float *right, size_t frames);
typedef struct HSLevel HSLevel;
HSLevel *HSLevelCreate(void);
void HSLevelDestroy(HSLevel *level);
void HSLevelReference(HSLevel *level, const float *left, const float *right, size_t frames);
void HSLevelProcessed(HSLevel *level, const float *left, const float *right, size_t frames);
float HSLevelGainDB(HSLevel *level);
int HSLevelReady(HSLevel *level);
#ifdef __cplusplus
}
#endif
