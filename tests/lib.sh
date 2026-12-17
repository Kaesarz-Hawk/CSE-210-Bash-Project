#!/usr/bin/env bash
# =============================================================================
# tests/lib.sh - tiny assertion library + isolated environment for every test
# Each test file runs in its own process with a throw-away HOME, so tests never
# touch your real SENTINEL-X data.
# =============================================================================
TESTS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
SX_ROOT_DIR=$(dirname "$TESTS_DIR")
T_PASS=0 T_FAIL=0

t_setup() {
    T_TMP=$(mktemp -d "${TMPDIR:-/tmp}/sentinel-test.XXXXXX")
    export HOME=$T_TMP/home; mkdir -p "$HOME"
    export SENTINEL_CONFIG_DIR=$T_TMP/config SENTINEL_DATA_DIR=$T_TMP/data SENTINEL_CACHE_DIR=$T_TMP/cache SENTINEL_REPORT_DIR=$T_TMP/reports
    export SX_FORCE_NO_COLOR=1
    # shellcheck source=/dev/null
    source "$SX_ROOT_DIR/main.sh"
    init_paths; init_dirs; detect_environment; load_config; collect_identity
    ui_colors_init; UNICODE=off; ui_detect_unicode
    UI_W=100; UI_H=40; FB_MAX=39
    trap 't_cleanup' EXIT
}
t_cleanup() { [[ -n ${T_TMP:-} && -d $T_TMP && $T_TMP == */sentinel-test.* ]] && rm -rf -- "$T_TMP"; }

pass() { printf '  \033[32mPASS\033[0m %s\n' "$1"; T_PASS=$(( T_PASS + 1 )); }
fail() { printf '  \033[31mFAIL\033[0m %s %s\n' "$1" "${2:-}"; T_FAIL=$(( T_FAIL + 1 )); }

assert_equal()    { if [[ $1 == "$2" ]]; then pass "$3"; else fail "$3" "(expected='$1' actual='$2')"; fi; }
assert_contains() { if [[ $1 == *"$2"* ]]; then pass "$3"; else fail "$3" "('$2' not found)"; fi; }
assert_not_contains() { if [[ $1 != *"$2"* ]]; then pass "$3"; else fail "$3" "('$2' unexpectedly found)"; fi; }
assert_true()     { local m=$1; shift; if "$@"; then pass "$m"; else fail "$m" "(command failed: $*)"; fi; }
assert_false()    { local m=$1; shift; if "$@"; then fail "$m" "(command unexpectedly succeeded: $*)"; else pass "$m"; fi; }
assert_file()     { if [[ -s $1 ]]; then pass "$2"; else fail "$2" "(missing/empty: $1)"; fi; }

t_summary() {
    printf '  -> %d passed, %d failed\n' "$T_PASS" "$T_FAIL"
    [[ $T_FAIL -eq 0 ]]
}
