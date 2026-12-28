/* =========================================================================
 * sl_audio_wave_stub_posix.c —— waveOut 播放内核的 POSIX（mac/linux）占位实现
 * （2026-12-27 mac 适配）。sl_audio.c 无条件引用 sla_wave_* 符号，但 waveOut
 * 是 Windows winmm 系统组件（Codec/sl_audio_wave.c 不可编入 POSIX）——这里
 * 提供"恒不可用"语义的占位（与 sl_audio_mf_stub_web.c 同款先例）：
 * open 返回 NULL（SLA_E_NO_DEVICE）/ device_available 返回 0，播放路径按
 * 既有错误链优雅降级（SL 侧 lastErrorText 可见），wav/mp3 解码不受影响。
 * 后续如需 mac 真实播放，可在本位替换为 CoreAudio/AudioUnit 实现。
 * ========================================================================= */
#include <stdint.h>
#include "../sl_audio_internal.h"

struct SlaWaveOut
{
    int used;   /* 恒 0：本占位不分配真实设备 */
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
