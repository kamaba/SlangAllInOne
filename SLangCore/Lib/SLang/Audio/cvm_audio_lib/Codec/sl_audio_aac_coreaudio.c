/* =========================================================================
 * sl_audio_aac_coreaudio.c —— AAC 解码的 Apple AudioToolbox 实现
 *
 * 2026-12-28 P3-2：替代 POSIX 构建中的 sl_audio_mf_stub_web.c。对上保持
 * sl_audio_mf.c 同一组 sla_mf_aac_* 契约：
 *   - MP4/M4A：raw AAC 帧 + MP4 esds/AudioSpecificConfig magic cookie；
 *   - ADTS：逐帧剥除 7/9 字节 ADTS 头，并由头信息生成两字节 ASC。
 * 输出统一为 interleaved S16。
 * ========================================================================= */
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "../sl_audio_internal.h"

#if defined(__APPLE__)

#include <AudioToolbox/AudioToolbox.h>

#define SLA_AAC_OUT_FRAMES 16384

typedef struct SlaAacDecoder
{
    AudioConverterRef converter;
    int sample_rate;
    int channels;
    int adts_mode;

    unsigned char asc[64];
    int asc_len;

    short* out_buf;
    size_t out_cap_frames;

    short* pcm;
    size_t pcm_len;       /* short 元素数 */
    size_t pcm_cap;

    const unsigned char* in_ptr;
    size_t in_len;
    AudioStreamPacketDescription packet;
} SlaAacDecoder;

static const int kAacSampleRates[13] =
{
    96000, 88200, 64000, 48000, 44100, 32000, 24000,
    22050, 16000, 12000, 11025, 8000, 7350
};

static int aac_sample_rate_index(int sample_rate)
{
    int i;
    for (i = 0; i < 13; i++)
        if (kAacSampleRates[i] == sample_rate) return i;
    return 4; /* 未知采样率按 44.1k 兜底，正常 fixture 不会走到 */
}

static int aac_build_asc(int sample_rate, int channels, int object_type,
                         unsigned char out[8])
{
    int sr_idx = aac_sample_rate_index(sample_rate);
    if (object_type <= 0 || object_type > 31) object_type = 2;
    if (channels <= 0 || channels > 8) channels = 1;

    out[0] = (unsigned char)(((object_type & 0x1F) << 3) |
                             ((sr_idx >> 1) & 0x07));
    out[1] = (unsigned char)(((sr_idx & 0x01) << 7) |
                             ((channels & 0x0F) << 3));
    return 2;
}

static int aac_adts_info(const unsigned char* p, int frame_bytes,
                         int* out_header_bytes, int* out_sr,
                         int* out_ch, int* out_object_type)
{
    int sr_idx;
    int ch;
    int object_type;
    int header_bytes;

    if (frame_bytes < 7 || !p) return 0;
    if (p[0] != 0xFF || (p[1] & 0xF0) != 0xF0) return 0;

    header_bytes = (p[1] & 0x01) ? 7 : 9;
    if (frame_bytes < header_bytes) return 0;

    object_type = ((p[2] >> 6) & 0x03) + 1;
    sr_idx = (p[2] >> 2) & 0x0F;
    ch = ((p[2] & 0x01) << 2) | ((p[3] >> 6) & 0x03);
    if (sr_idx >= 13 || ch <= 0 || ch > 8) return 0;

    if (out_header_bytes) *out_header_bytes = header_bytes;
    if (out_sr) *out_sr = kAacSampleRates[sr_idx];
    if (out_ch) *out_ch = ch;
    if (out_object_type) *out_object_type = object_type;
    return 1;
}

