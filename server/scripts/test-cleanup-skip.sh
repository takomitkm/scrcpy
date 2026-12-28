#!/usr/bin/env bash
#
# Reproducible JVM test harness for selective cleanup (--no-cleanup=<names>).
#
# Compiles the real Options.java and CleanUp.java against minimal Android
# stubs, so it can run without an Android SDK. It checks:
#   - Options.parse() handling of cleanup_skip_mask
#   - CleanUp.main() cleanup operations against every skip-mask combination
#   - unlinkSelf() behavior for the server-binary bit
#
# Usage:
#   server/scripts/test-cleanup-skip.sh
#
# Requirements: bash, javac, java (JDK 8+).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVER_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
JAVA_SRC="$SERVER_DIR/src/main/java"

VERSION_NAME="$(
    sed -n 's/.*versionName "\(.*\)".*/\1/p' "$SERVER_DIR/build.gradle" | head -n 1
)"
if [[ -z "$VERSION_NAME" ]]; then
    echo "ERROR: could not read versionName from $SERVER_DIR/build.gradle" >&2
    exit 1
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/scrcpy-cleanup-test.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

STUB_SRC="$WORK_DIR/src"
CLASSES="$WORK_DIR/classes"
mkdir -p "$STUB_SRC" "$CLASSES"

write_stub() {
    local path="$STUB_SRC/$1"
    mkdir -p "$(dirname "$path")"
    cat > "$path"
}

write_stub "com/genymobile/scrcpy/BuildConfig.java" <<EOF
package com.genymobile.scrcpy;

public final class BuildConfig {
    public static final String VERSION_NAME = "$VERSION_NAME";
}
EOF

write_stub "com/genymobile/scrcpy/audio/AudioCodec.java" <<'EOF'
package com.genymobile.scrcpy.audio;

public enum AudioCodec {
    OPUS("opus"), AAC("aac"), FLAC("flac"), RAW("raw");

    private final String name;

    AudioCodec(String name) {
        this.name = name;
    }

    public static AudioCodec findByName(String name) {
        for (AudioCodec codec : values()) {
            if (codec.name.equals(name)) {
                return codec;
            }
        }
        return null;
    }
}
EOF

write_stub "com/genymobile/scrcpy/audio/AudioSource.java" <<'EOF'
package com.genymobile.scrcpy.audio;

public enum AudioSource {
    OUTPUT("output");

    private final String name;

    AudioSource(String name) {
        this.name = name;
    }

    public static AudioSource findByName(String name) {
        for (AudioSource source : values()) {
            if (source.name.equals(name)) {
                return source;
            }
        }
        return null;
    }
}
EOF

write_stub "com/genymobile/scrcpy/model/CodecOption.java" <<'EOF'
package com.genymobile.scrcpy.model;

import java.util.ArrayList;
import java.util.List;

public class CodecOption {
    public static List<CodecOption> parse(String codecOptions) {
        return new ArrayList<>();
    }
}
EOF

write_stub "com/genymobile/scrcpy/model/NewDisplay.java" <<'EOF'
package com.genymobile.scrcpy.model;

public final class NewDisplay {
    public NewDisplay() {
    }

    public NewDisplay(Size size, int dpi) {
    }
}
EOF

write_stub "com/genymobile/scrcpy/model/Orientation.java" <<'EOF'
package com.genymobile.scrcpy.model;

public enum Orientation {
    Orient0("0"),
    Orient90("90"),
    Orient180("180"),
    Orient270("270"),
    Flip0("flip0"),
    Flip90("flip90"),
    Flip180("flip180"),
    Flip270("flip270");

    public enum Lock {
        Unlocked, LockedInitial, LockedValue,
    }

    private final String name;

    Orientation(String name) {
        this.name = name;
    }

    public static Orientation getByName(String name) {
        for (Orientation orientation : values()) {
            if (orientation.name.equals(name)) {
                return orientation;
            }
        }
        throw new IllegalArgumentException("Unknown orientation: " + name);
    }
}
EOF

write_stub "com/genymobile/scrcpy/model/Size.java" <<'EOF'
package com.genymobile.scrcpy.model;

public final class Size {
    public Size(int width, int height) {
    }
}
EOF

write_stub "com/genymobile/scrcpy/util/Ln.java" <<'EOF'
package com.genymobile.scrcpy.util;

