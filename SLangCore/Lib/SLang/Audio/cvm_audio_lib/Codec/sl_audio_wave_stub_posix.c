/* =========================================================================
 * sl_audio_wave_stub_posix.c —— waveOut 播放内核的 POSIX 实现
 *
 * 2026-12-27 初版为“恒不可用”占位；2026-12-28 P3-1 在 Apple 平台替换为
 * CoreAudio AudioQueue 真实输出。非 Apple POSIX 平台仍保留 NO_DEVICE 占位，
 * 使 sl_audio.c 的 sla_wave_* 符号始终可链接。
 * ========================================================================= */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "../sl_audio_internal.h"

#if defined(__APPLE__)

#include <AudioToolbox/AudioToolbox.h>
#include <pthread.h>

#define SLA_WAVE_BUFFERS   4
#define SLA_WAVE_BUF_FRAMES 2048
#define SLA_WAVE_RING_INIT (1 << 18)
#define SLA_WAVE_RING_MAX  (64 << 20)

struct SlaWaveOut
{
    AudioQueueRef queue;
    AudioQueueBufferRef buffers[SLA_WAVE_BUFFERS];

    pthread_mutex_t lock;
    unsigned char* ring;
    size_t cap;
    size_t head;
    size_t used;

    int sr;
    int ch;
    int frame_bytes;
    int started;
    int paused;
    int closing;
    int volume;
    int64_t frames_played;
};

static void ring_put_locked(SlaWaveOut* w, const unsigned char* src, size_t len)
{
    size_t tail = (w->head + w->used) % w->cap;
    size_t first = len;
    if (first > w->cap - tail) first = w->cap - tail;

    memcpy(w->ring + tail, src, first);
    if (len > first) memcpy(w->ring, src + first, len - first);
    w->used += len;
}

static size_t ring_get_locked(SlaWaveOut* w, unsigned char* dst, size_t len)
{
    size_t n = len < w->used ? len : w->used;
    size_t first = n;
    if (first > w->cap - w->head) first = w->cap - w->head;

    memcpy(dst, w->ring + w->head, first);
    if (n > first) memcpy(dst + first, w->ring, n - first);
    w->head = (w->head + n) % w->cap;
    w->used -= n;
    if (w->used == 0) w->head = 0;
    return n;
}

static int ring_expand_locked(SlaWaveOut* w, size_t need)
{
    size_t new_cap = w->cap;
    unsigned char* nr;

    if (w->cap - w->used >= need) return 1;
    while (new_cap - w->used < need)
    {
        if (new_cap >= SLA_WAVE_RING_MAX) return 0;
        new_cap *= 2;
        if (new_cap > SLA_WAVE_RING_MAX) new_cap = SLA_WAVE_RING_MAX;
    }

    nr = (unsigned char*)malloc(new_cap);
    if (!nr) return 0;
    if (w->used)
    {
        size_t old_head = w->head;
        size_t first = w->used;
        if (first > w->cap - old_head) first = w->cap - old_head;
        memcpy(nr, w->ring + old_head, first);
        if (w->used > first) memcpy(nr + first, w->ring, w->used - first);
    }
    free(w->ring);
    w->ring = nr;
    w->cap = new_cap;
    w->head = 0;
    return 1;
}

static void sla_wave_audio_callback(void* user_data, AudioQueueRef queue,
                                    AudioQueueBufferRef buffer)
{
    SlaWaveOut* w = (SlaWaveOut*)user_data;
    size_t want;
    size_t got;
    int count_silence = 0;

    pthread_mutex_lock(&w->lock);
    if (w->closing)
    {
        pthread_mutex_unlock(&w->lock);
        return;
    }

    /* 回调进入时，buffer 中是刚播完的一段；先推进播放位置。 */
    if (buffer->mAudioDataByteSize > 0)
        w->frames_played += (int64_t)(buffer->mAudioDataByteSize /
                                      (UInt32)w->frame_bytes);

    want = buffer->mAudioDataBytesCapacity;
    got = ring_get_locked(w, (unsigned char*)buffer->mAudioData, want);
    if (got == 0)
    {
        /* 欠载时补静音，保持 AudioQueue 连续运转。 */
        memset(buffer->mAudioData, 0, want);
        buffer->mAudioDataByteSize = (UInt32)want;
        count_silence = 1;
    }
    else
    {
        buffer->mAudioDataByteSize = (UInt32)got;
    }
    pthread_mutex_unlock(&w->lock);

    (void)count_silence;
    AudioQueueEnqueueBuffer(queue, buffer, 0, NULL);
}

