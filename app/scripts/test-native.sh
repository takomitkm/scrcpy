#!/usr/bin/env bash
#
# Build and run the native app/tests using stub SDL3/FFmpeg headers.
#
# The test units listed in app/meson.build only pull SDL/FFmpeg through
# util/log.c (SDL log wrappers) and compat.h (version macros), so compiling
# them against minimal stub headers reproduces the same test binary as the
# meson build on a machine without SDL/FFmpeg development packages.
#
# Usage:
#   app/scripts/test-native.sh [test_name ...]
#
# With no arguments, run every test unit from app/meson.build that builds
# against the stub headers (see exclusions below).
#
# Requirements: bash, gcc with pthread.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/scrcpy-native-test.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

STUBS="$WORK_DIR/stubs"
BIN="$WORK_DIR/bin"
mkdir -p "$STUBS/SDL3" "$STUBS/libavcodec" "$STUBS/libavformat" "$STUBS/libavutil" "$BIN"

# Minimal config.h equivalent to a Linux desktop meson configuration
# (non-portable build, optional features off, glibc function checks on).
cat > "$STUBS/config.h" <<'EOF'
#ifndef SC_CONFIG_H
#define SC_CONFIG_H
#define SCRCPY_VERSION "test"
#define PREFIX "/usr/local"
#define DEFAULT_LOCAL_PORT_RANGE_FIRST 27183
#define DEFAULT_LOCAL_PORT_RANGE_LAST 27199
#define HAVE_STRDUP 1
#define HAVE_ASPRINTF 1
#define HAVE_VASPRINTF 1
#define HAVE_NRAND48 1
#define HAVE_JRAND48 1
#define HAVE_REALLOCARRAY 1
#define HAVE_SOCK_CLOEXEC 1
#endif
EOF

# Only the version macros / log declarations used by compat.h and util/log.c
# are needed to compile and run the test units.  (Real SDL3/SDL_version.h
# includes SDL_stdinc.h, which brings <string.h> — mirrored here.)
cat > "$STUBS/SDL3/SDL_version.h" <<'EOF'
#ifndef SDL_VERSION_H_STUB
#define SDL_VERSION_H_STUB
#include <string.h>
#define SDL_MAJOR_VERSION 3
#define SDL_MINOR_VERSION 2
#define SDL_PATCHLEVEL 0
#define SDL_VERSIONNUM(major, minor, patch) (((major) * 1000000) + ((minor) * 1000) + (patch))
#endif
EOF

cat > "$STUBS/SDL3/SDL_log.h" <<'EOF'
#ifndef SDL_LOG_H_STUB
#define SDL_LOG_H_STUB
#include <stdarg.h>
#include <string.h>
typedef enum {
    SDL_LOG_CATEGORY_APPLICATION = 0,
    SDL_LOG_CATEGORY_CUSTOM = 50,
} SDL_LogCategory;
typedef enum {
    SDL_LOG_PRIORITY_VERBOSE = 1,
    SDL_LOG_PRIORITY_DEBUG,
    SDL_LOG_PRIORITY_INFO,
    SDL_LOG_PRIORITY_WARN,
    SDL_LOG_PRIORITY_ERROR,
    SDL_LOG_PRIORITY_CRITICAL,
    SDL_NUM_LOG_PRIORITIES,
    SDL_LOG_PRIORITY_COUNT = SDL_NUM_LOG_PRIORITIES,
} SDL_LogPriority;
typedef void (*SDL_LogOutputFunction)(void *userdata, int category, SDL_LogPriority priority, const char *message);
#define SDLCALL
#define SDL_LogVerbose(...) ((void) 0)
#define SDL_LogDebug(...) ((void) 0)
#define SDL_LogInfo(...) ((void) 0)
#define SDL_LogWarn(...) ((void) 0)
#define SDL_LogError(...) ((void) 0)
void SDL_SetLogPriority(int category, SDL_LogPriority priority);
SDL_LogPriority SDL_GetLogPriority(int category);
void SDL_LogMessageV(int category, SDL_LogPriority priority, const char *fmt, va_list ap);
void SDL_SetLogOutputFunction(SDL_LogOutputFunction f, void *u);
#endif
EOF

cat > "$STUBS/libavcodec/version.h" <<'EOF'
#ifndef VERSION_H_STUB
#define VERSION_H_STUB
#define LIBAVCODEC_VERSION_MAJOR 61
#define LIBAVCODEC_VERSION_MINOR 3
#define LIBAVCODEC_VERSION_MICRO 100
#define LIBAVCODEC_VERSION_INT ((LIBAVCODEC_VERSION_MAJOR << 16) | (LIBAVCODEC_VERSION_MINOR << 8) | LIBAVCODEC_VERSION_MICRO)
#define AV_VERSION_MAJOR(a) ((a) >> 16)
#define AV_VERSION_MINOR(a) (((a) & 0x00FF00) >> 8)
#define AV_VERSION_MICRO(a) ((a) & 0xFF)
#define AV_VERSION_INT(a, b, c) (((a) << 16) | ((b) << 8) | (c))
#endif
EOF
cp "$STUBS/libavcodec/version.h" "$STUBS/libavformat/version.h"
cp "$STUBS/libavcodec/version.h" "$STUBS/libavutil/version.h"

