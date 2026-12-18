/* All native allocations and device control run outside the audio callbacks. */
#define MINIAUDIO_IMPLEMENTATION
#include <miniaudio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#if MA_VERSION_MAJOR != 0 || MA_VERSION_MINOR != 11 || MA_VERSION_REVISION != 26
#error CBSS audio requires miniaudio 0.11.26
#endif

typedef struct {
    ma_engine engine;
    ma_context *silent_context;
    ma_sound_group groups[2];
} cbss_mixer;

typedef struct {
    ma_sound sound;
    ma_audio_buffer buffer;
    int owns_buffer;
} cbss_voice;

const char *cbss_audio_error(int code) {
    return ma_result_description((ma_result)code);
}

static void release_mixer(cbss_mixer *m) {
    if (m->silent_context) {
        ma_context_uninit(m->silent_context);
        free(m->silent_context);
    }
    free(m);
}

int cbss_mixer_open(void **out, int output, int rate) {
    const int live = output != 0;
    cbss_mixer *m = calloc(1, sizeof(*m));
    if (!m) return MA_OUT_OF_MEMORY;
    ma_engine_config cfg = ma_engine_config_init();
    cfg.channels = 2;
    cfg.sampleRate = rate;
    cfg.noDevice = !live;
    cfg.noAutoStart = MA_TRUE;
    if (output == 2) {
        const ma_backend backend = ma_backend_null;
        ma_context *context = calloc(1, sizeof(*context));
        if (!context) { free(m); return MA_OUT_OF_MEMORY; }
        ma_result init = ma_context_init(&backend, 1, NULL, context);
        if (init != MA_SUCCESS) { free(context); free(m); return init; }
        cfg.pContext = m->silent_context = context;
    }
    ma_result err = ma_engine_init(&cfg, &m->engine);
    if (err != MA_SUCCESS) { release_mixer(m); return err; }
    int count = 0;
    if (output == 1 && ma_engine_get_device(&m->engine)->pContext->backend == ma_backend_null) {
        err = MA_NO_DEVICE;
        goto fail;
    }
    for (; count < 2; ++count) {
        err = ma_sound_group_init(&m->engine, MA_SOUND_FLAG_NO_SPATIALIZATION | MA_SOUND_FLAG_NO_PITCH,
                                  NULL, &m->groups[count]);
        if (err != MA_SUCCESS) goto fail;
    }
    if (live) {
        err = ma_engine_start(&m->engine);
        if (err != MA_SUCCESS) goto fail;
    }
    *out = m;
    return MA_SUCCESS;
fail:
    while (count) ma_sound_group_uninit(&m->groups[--count]);
    ma_engine_uninit(&m->engine);
    release_mixer(m);
    return err;
}

void cbss_mixer_close(cbss_mixer *m) {
    ma_sound_group_uninit(&m->groups[1]);
    ma_sound_group_uninit(&m->groups[0]);
    ma_engine_uninit(&m->engine);
    release_mixer(m);
}

int cbss_mixer_suspend(cbss_mixer *m, int suspend) {
    return suspend ? ma_engine_stop(&m->engine) : ma_engine_start(&m->engine);
}

int cbss_mixer_running(cbss_mixer *m) {
    ma_device *device = ma_engine_get_device(&m->engine);
    return device == NULL || ma_device_is_started(device);
}

uint64_t cbss_mixer_clock(cbss_mixer *m) {
    return ma_engine_get_time_in_pcm_frames(&m->engine);
}

int cbss_mixer_render(cbss_mixer *m, float *dst, uint64_t frames) {
    return ma_engine_read_pcm_frames(&m->engine, dst, frames, NULL);
}

void cbss_group_gain(cbss_mixer *m, int group, float volume) {
    ma_sound_group_set_volume(&m->groups[group], volume);
}

int cbss_voice_open(cbss_mixer *m, void **out, int group, const char *path,
                    int stream, const float *samples, uint64_t frames) {
    cbss_voice *v = calloc(1, sizeof(*v));
    if (!v) return MA_OUT_OF_MEMORY;
    ma_result err;
    if (path) {
        ma_uint32 flags = MA_SOUND_FLAG_NO_SPATIALIZATION | MA_SOUND_FLAG_NO_PITCH |
            (stream ? MA_SOUND_FLAG_STREAM : MA_SOUND_FLAG_DECODE);
        err = ma_sound_init_from_file(&m->engine, path, flags, &m->groups[group],
                                      NULL, &v->sound);
    } else {
        ma_audio_buffer_config cfg = ma_audio_buffer_config_init(
            ma_format_f32, 2, frames, samples, NULL);
        cfg.sampleRate = ma_engine_get_sample_rate(&m->engine);
        err = ma_audio_buffer_init_copy(&cfg, &v->buffer);
        if (err == MA_SUCCESS) {
            v->owns_buffer = 1;
            err = ma_sound_init_from_data_source(&m->engine, &v->buffer,
                MA_SOUND_FLAG_NO_SPATIALIZATION | MA_SOUND_FLAG_NO_PITCH, &m->groups[group], &v->sound);
        }
    }
    if (err != MA_SUCCESS) {
        if (v->owns_buffer) ma_audio_buffer_uninit(&v->buffer);
        free(v);
        return err;
    }
    *out = v;
    return MA_SUCCESS;
}

