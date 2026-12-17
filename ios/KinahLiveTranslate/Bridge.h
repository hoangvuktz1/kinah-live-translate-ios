#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
void *pcm_open(int rate);
void pcm_close(void *);
void pcm_write(void *, const float *, int count, int64_t position);
int pcm_read(void *, float *, int limit, int finish);
int pcm_problem(void *);
int pcm_pending(void *);
#ifdef __cplusplus
}
#endif