int sla_wave_device_available(void)
{
    AudioObjectPropertyAddress addr;
    AudioDeviceID device = kAudioObjectUnknown;
    UInt32 size = sizeof(device);
    OSStatus status;

    addr.mSelector = kAudioHardwarePropertyDefaultOutputDevice;
    addr.mScope = kAudioObjectPropertyScopeGlobal;
    addr.mElement = kAudioObjectPropertyElementMain;

    status = AudioObjectGetPropertyData(kAudioObjectSystemObject, &addr,
                                        0, NULL, &size, &device);
    return status == noErr && device != kAudioObjectUnknown;
}

SlaWaveOut* sla_wave_open(int sample_rate, int channels)
{
    SlaWaveOut* w;
    AudioStreamBasicDescription fmt;
    OSStatus status;
    int i;

    if (!sla_wave_device_available())
    {
        sla_set_error_detail(SLA_E_NO_DEVICE, "coreaudio: no output device");
        return NULL;
    }
    if (sample_rate <= 0 || sample_rate > SLA_MAX_SR ||
        channels <= 0 || channels > SLA_MAX_CH)
    {
        sla_set_error_detail(SLA_E_BAD_PARAM, "coreaudio: sr=%d ch=%d",
                             sample_rate, channels);
        return NULL;
    }

    w = (SlaWaveOut*)calloc(1, sizeof(*w));
    if (!w) { sla_set_error(SLA_E_MEMORY); return NULL; }

    w->sr = sample_rate;
    w->ch = channels;
    w->frame_bytes = channels * (int)sizeof(short);
    w->cap = SLA_WAVE_RING_INIT;
    w->volume = 100;
    pthread_mutex_init(&w->lock, NULL);

    w->ring = (unsigned char*)malloc(w->cap);
    if (!w->ring)
    {
        sla_set_error(SLA_E_MEMORY);
        pthread_mutex_destroy(&w->lock);
        free(w);
        return NULL;
    }

    memset(&fmt, 0, sizeof(fmt));
    fmt.mSampleRate = (Float64)sample_rate;
    fmt.mFormatID = kAudioFormatLinearPCM;
    fmt.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger |
                       kLinearPCMFormatFlagIsPacked;
    fmt.mBitsPerChannel = 16;
    fmt.mChannelsPerFrame = (UInt32)channels;
    fmt.mFramesPerPacket = 1;
    fmt.mBytesPerFrame = (UInt32)w->frame_bytes;
    fmt.mBytesPerPacket = (UInt32)w->frame_bytes;

    status = AudioQueueNewOutput(&fmt, sla_wave_audio_callback, w,
                                 NULL, NULL, 0, &w->queue);
    if (status != noErr)
    {
        sla_set_error_detail(SLA_E_NO_DEVICE,
                             "coreaudio: AudioQueueNewOutput=%d", (int)status);
        free(w->ring);
        pthread_mutex_destroy(&w->lock);
        free(w);
        return NULL;
    }

    for (i = 0; i < SLA_WAVE_BUFFERS; i++)
    {
        UInt32 bytes = (UInt32)(SLA_WAVE_BUF_FRAMES * w->frame_bytes);
        status = AudioQueueAllocateBuffer(w->queue, bytes, &w->buffers[i]);
        if (status != noErr)
        {
            int j;
            for (j = 0; j < i; j++) AudioQueueFreeBuffer(w->queue, w->buffers[j]);
            AudioQueueDispose(w->queue, true);
            free(w->ring);
            pthread_mutex_destroy(&w->lock);
            free(w);
            sla_set_error_detail(SLA_E_MEMORY,
                                 "coreaudio: AllocateBuffer=%d", (int)status);
            return NULL;
        }
        w->buffers[i]->mAudioDataByteSize = bytes;
        memset(w->buffers[i]->mAudioData, 0, bytes);
    }

    return w;
}