void cbss_voice_close(cbss_voice *v) {
    ma_sound_uninit(&v->sound);
    if (v->owns_buffer) ma_audio_buffer_uninit(&v->buffer);
    free(v);
}

int cbss_voice_play(cbss_voice *v, uint64_t frame, int loop) {
    ma_sound_set_looping(&v->sound, loop);
    ma_sound_set_start_time_in_pcm_frames(&v->sound, frame);
    return ma_sound_start(&v->sound);
}

int cbss_voice_pause(cbss_voice *v) { return ma_sound_stop(&v->sound); }
int cbss_voice_seek(cbss_voice *v, uint64_t frame) {
    return ma_sound_seek_to_pcm_frame(&v->sound, frame);
}
int cbss_voice_playing(cbss_voice *v) { return ma_sound_is_playing(&v->sound); }
int cbss_voice_ended(cbss_voice *v) { return ma_sound_at_end(&v->sound); }
void cbss_voice_gain(cbss_voice *v, float gain) { ma_sound_set_volume(&v->sound, gain); }
void cbss_voice_pan(cbss_voice *v, float pan) { ma_sound_set_pan(&v->sound, pan); }
void cbss_voice_position(cbss_voice *v, int enabled, float x, float y, float z) {
    ma_sound_set_position(&v->sound, x, y, z);
    ma_sound_set_spatialization_enabled(&v->sound, enabled);
}

/* Single producer in miniaudio, single consumer on the application thread. */
typedef struct {
    ma_device device;
    ma_pcm_rb ring;
    uint64_t dropped;
} cbss_capture;

static void capture_pcm(ma_device *device, void *out, const void *input, ma_uint32 frames) {
    cbss_capture *c = device->pUserData;
    const float *src = input;
    (void)out;
    while (frames && src) {
        void *dst;
        ma_uint32 n = frames;
        if (ma_pcm_rb_acquire_write(&c->ring, &n, &dst) != MA_SUCCESS || !n) break;
        memcpy(dst, src, n * sizeof(float));
        ma_pcm_rb_commit_write(&c->ring, n);
        frames -= n;
        src += n;
    }
    if (frames) __atomic_fetch_add(&c->dropped, frames, __ATOMIC_RELAXED);
}

int cbss_capture_open(void **out, int rate, int capacity, int silent) {
    cbss_capture *c = calloc(1, sizeof(*c));
    if (!c) return MA_OUT_OF_MEMORY;
    ma_result err = ma_pcm_rb_init(ma_format_f32, 1, capacity, NULL, NULL, &c->ring);
    if (err != MA_SUCCESS) { free(c); return err; }
    ma_device_config config = ma_device_config_init(ma_device_type_capture);
    config.capture.format = ma_format_f32;
    config.capture.channels = 1;
    config.sampleRate = rate;
    config.dataCallback = capture_pcm;
    config.pUserData = c;
    const ma_backend backend = ma_backend_null;
    err = silent ? ma_device_init_ex(&backend, 1, NULL, &config, &c->device)
                 : ma_device_init(NULL, &config, &c->device);
    if (err == MA_SUCCESS) {
        if (!silent && c->device.pContext->backend == ma_backend_null) err = MA_NO_DEVICE;
        else err = ma_device_start(&c->device);
        if (err == MA_SUCCESS) { *out = c; return MA_SUCCESS; }
        ma_device_uninit(&c->device);
    }
    ma_pcm_rb_uninit(&c->ring);
    free(c);
    return err;
}

int cbss_capture_running(cbss_capture *c) { return ma_device_is_started(&c->device); }
uint64_t cbss_capture_dropped(cbss_capture *c) {
    return __atomic_load_n(&c->dropped, __ATOMIC_RELAXED);
}

int cbss_capture_read(cbss_capture *c, float *dst, int limit) {
    int copied = 0;
    while (copied < limit) {
        void *src;
        ma_uint32 n = limit - copied;
        if (ma_pcm_rb_acquire_read(&c->ring, &n, &src) != MA_SUCCESS || !n) break;
        memcpy(dst + copied, src, n * sizeof(float));
        ma_pcm_rb_commit_read(&c->ring, n);
        copied += n;
    }
    return copied;
}

void cbss_capture_close(cbss_capture *c) {
    ma_device_uninit(&c->device);
    ma_pcm_rb_uninit(&c->ring);
    free(c);
}
