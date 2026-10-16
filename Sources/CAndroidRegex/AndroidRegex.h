#ifndef YUEDU_ANDROID_REGEX_H
#define YUEDU_ANDROID_REGEX_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct YRSession YRSession;
/* kind: 0 success, 1 pattern syntax, 2 parameter/state, 3 engine resource. */
typedef struct { int32_t kind, status, value, index; } YRResult;
YRSession *yr_create(void);
void yr_destroy(YRSession *);
YRResult yr_compile(YRSession *, const uint16_t *, int32_t length, int32_t icu_flags);
YRResult yr_matcher(YRSession *, int32_t pattern, const uint16_t *, int32_t length);
/* All ids are session-owned integers, never process pointers. */
YRResult yr_action(YRSession *, int32_t id, int32_t operation, int32_t a, int32_t b);
YRResult yr_group_name(YRSession *, int32_t id, const uint16_t *, int32_t length);
void yr_release(YRSession *, int32_t id);
const char *yr_description(int32_t status);
/* form: 0 NFC, 1 NFD, 2 NFKC, 3 NFKD. capacity 0 preflights the UTF-16 length. */
YRResult yr_normalize(int32_t form, const uint16_t *, int32_t length, uint16_t *, int32_t capacity);
/* HTTP text only: replace malformed bytes; capacity 0 preflights UTF-16 length. */
YRResult yr_decode_http(const char *charset, const uint8_t *, int32_t length, uint16_t *, int32_t capacity);
#ifdef __cplusplus
}
#endif
#endif
