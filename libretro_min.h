// Minimal subset of libretro.h (enough to host a core such as PCSX ReARMed)
#ifndef LIBRETRO_MIN_H
#define LIBRETRO_MIN_H
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#define RETRO_DEVICE_JOYPAD 1
#ifndef RETRO_DEVICE_ANALOG
#define RETRO_DEVICE_ANALOG 5
#endif
enum { RETRO_PAD_B=0, RETRO_PAD_Y=1, RETRO_PAD_SELECT=2, RETRO_PAD_START=3,
       RETRO_PAD_UP=4, RETRO_PAD_DOWN=5, RETRO_PAD_LEFT=6, RETRO_PAD_RIGHT=7,
       RETRO_PAD_A=8, RETRO_PAD_X=9, RETRO_PAD_L=10, RETRO_PAD_R=11 };

#define RETRO_ENVIRONMENT_GET_CAN_DUPE         3
#define RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY 9
#define RETRO_ENVIRONMENT_SET_PIXEL_FORMAT     10
#define RETRO_ENVIRONMENT_GET_VARIABLE         15
#define RETRO_ENVIRONMENT_SET_VARIABLES        16
#define RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE  17
#define RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY   31
#define RETRO_ENVIRONMENT_SET_GEOMETRY         37
#define RETRO_PIXEL_FORMAT_RGB565 2
#define RETRO_MEMORY_SAVE_RAM 0

struct retro_system_info { const char *library_name; const char *library_version;
    const char *valid_extensions; bool need_fullpath; bool block_extract; };
struct retro_game_geometry { unsigned base_width, base_height, max_width, max_height; float aspect_ratio; };
struct retro_system_timing { double fps; double sample_rate; };
struct retro_system_av_info { struct retro_game_geometry geometry; struct retro_system_timing timing; };
struct retro_game_info { const char *path; const void *data; size_t size; const char *meta; };
struct retro_variable { const char *key; const char *value; };

typedef bool (*retro_environment_t)(unsigned cmd, void *data);
typedef void (*retro_video_refresh_t)(const void *data, unsigned w, unsigned h, size_t pitch);
typedef void (*retro_audio_sample_t)(int16_t l, int16_t r);
typedef size_t (*retro_audio_sample_batch_t)(const int16_t *data, size_t frames);
typedef void (*retro_input_poll_t)(void);
typedef int16_t (*retro_input_state_t)(unsigned port, unsigned device, unsigned index, unsigned id);
#endif
