/* The grep tool's engine, ripgrep's crates built as a static library
 * (core/search). The core and every Tunnel host link it. */
#ifndef HARMONY_SEARCH_C_H
#define HARMONY_SEARCH_C_H

#ifdef __cplusplus
extern "C" {
#endif

/* Runs one search. `request` is the grep tool's arguments as JSON, with
 * `path` resolved. `cancelled`, when not NULL, is asked between files with
 * `context`, on the calling thread; nonzero stops the search. Answers JSON,
 * {"output": "..."} or {"error": "..."}, to free with harmony_search_free. */
char *harmony_search(const char *request, int (*cancelled)(void *context), void *context);

void harmony_search_free(char *text);

#ifdef __cplusplus
}
#endif

#endif
