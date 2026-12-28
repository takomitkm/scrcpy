#!/usr/bin/env zsh
# Behavioral tests for the --no-cleanup value completion in the zsh
# completion script (app/data/zsh-completion/_scrcpy).
#
# The helper _scrcpy_cleanup_operations is exercised directly, so this runs
# without compinit and without the zle module: _arguments is stubbed (the
# completion file ends with a real _arguments call), and the compadd builtin
# is shadowed by a function that records the offered candidates and emulates
# the prefix filtering real compadd applies.  The end-to-end insertion
# behavior (comma suffix, dedup against the already-typed names) is covered
# here by asserting on the candidate lists.
#
# Usage:
#   zsh app/scripts/test-zsh-completion.zsh [_scrcpy_path]
#
# Requirements: zsh (any version with _arguments/compadd, i.e. zsh >= 4.3).

set -u

if [[ -n "${1:-}" ]]; then
    completion="$1"
else
    completion="${0:A:h}/../data/zsh-completion/_scrcpy"
fi
if [[ ! -f "$completion" ]]; then
    print -u2 "completion file not found: $completion"
    exit 2
fi

# Stub the trailing _arguments call so the file can be sourced standalone.
_arguments() { }
# shellcheck disable=SC1090
source "$completion"
unfunction _arguments

fail=0
passed=0

# run_helper PREFIX -> the candidate names compadd would offer for PREFIX
run_helper() {
    PREFIX="$1"
    IPREFIX=""
    local -a offered=()
    compadd() {
        local -a cands=()
        local arg seen_sep=0 skip_next=0
        for arg in "$@"; do
            if (( seen_sep )); then
                cands+=("$arg")
                continue
            fi
            if (( skip_next )); then
                skip_next=0
                continue
            fi
            case "$arg" in
                --) seen_sep=1 ;;
                -[A-Za-z]*[Ss]) skip_next=1 ;;  # consume -qS , style value
                -*) ;;                          # other option flag
                *) cands+=("$arg") ;;
            esac
        done
        local name
        for name in "${cands[@]}"; do
            [[ $name == "$PREFIX"* ]] && offered+=("$name")
        done
    }
    _scrcpy_cleanup_operations
    unfunction compadd 2>/dev/null
    print -r -- "${(j: :)offered}"
}

assert_exact() {
    local desc="$1" prefix="$2" expected="$3"
    local got
    got="$(run_helper "$prefix")"
    if [[ "$got" == "$expected" ]]; then
        passed=$((passed + 1))
    else
        fail=1
        print -u2 "FAIL: $desc"
        print -u2 "  expected: $expected"
        print -u2 "  got:      $got"
    fi
}

assert_exact "empty value offers all names" "" \
    "screen-power stay-awake show-touches screen-off-timeout display-ime-policy server-binary S w t"
assert_exact "prefix scr keeps only matching names" "scr" \
    "screen-power screen-off-timeout"
assert_exact "prefix se keeps only matching names" "se" \
    "server-binary"
assert_exact "after one comma the selected name is dropped" "screen-power," \
    "stay-awake show-touches screen-off-timeout display-ime-policy server-binary S w t"
assert_exact "after two names both are dropped" "screen-power,stay-awake," \
    "show-touches screen-off-timeout display-ime-policy server-binary S w t"
assert_exact "after comma plus prefix filters and dedups" "screen-power,st" \
    "stay-awake"
assert_exact "a repeated selected name is still dropped" "screen-power,screen-power," \
    "stay-awake show-touches screen-off-timeout display-ime-policy server-binary S w t"
assert_exact "a typed non-name item keeps all candidates" "bogus," \
    "screen-power stay-awake show-touches screen-off-timeout display-ime-policy server-binary S w t"
assert_exact "short alias S keeps only S" "S" \
    "S"
assert_exact "short alias w keeps only w" "w" \
    "w"
assert_exact "short alias t keeps only t" "t" \
    "t"
assert_exact "lowercase s does not match the S alias" "s" \
    "screen-power stay-awake show-touches screen-off-timeout server-binary"
assert_exact "after S, the alias is dropped" "S," \
    "screen-power stay-awake show-touches screen-off-timeout display-ime-policy server-binary w t"
assert_exact "after S,w, both aliases are dropped" "S,w," \
    "screen-power stay-awake show-touches screen-off-timeout display-ime-policy server-binary t"

if (( fail )); then
    print "zsh completion: $passed passed, some assertions failed"
else
    print "zsh completion: all $passed assertions passed"
fi
exit $fail
