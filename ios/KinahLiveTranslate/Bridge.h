#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
void *hy_open(const char *path,int metal);
void hy_close(void *);
void hy_cancel(void *);
void hy_ready(void *);
int hy_gpu(void *);
int hy_tokens(void *);
const char *hy_run(void *,const char *input,int limit);
void *sense_open(const char *root);
const char *sense_run(void *,const float *,int n);
void sense_close(void *);
void *asr_open(const char *base, const char *assets, int multi);
void asr_close(void *);
const char *asr_step(void *, const float *, int n, int finish, int *boundary, int *voice);
void *mt_open(const char *base, const char *assets);
void mt_close(void *);
const char *mt_translate(void *, const char *source);
const char *tw_text(void *, const char *source);
void *pcm_open(int rate);
void pcm_close(void *);
void pcm_write(void *, const float *, int count, int64_t position);
int pcm_read(void *, float *, int limit, int finish);
int pcm_problem(void *);
int pcm_pending(void *);
#ifdef __cplusplus
}
#endif
