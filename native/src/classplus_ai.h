#ifndef CLASSPLUS_AI_H
#define CLASSPLUS_AI_H
#ifdef __cplusplus
extern "C" {
#endif
/* UTF-8 output owned by the caller; release with cp_free. */
void cp_reset(void);
void cp_cancel(void);
char *cp_generate(const char *path, const char *prompt, int threads, int *success);
void cp_free(char *value);
#ifdef __cplusplus
}
#endif
#endif