static int aac_append_pcm(SlaAacDecoder* a, const short* pcm, size_t count)
{
    if (a->pcm_len + count > a->pcm_cap)
    {
        size_t new_cap = a->pcm_cap ? a->pcm_cap : 4096;
        short* next;
        while (new_cap < a->pcm_len + count) new_cap *= 2;
        next = (short*)realloc(a->pcm, new_cap * sizeof(short));
        if (!next)
        {
            sla_set_error(SLA_E_MEMORY);
            return 0;
        }
        a->pcm = next;
        a->pcm_cap = new_cap;
    }
    memcpy(a->pcm + a->pcm_len, pcm, count * sizeof(short));
    a->pcm_len += count;
    return 1;
}

static OSStatus aac_input_proc(AudioConverterRef converter,
                               UInt32* io_number_packets,
                               AudioBufferList* io_data,
                               AudioStreamPacketDescription** out_packets,
                               void* user_data)
{
    SlaAacDecoder* a = (SlaAacDecoder*)user_data;

    (void)converter;
    if (!a || a->in_len == 0)
    {
        /* 单次 push/take 模型下没有更多包；用输入回调错误结束本次 Fill。
         * 已解出的 PCM 仍在输出 buffer 中，converter 可继续接收下一帧。 */
        *io_number_packets = 0;
        return kAudioConverterErr_UnspecifiedError;
    }

    io_data->mNumberBuffers = 1;
    io_data->mBuffers[0].mData = (void*)a->in_ptr;
    io_data->mBuffers[0].mDataByteSize = (UInt32)a->in_len;
    io_data->mBuffers[0].mNumberChannels = (UInt32)a->channels;

    memset(&a->packet, 0, sizeof(a->packet));
    a->packet.mStartOffset = 0;
    a->packet.mVariableFramesInPacket = 0;
    a->packet.mDataByteSize = (UInt32)a->in_len;
    if (out_packets) *out_packets = &a->packet;

    /* AudioConverter 可能为填满输出缓冲再次回调；本接口一次只投一帧。 */
    a->in_len = 0;
    *io_number_packets = 1;
    return noErr;
}

static int aac_open_converter(SlaAacDecoder* a, const unsigned char* asc,
                              int asc_len)
{
    AudioStreamBasicDescription in_fmt;
    AudioStreamBasicDescription out_fmt;
    unsigned char esds[80];
    const unsigned char* cookie;
    UInt32 cookie_len;
    OSStatus status;

    if (!a || a->sample_rate <= 0 || a->channels <= 0) return 0;

    if (asc && asc_len >= 2)
    {
        if (asc_len > (int)sizeof(a->asc)) asc_len = (int)sizeof(a->asc);
        memcpy(a->asc, asc, (size_t)asc_len);
        a->asc_len = asc_len;
    }
    else if (a->asc_len < 2)
    {
        a->asc_len = aac_build_asc(a->sample_rate, a->channels, 2, a->asc);
    }

    memset(&in_fmt, 0, sizeof(in_fmt));
    in_fmt.mSampleRate = (Float64)a->sample_rate;
    in_fmt.mFormatID = kAudioFormatMPEG4AAC;
    in_fmt.mFormatFlags = kMPEG4Object_AAC_LC;
    in_fmt.mBytesPerPacket = 0;
    in_fmt.mFramesPerPacket = 1024;
    in_fmt.mBytesPerFrame = 0;
    in_fmt.mChannelsPerFrame = (UInt32)a->channels;
    in_fmt.mBitsPerChannel = 0;

    memset(&out_fmt, 0, sizeof(out_fmt));
    out_fmt.mSampleRate = (Float64)a->sample_rate;
    out_fmt.mFormatID = kAudioFormatLinearPCM;
    out_fmt.mFormatFlags = kLinearPCMFormatFlagIsSignedInteger |
                           kLinearPCMFormatFlagIsPacked;
    out_fmt.mBitsPerChannel = 16;
    out_fmt.mChannelsPerFrame = (UInt32)a->channels;
    out_fmt.mFramesPerPacket = 1;
    out_fmt.mBytesPerFrame = (UInt32)(a->channels * (int)sizeof(short));
    out_fmt.mBytesPerPacket = out_fmt.mBytesPerFrame;

    status = AudioConverterNew(&in_fmt, &out_fmt, &a->converter);
    if (status != noErr)
    {
        sla_set_error_detail(SLA_E_UNSUPPORTED,
                             "coreaudio-aac: AudioConverterNew=%d", (int)status);
        return 0;
    }

    if (a->asc_len > 1 && a->asc[0] == 0x03)
    {
        /* 调用方已给完整 ESDS（极少路径）。 */
        cookie = a->asc;
        cookie_len = (UInt32)a->asc_len;
    }
    else
    {
        int dsi_len = a->asc_len;
        int decoder_len = 15 + dsi_len;
        int es_len = 20 + dsi_len;
        memset(esds, 0, sizeof(esds));
        esds[0] = 0x03;
        esds[1] = (unsigned char)es_len;
        esds[5] = 0x04;
        esds[6] = (unsigned char)decoder_len;
        esds[7] = 0x40; /* Audio ISO/IEC 14496-3 */
        esds[8] = 0x14; /* AudioStream */
        esds[10] = 0x03;
        esds[20] = 0x05;
        esds[21] = (unsigned char)dsi_len;
        memcpy(esds + 22, a->asc, (size_t)dsi_len);
        cookie = esds;
        cookie_len = (UInt32)(22 + dsi_len);
    }

    status = AudioConverterSetProperty(a->converter,
                                       kAudioConverterDecompressionMagicCookie,
                                       cookie_len, cookie);
    if (status != noErr)
    {
        sla_set_error_detail(SLA_E_UNSUPPORTED,
                             "coreaudio-aac: cookie=%d", (int)status);
        return 0;
    }

    a->out_cap_frames = SLA_AAC_OUT_FRAMES;
    a->out_buf = (short*)malloc(a->out_cap_frames * (size_t)a->channels *
                                sizeof(short));
    if (!a->out_buf)
    {
        sla_set_error(SLA_E_MEMORY);
        return 0;
    }
    return 1;
}

