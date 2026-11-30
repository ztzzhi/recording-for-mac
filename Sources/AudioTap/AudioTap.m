#import "AudioTap.h"
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <Foundation/Foundation.h>
#import <stdatomic.h>
#import <math.h>

struct RecorderAudio {
    AudioObjectID tap;
    AudioObjectID device;
    AudioDeviceIOProcID callback;
    ExtAudioFileRef file;
    AudioStreamBasicDescription format;
    dispatch_queue_t queue;
    _Atomic(uint64_t) frames;
    _Atomic(uint32_t) peak;
    _Atomic(bool) signal;
    _Atomic(int32_t) error;
    uint64_t limit;
};

static AudioObjectPropertyAddress address(AudioObjectPropertySelector selector) {
    return (AudioObjectPropertyAddress){selector, kAudioObjectPropertyScopeGlobal,
                                       kAudioObjectPropertyElementMain};
}

static void capture(RecorderAudio *audio, const AudioBufferList *input) {
    if (!input || !input->mNumberBuffers || !input->mBuffers[0].mData ||
        atomic_load(&audio->error)) return;

    uint64_t written = atomic_load(&audio->frames);
    if (audio->limit && written >= audio->limit) return;
    UInt32 frames = input->mBuffers[0].mDataByteSize / audio->format.mBytesPerFrame;
    if (audio->limit && audio->limit - written < frames) {
        frames = (UInt32)(audio->limit - written);
    }
    if (!frames) return;

    float peak = 0;
    for (UInt32 i = 0; i < input->mNumberBuffers; i++) {
        AudioBuffer buffer = input->mBuffers[i];
        const float *samples = buffer.mData;
        UInt32 count = MIN(buffer.mDataByteSize / (UInt32)sizeof(float), frames * buffer.mNumberChannels);
        for (UInt32 j = 0; j < count; j++) peak = fmaxf(peak, fabsf(samples[j]));
    }
    atomic_store(&audio->peak, (uint32_t)(fminf(peak, 1) * 65535));
    if (peak > 0.0001f) atomic_store(&audio->signal, true);

    OSStatus result = ExtAudioFileWriteAsync(audio->file, frames, input);
    if (result) atomic_store(&audio->error, result);
    else atomic_store(&audio->frames, written + frames);
}

static OSStatus releaseAudio(RecorderAudio *audio) {
    OSStatus result = noErr;
    if (audio->callback) {
        AudioDeviceStop(audio->device, audio->callback);
        AudioDeviceDestroyIOProcID(audio->device, audio->callback);
        dispatch_sync(audio->queue, ^{});
    }
    if (audio->file) result = ExtAudioFileDispose(audio->file);
    if (audio->device) AudioHardwareDestroyAggregateDevice(audio->device);
    if (audio->tap) AudioHardwareDestroyProcessTap(audio->tap);
    return result;
}

RecorderAudio *recAudioStart(const char *path, double limitSeconds, int32_t *status) {
    @autoreleasepool {
        RecorderAudio *audio = calloc(1, sizeof(RecorderAudio));
        if (!audio) { *status = -108; return NULL; }
        atomic_init(&audio->frames, 0);
        atomic_init(&audio->peak, 0);
        atomic_init(&audio->signal, false);
        atomic_init(&audio->error, noErr);
        CATapDescription *tap = [[CATapDescription alloc] initStereoGlobalTapButExcludeProcesses:@[]];
        tap.name = @"mac录屏助手";
        tap.privateTap = YES;
        *status = AudioHardwareCreateProcessTap(tap, &audio->tap);
        if (!*status) {
            UInt32 size = sizeof(audio->format);
            AudioObjectPropertyAddress selector = address(kAudioTapPropertyFormat);
            *status = AudioObjectGetPropertyData(audio->tap, &selector, 0, NULL, &size, &audio->format);
        }
        if (!*status && (!(audio->format.mFormatFlags & kAudioFormatFlagIsFloat) ||
                         audio->format.mBitsPerChannel != 32 || !audio->format.mBytesPerFrame ||
                         !audio->format.mSampleRate || !audio->format.mChannelsPerFrame)) {
            *status = kAudioFormatUnsupportedDataFormatError;
        }
        if (!*status) {
            NSDictionary *settings = @{
                @kAudioAggregateDeviceNameKey: @"mac录屏助手音频采集",
                @kAudioAggregateDeviceUIDKey: NSUUID.UUID.UUIDString,
                @kAudioAggregateDeviceIsPrivateKey: @YES,
                @kAudioAggregateDeviceTapListKey: @[@{
                    @kAudioSubTapUIDKey: tap.UUID.UUIDString,
                    @kAudioSubTapDriftCompensationKey: @YES
                }],
                @kAudioAggregateDeviceTapAutoStartKey: @YES
            };
            *status = AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)settings,
                                                          &audio->device);
        }
        if (!*status) {
            AudioStreamBasicDescription storage = {
                .mSampleRate = audio->format.mSampleRate,
                .mFormatID = kAudioFormatLinearPCM,
                .mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                .mChannelsPerFrame = audio->format.mChannelsPerFrame,
                .mBitsPerChannel = 24,
                .mFramesPerPacket = 1,
                .mBytesPerFrame = 3 * audio->format.mChannelsPerFrame,
                .mBytesPerPacket = 3 * audio->format.mChannelsPerFrame
            };
            NSURL *url = [NSURL fileURLWithPath:@(path)];
            *status = ExtAudioFileCreateWithURL((__bridge CFURLRef)url, kAudioFileWAVEType,
                &storage, NULL, kAudioFileFlags_EraseFile, &audio->file);
        }
        if (!*status) *status = ExtAudioFileSetProperty(audio->file, kExtAudioFileProperty_ClientDataFormat,
                                                        sizeof(audio->format), &audio->format);
        if (!*status) *status = ExtAudioFileWriteAsync(audio->file, 0, NULL);
        if (!*status) {
            audio->limit = limitSeconds > 0 ? (uint64_t)llround(limitSeconds * audio->format.mSampleRate) : 0;
            audio->queue = dispatch_queue_create("local.shilu.capture", DISPATCH_QUEUE_SERIAL);
            *status = AudioDeviceCreateIOProcIDWithBlock(&audio->callback, audio->device, audio->queue,
                ^(const AudioTimeStamp *now, const AudioBufferList *input, const AudioTimeStamp *inTime,
                  AudioBufferList *output, const AudioTimeStamp *outTime) {
                    capture(audio, input);
                });
        }
        if (!*status) *status = AudioDeviceStart(audio->device, audio->callback);
        if (!*status) return audio;
        releaseAudio(audio);
        audio->queue = nil;
        free(audio);
        return NULL;
    }
}

float recAudioLevel(RecorderAudio *audio) { return (float)atomic_exchange(&audio->peak, 0) / 65535.0f; }
int32_t recAudioError(RecorderAudio *audio) { return atomic_load(&audio->error); }

int32_t recAudioFinish(RecorderAudio *audio, uint64_t *frames, bool *signal) {
    OSStatus finalStatus = releaseAudio(audio);
    *frames = atomic_load(&audio->frames);
    *signal = atomic_load(&audio->signal);
    OSStatus writeStatus = atomic_load(&audio->error);
    audio->queue = nil;
    free(audio);
    return writeStatus ? writeStatus : finalStatus;
}