cat > "$STUBS/libavutil/log.h" <<'EOF'
#ifndef AV_LOG_H_STUB
#define AV_LOG_H_STUB
#include <stdarg.h>
#define AV_LOG_QUIET -8
#define AV_LOG_PANIC 0
#define AV_LOG_FATAL 8
#define AV_LOG_ERROR 16
#define AV_LOG_WARNING 24
#define AV_LOG_INFO 32
#define AV_LOG_VERBOSE 40
#define AV_LOG_DEBUG 48
#define AV_LOG_TRACE 56
void av_log_set_callback(void (*callback)(void *, int, const char *, va_list));
#endif
EOF

# Test units, mirroring app/meson.build (paths relative to app/).
# test_timeout is excluded: it needs the real SDL thread API (util/thread.c);
# it runs under the proper meson build (release/test_client.sh in CI).
declare -A UNITS=(
    [test_cli]="tests/test_cli.c src/cli.c src/options.c src/util/log.c src/util/net.c src/util/str.c src/util/strbuf.c src/util/term.c"
    [test_command_windows]="tests/test_command_windows.c src/util/command.c src/util/str.c src/util/strbuf.c"
    [test_orientation]="tests/test_orientation.c src/options.c"
    [test_adb_parser]="tests/test_adb_parser.c src/adb/adb_device.c src/adb/adb_parser.c src/util/str.c src/util/strbuf.c"
    [test_binary]="tests/test_binary.c"
    [test_audiobuf]="tests/test_audiobuf.c src/util/audiobuf.c src/util/memory.c"
    [test_str]="tests/test_str.c src/util/str.c src/util/strbuf.c"
    [test_strbuf]="tests/test_strbuf.c src/util/strbuf.c"
    [test_control_msg_serialize]="tests/test_control_msg_serialize.c src/control_msg.c src/util/str.c src/util/strbuf.c"
    [test_device_msg_deserialize]="tests/test_device_msg_deserialize.c src/device_msg.c"
    [test_vecdeque]="tests/test_vecdeque.c src/util/memory.c"
    [test_vector]="tests/test_vector.c"
    [test_timeout]="tests/test_timeout.c src/util/timeout.c src/util/thread.c src/util/tick.c"
)

ALL_TESTS=(test_cli test_command_windows test_orientation test_adb_parser
           test_binary test_audiobuf test_str test_strbuf
           test_control_msg_serialize test_device_msg_deserialize test_vecdeque
           test_vector)

targets=("$@")
if (( ${#targets[@]} == 0 )); then
    targets=("${ALL_TESTS[@]}")
fi

# No-op implementations for the SDL/FFmpeg log wrappers referenced by
# app/src/util/log.c (which the tests link but barely exercise).
cat > "$STUBS/stubs.c" <<'EOF'
#include <stdarg.h>

static int stub_log_priority = 3; /* SDL_LOG_PRIORITY_INFO */

void SDL_SetLogPriority(int category, int priority) { (void) category; (void) priority; }
int SDL_GetLogPriority(int category) { (void) category; return stub_log_priority; }
void SDL_LogMessageV(int category, int priority, const char *fmt, va_list ap) {
    (void) category; (void) priority; (void) fmt; (void) ap;
}
void SDL_SetLogOutputFunction(void *f, void *u) { (void) f; (void) u; }
void av_log_set_callback(void (*callback)(void *, int, const char *, va_list)) { (void) callback; }
EOF

fail=0
for t in "${targets[@]}"; do
    unit="${UNITS[$t]:-}"
    if [[ -z "$unit" ]]; then
        echo "unknown test: $t" >&2
        exit 2
    fi
    srcs=("$APP_DIR/src/compat.c" "$STUBS/stubs.c")
    for part in $unit; do
        srcs+=("$APP_DIR/$part")
    done
    # shellcheck disable=SC2086
    if ! gcc -O1 -g -std=c11 -D_GNU_SOURCE -D_POSIX_C_SOURCE=200809L -D_XOPEN_SOURCE=700 -DSC_TEST \
             -I"$STUBS" -I"$APP_DIR/src" \
             -Wall -Wextra \
             -pthread -o "$BIN/$t" "${srcs[@]}" 2> "$BIN/$t.log"; then
        echo "BUILD FAIL: $t"
        cat "$BIN/$t.log"
        fail=1
        continue
    fi
    if "$BIN/$t" > "$BIN/$t.out" 2>&1; then
        echo "PASS: $t"
    else
        echo "FAIL: $t"
        cat "$BIN/$t.out"
        fail=1
    fi
done

exit "$fail"