public final class Ln {
    public enum Level {
        VERBOSE, DEBUG, INFO, WARN, ERROR
    }

    public static void i(String message) {
        System.err.println("I: " + message);
    }

    public static void w(String message) {
        System.err.println("W: " + message);
    }

    public static void e(String message, Throwable throwable) {
        System.err.println("E: " + message + (throwable != null ? ": " + throwable : ""));
    }
}
EOF

write_stub "com/genymobile/scrcpy/util/SettingsException.java" <<'EOF'
package com.genymobile.scrcpy.util;

public class SettingsException extends Exception {
    public SettingsException(String message) {
        super(message);
    }
}
EOF

write_stub "com/genymobile/scrcpy/util/Settings.java" <<'EOF'
package com.genymobile.scrcpy.util;

public final class Settings {
    public static final String TABLE_SYSTEM = "system";
    public static final String TABLE_SECURE = "secure";
    public static final String TABLE_GLOBAL = "global";

    public static String getAndPutValue(String table, String key, String value) throws SettingsException {
        putValue(table, key, value);
        return "0";
    }

    public static void putValue(String table, String key, String value) throws SettingsException {
        System.out.println("ACTION putValue " + table + " " + key + " " + value);
    }
}
EOF

write_stub "com/genymobile/scrcpy/device/Device.java" <<'EOF'
package com.genymobile.scrcpy.device;

public final class Device {
    public static final int DISPLAY_ID_NONE = -1;

    public static boolean isScreenOn(int displayId) {
        return Boolean.parseBoolean(System.getProperty("scrcpy.screen.on", "true"));
    }

    public static boolean setDisplayPower(int displayId, boolean on) {
        System.out.println("ACTION setDisplayPower " + displayId + " " + on);
        return true;
    }

    public static boolean powerOffScreen(int displayId) {
        System.out.println("ACTION powerOffScreen " + displayId);
        return true;
    }
}
EOF

write_stub "com/genymobile/scrcpy/wrappers/WindowManager.java" <<'EOF'
package com.genymobile.scrcpy.wrappers;

public final class WindowManager {
    public static final int DISPLAY_IME_POLICY_LOCAL = 0;
    public static final int DISPLAY_IME_POLICY_FALLBACK_DISPLAY = 1;
    public static final int DISPLAY_IME_POLICY_HIDE = 2;

    public int getDisplayImePolicy(int displayId) {
        return DISPLAY_IME_POLICY_LOCAL;
    }

    public void setDisplayImePolicy(int displayId, int displayImePolicy) {
        System.out.println("ACTION setDisplayImePolicy " + displayId + " " + displayImePolicy);
    }
}
EOF

write_stub "com/genymobile/scrcpy/wrappers/ServiceManager.java" <<'EOF'
package com.genymobile.scrcpy.wrappers;

public final class ServiceManager {
    private static final WindowManager WINDOW_MANAGER = new WindowManager();

    public static WindowManager getWindowManager() {
        return WINDOW_MANAGER;
    }
}
EOF

write_stub "com/genymobile/scrcpy/video/CameraAspectRatio.java" <<'EOF'
package com.genymobile.scrcpy.video;

public final class CameraAspectRatio {
    public static CameraAspectRatio fromFloat(float ar) {
        return new CameraAspectRatio();
    }

    public static CameraAspectRatio fromFraction(int w, int h) {
        return new CameraAspectRatio();
    }

    public static CameraAspectRatio sensorAspectRatio() {
        return new CameraAspectRatio();
    }
}
EOF

write_stub "com/genymobile/scrcpy/video/CameraFacing.java" <<'EOF'
package com.genymobile.scrcpy.video;

public enum CameraFacing {
    FRONT("front"), BACK("back"), EXTERNAL("external");

    private final String name;

    CameraFacing(String name) {
        this.name = name;
    }

    public static CameraFacing findByName(String name) {
        for (CameraFacing facing : values()) {
            if (facing.name.equals(name)) {
                return facing;
            }
        }
        return null;
    }
}
EOF

write_stub "com/genymobile/scrcpy/video/VideoCodec.java" <<'EOF'
package com.genymobile.scrcpy.video;

public enum VideoCodec {
    H264("h264"), H265("h265"), AV1("av1"), VP8("vp8"), VP9("vp9");