void* sla_mf_aac_open(int sample_rate, int channels,
                      const unsigned char* asc, int asc_bytes,
                      int payload_adts)
{
    SlaAacDecoder* a;

    if (sample_rate <= 0 || sample_rate > SLA_MAX_SR ||
        channels <= 0 || channels > SLA_MAX_CH)
    {
        sla_set_error_detail(SLA_E_BAD_PARAM,
                             "coreaudio-aac: sr=%d ch=%d", sample_rate, channels);
        return NULL;
    }

    a = (SlaAacDecoder*)calloc(1, sizeof(*a));
    if (!a) { sla_set_error(SLA_E_MEMORY); return NULL; }
    a->sample_rate = sample_rate;
    a->channels = channels;
    a->adts_mode = payload_adts ? 1 : 0;

    if (!a->adts_mode && !aac_open_converter(a, asc, asc_bytes))
    {
        sla_mf_aac_close(a);
        return NULL;
    }
    return a;
}

int sla_mf_aac_push(void* mft, const unsigned char* frame, int frame_bytes)
{
    SlaAacDecoder* a = (SlaAacDecoder*)mft;
    const unsigned char* payload = frame;
    int payload_bytes = frame_bytes;
    AudioBufferList buffers;
    UInt32 output_frames;
    OSStatus status;

    if (!a || !frame || frame_bytes <= 0) return 0;

    if (a->adts_mode)
    {
        int header_bytes = 0;
        int sr = 0, ch = 0, object_type = 0;
        if (!aac_adts_info(frame, frame_bytes, &header_bytes, &sr, &ch,
                           &object_type))
        {
            sla_set_error_detail(SLA_E_DECODE, "coreaudio-aac: bad ADTS frame");
            return 0;
        }
        payload = frame + header_bytes;
        payload_bytes = frame_bytes - header_bytes;

        if (!a->converter)
        {
            unsigned char asc[8];
            int asc_len = aac_build_asc(sr, ch, object_type, asc);
            a->sample_rate = sr;
            a->channels = ch;
            if (!aac_open_converter(a, asc, asc_len)) return 0;
        }
    }

    if (!a->converter || payload_bytes <= 0) return 0;

    a->in_ptr = payload;
    a->in_len = (size_t)payload_bytes;
    output_frames = (UInt32)a->out_cap_frames;

    memset(&buffers, 0, sizeof(buffers));
    buffers.mNumberBuffers = 1;
    buffers.mBuffers[0].mNumberChannels = (UInt32)a->channels;
    buffers.mBuffers[0].mDataByteSize = (UInt32)(a->out_cap_frames *
                                                 (size_t)a->channels *
                                                 sizeof(short));
    buffers.mBuffers[0].mData = a->out_buf;

    status = AudioConverterFillComplexBuffer(a->converter, aac_input_proc, a,
                                             &output_frames, &buffers, NULL);
    a->in_ptr = NULL;
    a->in_len = 0;

    size_t produced_frames = (size_t)buffers.mBuffers[0].mDataByteSize /
                             ((size_t)a->channels * sizeof(short));
    if (status != noErr &&
        !(status == kAudioConverterErr_UnspecifiedError && produced_frames > 0))
    {
        sla_set_error_detail(SLA_E_DECODE,
                             "coreaudio-aac: FillComplexBuffer=%d", (int)status);
        return 0;
    }
    if (produced_frames == 0) return 1;

    return aac_append_pcm(a, a->out_buf, produced_frames * (size_t)a->channels);
}

