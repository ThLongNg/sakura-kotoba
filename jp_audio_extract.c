#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <dlfcn.h>
#include <time.h>

typedef struct mpv_handle mpv_handle;

typedef struct {
    int event_id;
    int error;
    unsigned long long reply_userdata;
    void *data;
} mpv_event;

enum {
    MPV_EVENT_NONE = 0,
    MPV_EVENT_SHUTDOWN = 1,
    MPV_EVENT_END_FILE = 7,
    MPV_EVENT_FILE_LOADED = 8
};

enum {
    MPV_FORMAT_DOUBLE = 5
};

int main(int argc, char **argv) {
    int duration_mode = (argc >= 3 && strcmp(argv[1], "--duration") == 0);
    if (!duration_mode && argc < 5) {
        fprintf(stderr, "Usage:\n  %s --duration <input_path>\n  %s <input_path> <start_sec> <length_sec> <out_wav> [aid]\n", argv[0], argv[0]);
        return 2;
    }

    void *h = dlopen("/Applications/IINA.app/Contents/Frameworks/libmpv.2.dylib", RTLD_NOW);
    if (!h) {
        fprintf(stderr, "Failed to load libmpv: %s\n", dlerror());
        return 3;
    }

    mpv_handle* (*mpv_create)(void) = dlsym(h, "mpv_create");
    int (*mpv_set_option_string)(mpv_handle*, const char*, const char*) = dlsym(h, "mpv_set_option_string");
    int (*mpv_initialize)(mpv_handle*) = dlsym(h, "mpv_initialize");
    int (*mpv_command)(mpv_handle*, const char**) = dlsym(h, "mpv_command");
    mpv_event* (*mpv_wait_event)(mpv_handle*, double) = dlsym(h, "mpv_wait_event");
    int (*mpv_get_property)(mpv_handle*, const char*, int, void*) = dlsym(h, "mpv_get_property");
    void (*mpv_terminate_destroy)(mpv_handle*) = dlsym(h, "mpv_terminate_destroy");

    if (!mpv_create || !mpv_set_option_string || !mpv_initialize || !mpv_command || !mpv_wait_event || !mpv_terminate_destroy) {
        fprintf(stderr, "Missing libmpv symbols\n");
        return 4;
    }

    mpv_handle *ctx = mpv_create();
    if (!ctx) {
        fprintf(stderr, "mpv_create failed\n");
        return 5;
    }

    mpv_set_option_string(ctx, "config", "no");
    mpv_set_option_string(ctx, "terminal", "no");
    mpv_set_option_string(ctx, "msg-level", "all=no");
    mpv_set_option_string(ctx, "vo", "null");
    mpv_set_option_string(ctx, "vid", "no");
    mpv_set_option_string(ctx, "sid", "no");

    if (duration_mode) {
        const char *input_path = argv[2];
        mpv_set_option_string(ctx, "ao", "null");
        mpv_set_option_string(ctx, "pause", "yes");
        if (mpv_initialize(ctx) < 0) {
            mpv_terminate_destroy(ctx);
            return 6;
        }
        const char *cmd[] = { "loadfile", input_path, NULL };
        if (mpv_command(ctx, cmd) < 0) {
            mpv_terminate_destroy(ctx);
            return 7;
        }
        double dur = 0.0;
        time_t t0 = time(NULL);
        while (time(NULL) - t0 < 15) {
            mpv_event *ev = mpv_wait_event(ctx, 1.0);
            if (!ev) break;
            if (ev->event_id == MPV_EVENT_FILE_LOADED) {
                if (mpv_get_property) {
                    mpv_get_property(ctx, "duration", MPV_FORMAT_DOUBLE, &dur);
                }
                break;
            }
            if (ev->event_id == MPV_EVENT_END_FILE || ev->event_id == MPV_EVENT_SHUTDOWN) {
                break;
            }
        }
        mpv_terminate_destroy(ctx);
        printf("%.2f\n", dur);
        return dur > 0.0 ? 0 : 9;
    }

    const char *input_path = argv[1];
    const char *start_sec = argv[2];
    const char *length_sec = argv[3];
    const char *out_wav = argv[4];
    const char *aid = (argc >= 6 && argv[5][0] != '\0') ? argv[5] : NULL;

    mpv_set_option_string(ctx, "ao", "pcm");
    mpv_set_option_string(ctx, "ao-pcm-file", out_wav);
    mpv_set_option_string(ctx, "ao-pcm-waveheader", "yes");
    mpv_set_option_string(ctx, "ao-pcm-append", "no");
    mpv_set_option_string(ctx, "audio-channels", "mono");
    mpv_set_option_string(ctx, "audio-samplerate", "16000");
    mpv_set_option_string(ctx, "audio-format", "s16");
    mpv_set_option_string(ctx, "untimed", "yes");
    mpv_set_option_string(ctx, "hr-seek", "yes");
    mpv_set_option_string(ctx, "start", start_sec);
    mpv_set_option_string(ctx, "length", length_sec);
    if (aid && strcmp(aid, "auto") != 0 && strcmp(aid, "0") != 0) {
        mpv_set_option_string(ctx, "aid", aid);
    }

    if (mpv_initialize(ctx) < 0) {
        fprintf(stderr, "mpv_initialize failed\n");
        mpv_terminate_destroy(ctx);
        return 6;
    }

    const char *cmd[] = { "loadfile", input_path, NULL };
    if (mpv_command(ctx, cmd) < 0) {
        fprintf(stderr, "loadfile failed\n");
        mpv_terminate_destroy(ctx);
        return 7;
    }

    time_t t0 = time(NULL);
    int exit_code = 0;
    while (1) {
        mpv_event *ev = mpv_wait_event(ctx, 2.0);
        if (!ev) break;
        if (ev->event_id == MPV_EVENT_END_FILE || ev->event_id == MPV_EVENT_SHUTDOWN) {
            break;
        }
        if (time(NULL) - t0 > 45) {
            fprintf(stderr, "Timeout extracting audio\n");
            exit_code = 8;
            break;
        }
    }

    mpv_terminate_destroy(ctx);
    return exit_code;
}