    private final String name;

    VideoCodec(String name) {
        this.name = name;
    }

    public static VideoCodec findByName(String name) {
        for (VideoCodec codec : values()) {
            if (codec.name.equals(name)) {
                return codec;
            }
        }
        return null;
    }
}
EOF

write_stub "com/genymobile/scrcpy/video/VideoSource.java" <<'EOF'
package com.genymobile.scrcpy.video;

public enum VideoSource {
    DISPLAY("display"), CAMERA("camera");

    private final String name;

    VideoSource(String name) {
        this.name = name;
    }

    public static VideoSource findByName(String name) {
        for (VideoSource source : values()) {
            if (source.name.equals(name)) {
                return source;
            }
        }
        return null;
    }
}
EOF

write_stub "com/genymobile/scrcpy/Workarounds.java" <<'EOF'
package com.genymobile.scrcpy;

public final class Workarounds {
    public static void apply() {
    }
}
EOF

write_stub "com/genymobile/scrcpy/Server.java" <<'EOF'
package com.genymobile.scrcpy;

public final class Server {
    public static final String SERVER_PATH = System.getProperty("scrcpy.server.path", "/data/local/tmp/scrcpy-server.jar");
}
EOF

write_stub "android/graphics/Rect.java" <<'EOF'
package android.graphics;

public final class Rect {
    public Rect(int left, int top, int right, int bottom) {
    }
}
EOF

write_stub "android/util/Pair.java" <<'EOF'
package android.util;

public class Pair<F, S> {
    public final F first;
    public final S second;

    private Pair(F first, S second) {
        this.first = first;
        this.second = second;
    }

    public static <F, S> Pair<F, S> create(F first, S second) {
        return new Pair<>(first, second);
    }
}
EOF

write_stub "android/os/BatteryManager.java" <<'EOF'
package android.os;

public class BatteryManager {
    public static final int BATTERY_PLUGGED_AC = 1;
    public static final int BATTERY_PLUGGED_USB = 2;
    public static final int BATTERY_PLUGGED_WIRELESS = 4;
}
EOF

write_stub "android/os/Looper.java" <<'EOF'
package android.os;

public final class Looper {
    public static void prepareMainLooper() {
    }
}
EOF

write_stub "android/system/ErrnoException.java" <<'EOF'
package android.system;

public class ErrnoException extends Exception {
}
EOF

write_stub "android/system/Os.java" <<'EOF'
package android.system;

public final class Os {
    public static void setsid() throws ErrnoException {
    }
}
EOF

write_stub "Harness.java" <<'EOF'
import com.genymobile.scrcpy.BuildConfig;
import com.genymobile.scrcpy.CleanUp;
import com.genymobile.scrcpy.Options;

import java.util.Arrays;

public class Harness {
    private static int assertions;

    private static void check(boolean condition, String message) {
        assertions++;
        if (!condition) {
            throw new AssertionError(message);
        }
    }

    private static void checkEquals(int expected, int actual, String message) {
        check(expected == actual, message + " (expected " + expected + ", got " + actual + ")");
    }

    private static void expectThrows(Runnable action, String message) {
        assertions++;
        try {
            action.run();
        } catch (RuntimeException e) {
            return;
        }
        throw new AssertionError(message);
    }

    private static void testOptions() {
        checkEquals(1, Options.CLEANUP_SKIP_SCREEN_POWER, "screen-power bit");
        checkEquals(2, Options.CLEANUP_SKIP_STAY_AWAKE, "stay-awake bit");
        checkEquals(4, Options.CLEANUP_SKIP_SHOW_TOUCHES, "show-touches bit");
        checkEquals(8, Options.CLEANUP_SKIP_SCREEN_OFF_TIMEOUT, "screen-off-timeout bit");
        checkEquals(16, Options.CLEANUP_SKIP_DISPLAY_IME_POLICY, "display-ime-policy bit");
        checkEquals(32, Options.CLEANUP_SKIP_SERVER_BINARY, "server-binary bit");

        Options defaults = Options.parse(BuildConfig.VERSION_NAME);
        check(defaults.getCleanup(), "cleanup defaults to true");
        checkEquals(0, defaults.getCleanupSkipMask(), "default skip mask");

        for (int mask = 0; mask <= 0x3F; ++mask) {
            Options options = Options.parse(BuildConfig.VERSION_NAME, "cleanup_skip_mask=" + mask);
            check(options.getCleanup(), "selective cleanup keeps cleanup enabled");
            checkEquals(mask, options.getCleanupSkipMask(), "parsed skip mask");
        }

        expectThrows(() -> Options.parse(BuildConfig.VERSION_NAME, "cleanup_skip_mask=64"),
                "mask 64 must be rejected");
        expectThrows(() -> Options.parse(BuildConfig.VERSION_NAME, "cleanup_skip_mask=-1"),
                "negative mask must be rejected");
        expectThrows(() -> Options.parse(BuildConfig.VERSION_NAME, "cleanup_skip_mask=abc"),
                "non-numeric mask must be rejected");

        Options disabled = Options.parse(BuildConfig.VERSION_NAME, "cleanup=false");
        check(!disabled.getCleanup(), "cleanup=false disables cleanup");
        checkEquals(0, disabled.getCleanupSkipMask(), "cleanup=false keeps zero skip mask");
    }