int64_t sla_mf_aac_take(void* mft, short* dst, int64_t cap_frames)
{
    SlaAacDecoder* a = (SlaAacDecoder*)mft;
    size_t available_frames;
    size_t take_frames;
    size_t remain_elements;

    if (!a || !dst || cap_frames <= 0 || a->channels <= 0) return 0;
    available_frames = a->pcm_len / (size_t)a->channels;
    take_frames = available_frames < (size_t)cap_frames
                      ? available_frames : (size_t)cap_frames;
    if (take_frames == 0) return 0;

    memcpy(dst, a->pcm, take_frames * (size_t)a->channels * sizeof(short));
    remain_elements = a->pcm_len - take_frames * (size_t)a->channels;
    if (remain_elements)
        memmove(a->pcm, a->pcm + take_frames * (size_t)a->channels,
                remain_elements * sizeof(short));
    a->pcm_len = remain_elements;
    return (int64_t)take_frames;
}

int sla_mf_aac_drain(void* mft)
{
    (void)mft;
    return 1;
}

void sla_mf_aac_close(void* mft)
{
    SlaAacDecoder* a = (SlaAacDecoder*)mft;
    if (!a) return;
    if (a->converter) AudioConverterDispose(a->converter);
    free(a->out_buf);
    free(a->pcm);
    free(a);
}

int sla_mf_available(void)
{
    return 1;
}

#else  /* 非 Apple POSIX：无系统 AAC 后端，保持不可用语义 */

void* sla_mf_aac_open(int sample_rate, int channels,
                      const unsigned char* asc, int asc_bytes,
                      int payload_adts)
{
    (void)sample_rate; (void)channels; (void)asc; (void)asc_bytes; (void)payload_adts;
    return NULL;
}

int sla_mf_aac_push(void* mft, const unsigned char* frame, int frame_bytes)
{
    (void)mft; (void)frame; (void)frame_bytes;
    return 0;
}

int64_t sla_mf_aac_take(void* mft, short* dst, int64_t cap_frames)
{
    (void)mft; (void)dst; (void)cap_frames;
    return 0;
}

int sla_mf_aac_drain(void* mft)
{
    (void)mft;
    return 0;
}

void sla_mf_aac_close(void* mft)
{
    (void)mft;
}

int sla_mf_available(void)
{
    return 0;
}

#endif
