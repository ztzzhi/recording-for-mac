#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <sys/types.h>

typedef struct RecorderAudio RecorderAudio;

RecorderAudio *recAudioStart(const char *path, double limitSeconds, int32_t *status);
float recAudioLevel(RecorderAudio *audio);
int32_t recAudioError(RecorderAudio *audio);
int32_t recAudioFinish(RecorderAudio *audio, uint64_t *frames, bool *signal);