    public static void main(String[] args) {
        if (args.length == 0) {
            throw new IllegalArgumentException("missing mode");
        }
        if ("options".equals(args[0])) {
            testOptions();
            System.out.println("OPTIONS PASS (" + assertions + " assertions)");
            return;
        }
        if ("cleanup".equals(args[0])) {
            CleanUp.main(Arrays.copyOfRange(args, 1, args.length));
            return;
        }
        throw new IllegalArgumentException("unknown mode: " + args[0]);
    }
}
EOF

echo "Compiling Options.java and CleanUp.java against stubs..."
find "$STUB_SRC" -name '*.java' | sort > "$WORK_DIR/sources.txt"
printf '%s\n' \
    "$JAVA_SRC/com/genymobile/scrcpy/Options.java" \
    "$JAVA_SRC/com/genymobile/scrcpy/CleanUp.java" >> "$WORK_DIR/sources.txt"

javac -encoding UTF-8 -d "$CLASSES" @"$WORK_DIR/sources.txt"

JAVA_CMD=java
if [[ -n "${JAVA_HOME:-}" && -x "$JAVA_HOME/bin/java" ]]; then
    JAVA_CMD="$JAVA_HOME/bin/java"
fi

passed=0
failed=0
total=0

report_case() {
    local name="$1"
    local ok="$2"
    local detail="${3:-}"
    total=$((total + 1))
    if [[ "$ok" == "1" ]]; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
        echo "FAIL: $name${detail:+ ($detail)}" >&2
    fi
}

# Run one CleanUp.main() scenario in a fresh JVM (main() calls System.exit()).
run_cleanup_case() {
    local name="$1"
    local expected_actions="$2"
    local expect_binary="$3" # "keep" or "remove"
    local stdin_data="$4"
    local screen_on="$5"
    shift 5

    local server_file="$WORK_DIR/scrcpy-server.jar"
    : > "$server_file"

    local output actual
    output="$(printf '%b' "$stdin_data" | "$JAVA_CMD" \
        -Dscrcpy.server.path="$server_file" \
        -Dscrcpy.screen.on="$screen_on" \
        -cp "$CLASSES" Harness cleanup "$@")"
    actual="$(printf '%s\n' "$output" | grep '^ACTION ' || true)"

    local expected
    expected="$(printf '%s' "$expected_actions")"

    if [[ "$actual" != "$expected" ]]; then
        report_case "$name" 0 "actions mismatch; expected=[$expected] actual=[$actual]"
        return
    fi

    if [[ "$expect_binary" == "keep" ]]; then
        if [[ ! -f "$server_file" ]]; then
            report_case "$name" 0 "server binary removed, expected kept"
            return
        fi
    else
        if [[ -f "$server_file" ]]; then
            report_case "$name" 0 "server binary kept, expected removed"
            return
        fi
    fi

    report_case "$name" 1
}

if options_output="$("$JAVA_CMD" -cp "$CLASSES" Harness options)"; then
    echo "$options_output"
    report_case "options.parse" 1
else
    echo "$options_output"
    report_case "options.parse" 0 "Options.parse assertions failed"
fi

