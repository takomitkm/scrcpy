#!/usr/bin/env bash
#
# Behavioral tests for the bash completion (app/data/bash-completion/scrcpy).
#
# These tests invoke the completion function the way readline does (by setting
# COMP_LINE / COMP_POINT / COMP_WORDS / COMP_CWORD and calling _scrcpy), then
# assert on the resulting COMPREPLY. This exercises the actual completion
# output, not just "bash -n" syntax.
#
# The function relies on _init_completion from bash-completion. When that
# package is present it is used directly; otherwise a minimal shim reproducing
# the subset of its behavior these tests depend on is installed, so the file
# also checks without the package installed.
#
# Usage:
#   app/scripts/test-bash-completion.sh
#
# Requirements: bash.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPLETION="$SCRIPT_DIR/../data/bash-completion/scrcpy"

if [[ ! -f "$COMPLETION" ]]; then
    echo "completion file not found: $COMPLETION" >&2
    exit 2
fi

# Use the real _init_completion from bash-completion when it is installed.
if [[ -r /usr/share/bash-completion/bash_completion ]] \
        && ! declare -f _init_completion >/dev/null 2>&1; then
    # shellcheck source=/dev/null
    source /usr/share/bash-completion/bash_completion
fi

# Provide a minimal _init_completion when bash-completion is unavailable.
# It reproduces the "-s" behavior the tested paths rely on: whitespace word
# splitting, a trailing empty word when the cursor is after a space, and the
# "--opt=value" split (prev="--opt", cur="value") performed by
# _comp__split_longopt.
if ! declare -f _init_completion >/dev/null 2>&1; then
    _init_completion() {
        local line="$COMP_LINE" point="${COMP_POINT:-${#COMP_LINE}}"
        line="${line:0:point}"
        # shellcheck disable=SC2206
        local -a w=(${line})
        if [[ -z "$line" || "$line" == *" " ]]; then
            w+=("")
        fi
        words=("${w[@]}")
        cword=$(( ${#w[@]} - 1 ))
        cur="${w[cword]}"
        # split "--opt=value" like _comp__split_longopt does with "-s"
        if [[ $cur == --?*=* ]]; then
            prev="${cur%%=*}"
            cur="${cur#*=}"
        elif (( cword >= 1 )); then
            prev="${words[cword - 1]}"
        else
            prev=""
        fi
        split=true
        return 0
    }
fi

# compopt only works inside a live completion; make it a no-op here.
if ! declare -f compopt >/dev/null 2>&1; then
    compopt() { :; }
fi

# shellcheck source=/dev/null
source "$COMPLETION"

passed=0
failed=0

# run_complete LINE -> echoes the space-joined COMPREPLY on stdout
run_complete() {
    local line="$1"
    COMP_LINE="$line"
    COMP_POINT="${#line}"
    # tokenize like readline (trailing space starts a new empty word)
    # shellcheck disable=SC2206
    local -a w=($line)
    if [[ "$line" == *" " || -z "$line" ]]; then
        w+=("")
    fi
    COMP_WORDS=("${w[@]}")
    COMP_CWORD=$(( ${#w[@]} - 1 ))
    COMPREPLY=()
    _scrcpy
    local IFS=" "
    printf '%s' "${COMPREPLY[*]}"
}

# assert_contains LINE NEEDLE
assert_contains() {
    local line="$1" needle="$2"
    local got
    got="$(run_complete "$line")"
    if [[ " $got " == *" $needle "* ]]; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
        echo "FAIL contains: line='$line' expected to include '$needle', got: [$got]" >&2
    fi
}

# assert_absent LINE NEEDLE
assert_absent() {
    local line="$1" needle="$2"
    local got
    got="$(run_complete "$line")"
    if [[ " $got " == *" $needle "* ]]; then
        failed=$((failed + 1))
        echo "FAIL absent: line='$line' expected NOT to include '$needle', got: [$got]" >&2
    else
        passed=$((passed + 1))
    fi
}

# assert_exact LINE EXPECTED
assert_exact() {
    local line="$1" expected="$2"
    local got
    got="$(run_complete "$line")"
    if [[ "$got" == "$expected" ]]; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
        echo "FAIL exact: line='$line'" >&2
        echo "  expected: [$expected]" >&2
        echo "  got:      [$got]" >&2
    fi
}

# 1. Empty --no-cleanup= completes all first names.
for name in screen-power stay-awake show-touches screen-off-timeout display-ime-policy server-binary; do
    assert_contains "scrcpy --no-cleanup=" "$name"
done

# 1b. Empty --no-cleanup= also offers the short aliases.
for name in S w t; do
    assert_contains "scrcpy --no-cleanup=" "$name"
done

# 2. Prefix filtering: only names matching the typed prefix.
assert_exact "scrcpy --no-cleanup=scr" "screen-power screen-off-timeout"
assert_contains "scrcpy --no-cleanup=s" "stay-awake"
assert_contains "scrcpy --no-cleanup=screen-power," "screen-power,stay-awake"
assert_exact "scrcpy --no-cleanup=S" "S"
assert_exact "scrcpy --no-cleanup=w" "w"
assert_exact "scrcpy --no-cleanup=t" "t"
assert_absent "scrcpy --no-cleanup=s" "S"
assert_absent "scrcpy --no-cleanup=w" "W"
assert_contains "scrcpy --no-cleanup=screen-power," "screen-power,S"

# 3. After a comma, complete the next name (prefix carries through).
assert_contains "scrcpy --no-cleanup=screen-power," "screen-power,display-ime-policy"
assert_exact "scrcpy --no-cleanup=screen-power,st" "screen-power,stay-awake"
assert_contains "scrcpy --no-cleanup=stay-awake," "stay-awake,screen-power"

# 4. Already-selected names are not suggested again.
assert_absent "scrcpy --no-cleanup=screen-power," "screen-power,screen-power"
assert_absent "scrcpy --no-cleanup=screen-power,stay-awake," "screen-power,stay-awake,screen-power"
assert_absent "scrcpy --no-cleanup=screen-power,stay-awake," "screen-power,stay-awake,stay-awake"
assert_absent "scrcpy --no-cleanup=S," "S,S"
assert_absent "scrcpy --no-cleanup=S,w," "S,w,w"

# 5. A bare --no-cleanup followed by a separate word must not offer cleanup
#    names (space-separated values are not parsed by the client).
assert_absent "scrcpy --no-cleanup " "screen-power"
assert_absent "scrcpy --no-cleanup " "stay-awake"
#    ...and a completed --no-cleanup=<value> <new word> falls back to options.
assert_absent "scrcpy --no-cleanup=screen-power " "show-touches"

# 6. Ordinary option completion still works.
assert_contains "scrcpy --no-" "--no-cleanup"
assert_contains "scrcpy --ma" "--max-size="
assert_contains "scrcpy " "--video-codec="

# 7. Other option value completion is unaffected.
assert_contains "scrcpy --video-codec=" "h264"
assert_contains "scrcpy --display-ime-policy=" "fallback"

echo "bash completion: $passed passed, $failed failed"
(( failed == 0 ))
