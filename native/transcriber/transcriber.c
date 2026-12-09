#include <stdlib.h>
#include <string.h>

#include "whisper.h"

#define EXPORT __attribute__((visibility("default")))

EXPORT void *at_alloc(int bytes) {
    return bytes > 0 ? calloc(1, (size_t)bytes) : NULL;
}

EXPORT void at_release(void *pointer) {
    free(pointer);
}

EXPORT void *at_load(const char *model_path) {
    struct whisper_context_params params = whisper_context_default_params();
    params.use_gpu = 0;
    return whisper_init_from_file_with_params(model_path, params);
}

EXPORT void at_unload(void *context) {
    if (context) whisper_free((struct whisper_context *)context);
}

EXPORT char *at_transcribe(void *context, const float *samples, int count, const char *language, int threads) {
    if (!context || !samples || count <= 0) return NULL;
    int automatic = language == NULL || strcmp(language, "auto") == 0;
    struct whisper_full_params params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    params.print_realtime = 0;
    params.print_progress = 0;
    params.print_timestamps = 0;
    params.print_special = 0;
    params.translate = 0;
    params.no_context = 1;
    params.n_threads = threads > 0 ? threads : 4;
    params.language = automatic ? "auto" : language;
    params.detect_language = 0;
    struct whisper_context *whisper = (struct whisper_context *)context;
    if (whisper_full(whisper, params, samples, count) != 0) return NULL;
    int segments = whisper_full_n_segments(whisper);
    size_t total = 1;
    for (int index = 0; index < segments; index++) {
        const char *text = whisper_full_get_segment_text(whisper, index);
        if (text) total += strlen(text);
    }
    char *output = (char *)malloc(total);
    if (!output) return NULL;
    output[0] = '\0';
    for (int index = 0; index < segments; index++) {
        const char *text = whisper_full_get_segment_text(whisper, index);
        if (text) strcat(output, text);
    }
    return output;
}