int64_t sla_wave_enqueue(SlaWaveOut* w, const short* pcm, int64_t frames)
{
    size_t bytes;
    OSStatus status;
    int i;

    if (!w || !pcm || frames <= 0) return 0;
    bytes = (size_t)frames * (size_t)w->frame_bytes;

    pthread_mutex_lock(&w->lock);
    if (!ring_expand_locked(w, bytes))
    {
        pthread_mutex_unlock(&w->lock);
        sla_set_error(SLA_E_MEMORY);
        return 0;
    }
    ring_put_locked(w, (const unsigned char*)pcm, bytes);

    if (!w->started && !w->closing)
    {
        w->started = 1;
        status = AudioQueueStart(w->queue, NULL);
        if (status != noErr)
        {
            w->started = 0;
            pthread_mutex_unlock(&w->lock);
            sla_set_error_detail(SLA_E_NO_DEVICE,
                                 "coreaudio: AudioQueueStart=%d", (int)status);
            return 0;
        }
        for (i = 0; i < SLA_WAVE_BUFFERS; i++)
            AudioQueueEnqueueBuffer(w->queue, w->buffers[i], 0, NULL);
    }
    pthread_mutex_unlock(&w->lock);
    return frames;
}

int sla_wave_pause(SlaWaveOut* w, int paused)
{
    OSStatus status;
    if (!w) return 0;

    pthread_mutex_lock(&w->lock);
    w->paused = paused ? 1 : 0;
    pthread_mutex_unlock(&w->lock);

    status = paused ? AudioQueuePause(w->queue)
                    : AudioQueueStart(w->queue, NULL);
    return status == noErr;
}

int sla_wave_stop(SlaWaveOut* w)
{
    if (!w) return 0;

    AudioQueueStop(w->queue, true);
    AudioQueueReset(w->queue);

    pthread_mutex_lock(&w->lock);
    w->head = 0;
    w->used = 0;
    w->paused = 0;
    w->frames_played = 0;
    pthread_mutex_unlock(&w->lock);

    AudioQueueStart(w->queue, NULL);
    return 1;
}

int64_t sla_wave_position(SlaWaveOut* w)
{
    int64_t value;
    if (!w) return 0;
    pthread_mutex_lock(&w->lock);
    value = w->frames_played;
    pthread_mutex_unlock(&w->lock);
    return value;
}

int sla_wave_volume(SlaWaveOut* w, int vol0100)
{
    Float32 volume;
    OSStatus status;
    if (!w) return 0;
    if (vol0100 < 0) vol0100 = 0;
    if (vol0100 > 100) vol0100 = 100;

    volume = (Float32)vol0100 / 100.0f;
    status = AudioQueueSetParameter(w->queue, kAudioQueueParam_Volume, volume);
    if (status == noErr)
    {
        pthread_mutex_lock(&w->lock);
        w->volume = vol0100;
        pthread_mutex_unlock(&w->lock);
        return 1;
    }
    return 0;
}

int64_t sla_wave_buffered(SlaWaveOut* w)
{
    int64_t frames;
    if (!w) return 0;
    pthread_mutex_lock(&w->lock);
    frames = (int64_t)(w->used / (size_t)w->frame_bytes);
    pthread_mutex_unlock(&w->lock);
    return frames;
}

void sla_wave_close(SlaWaveOut* w)
{
    if (!w) return;

    pthread_mutex_lock(&w->lock);
    w->closing = 1;
    pthread_mutex_unlock(&w->lock);

    if (w->queue)
    {
        AudioQueueStop(w->queue, true);
        AudioQueueDispose(w->queue, true);
    }
    pthread_mutex_destroy(&w->lock);
    free(w->ring);
    free(w);
}

#else  /* 非 Apple POSIX：保留优雅降级占位 */

struct SlaWaveOut
{
    int used;
};

SlaWaveOut* sla_wave_open(int sample_rate, int channels)
{
    (void)sample_rate; (void)channels;
    sla_set_error(SLA_E_NO_DEVICE);
    return NULL;
}

int64_t sla_wave_enqueue(SlaWaveOut* w, const short* pcm, int64_t frames)
{
    (void)w; (void)pcm; (void)frames;
    return 0;
}

int sla_wave_pause(SlaWaveOut* w, int paused)
{
    (void)w; (void)paused;
    return 0;
}

int sla_wave_stop(SlaWaveOut* w)
{
    (void)w;
    return 0;
}

int64_t sla_wave_position(SlaWaveOut* w)
{
    (void)w;
    return 0;
}

int sla_wave_volume(SlaWaveOut* w, int vol0100)
{
    (void)w; (void)vol0100;
    return 0;
}

int64_t sla_wave_buffered(SlaWaveOut* w)
{
    (void)w;
    return 0;
}

void sla_wave_close(SlaWaveOut* w)
{
    (void)w;
}

int sla_wave_device_available(void)
{
    return 0;
}

#endif