# Matrix 1: every skip-mask value with all restorations active.
# displayId=2, restoreStayOn=1, disableShowTouches=true, restoreScreenOffTimeout=5000,
# restoreDisplayImePolicy=2, restoreDisplayPower=true (fed via stdin), screen on.
for mask in $(seq 0 63); do
    actions=()
    if (( (mask & 4) == 0 )); then
        actions+=("ACTION putValue system show_touches 0")
    fi
    if (( (mask & 2) == 0 )); then
        actions+=("ACTION putValue global stay_on_while_plugged_in 1")
    fi
    if (( (mask & 8) == 0 )); then
        actions+=("ACTION putValue system screen_off_timeout 5000")
    fi
    if (( (mask & 16) == 0 )); then
        actions+=("ACTION setDisplayImePolicy 2 2")
    fi
    if (( (mask & 1) == 0 )); then
        actions+=("ACTION setDisplayPower 2 true")
    fi
    expected=""
    if (( ${#actions[@]} > 0 )); then
        expected="$(printf '%s\n' "${actions[@]}")"
    fi
    if (( (mask & 32) == 0 )); then
        binary="remove"
    else
        binary="keep"
    fi
    run_cleanup_case "matrix-dynamic-mask-$mask" "$expected" "$binary" '\1' 'true' \
        2 1 true false 5000 2 "$mask"
done

# Matrix 2: static --power-off-on-close path, with and without screen-power skip.
for mask in 0 1 32 33; do
    actions=()
    if (( (mask & 1) == 0 )); then
        actions+=("ACTION powerOffScreen 2")
    fi
    expected=""
    if (( ${#actions[@]} > 0 )); then
        expected="$(printf '%s\n' "${actions[@]}")"
    fi
    if (( (mask & 32) == 0 )); then
        binary="remove"
    else
        binary="keep"
    fi
    run_cleanup_case "matrix-power-off-on-close-mask-$mask" "$expected" "$binary" '' 'true' \
        2 -1 false true -1 -1 "$mask"
done

# Screen already off: no screen-power action even without skip.
run_cleanup_case "screen-already-off" "" "remove" '\1' 'false' \
    2 -1 false false -1 -1 0

# No display id: screen power targets display 0.
run_cleanup_case "display-id-none" "ACTION setDisplayPower 0 true" "remove" '\1' 'true' \
    -1 -1 false false -1 -1 0

# No restore requested and no --power-off-on-close: no screen-power action.
run_cleanup_case "no-power-restore" "" "remove" '' 'true' \
    2 -1 false false -1 -1 0

# screen-power skip suppresses --power-off-on-close but not the unrelated
# restorations (mask 1 = screen-power only).
run_cleanup_case "screen-power-skip-keeps-unrelated" \
    "$(printf '%s\n' \
        'ACTION putValue system show_touches 0' \
        'ACTION putValue global stay_on_while_plugged_in 1' \
        'ACTION putValue system screen_off_timeout 5000' \
        'ACTION setDisplayImePolicy 2 2')" \
    "remove" '' 'true' \
    2 1 true true 5000 2 1

# Run the JUnit test from the standard test tree when JUnit is available
# (set JUNIT_JAR / HAMCREST_JAR, e.g. to the jars from the Gradle cache).
if [[ -n "${JUNIT_JAR:-}" && -n "${HAMCREST_JAR:-}" ]]; then
    TEST_CLASSES="$WORK_DIR/test-classes"
    mkdir -p "$TEST_CLASSES"
    if javac -encoding UTF-8 -cp "$CLASSES:$JUNIT_JAR" -d "$TEST_CLASSES" \
            "$SERVER_DIR/src/test/java/com/genymobile/scrcpy/OptionsTest.java" \
        && "$JAVA_CMD" -cp "$CLASSES:$TEST_CLASSES:$JUNIT_JAR:$HAMCREST_JAR" \
            org.junit.runner.JUnitCore com.genymobile.scrcpy.OptionsTest \
            > "$WORK_DIR/junit.out" 2>&1; then
        cat "$WORK_DIR/junit.out"
        report_case "junit-OptionsTest" 1
    else
        cat "$WORK_DIR/junit.out" >&2 || true
        report_case "junit-OptionsTest" 0 "OptionsTest failed"
    fi
else
    echo "JUnit not found (set JUNIT_JAR and HAMCREST_JAR to also run OptionsTest.java)"
fi

echo "$passed/$total PASS"
if (( failed > 0 )); then
    exit 1
fi
