#pragma once
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct HSFX HSFX;
HSFX *HSFXCreate(int preset);
void HSFXDestroy(HSFX *fx);
void HSFXSetAmount(HSFX *fx, float amount);
void HSFXProcess(HSFX *fx, float *left, float *right, size_t frames);
#ifdef __cplusplus
}
#endif
