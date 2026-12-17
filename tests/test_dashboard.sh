#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"; t_setup
echo "== dashboard rendering"
OUT=$(SNAPSHOT_WIDTH=100 bash "$SX_ROOT_DIR/main.sh" --snapshot --no-color --ascii 2>&1)
assert_contains "$OUT" "Live Dashboard" "snapshot has title"
for w in "CPU" "RAM" "SWAP" "DISK" "TOP PROCESSES" "SECURITY" "RESOURCES"; do assert_contains "$OUT" "$w" "snapshot shows $w"; done
bad=0; while IFS= read -r l; do (( ${#l} == 100 )) || bad=$(( bad + 1 )); done <<< "$OUT"
assert_equal 0 "$bad" "every drawn line is exactly 100 columns (box borders aligned)"
OUT80=$(SNAPSHOT_WIDTH=80 bash "$SX_ROOT_DIR/main.sh" --snapshot --no-color --ascii 2>&1)
bad=0; while IFS= read -r l; do (( ${#l} == 80 )) || bad=$(( bad + 1 )); done <<< "$OUT80"
assert_equal 0 "$bad" "layout also fits 80 columns"
assert_not_contains "$OUT" $'\e[' "monochrome mode emits no colour codes"
H=$(bash "$SX_ROOT_DIR/main.sh" --help); assert_contains "$H" "--report" "help lists options"
V=$(bash "$SX_ROOT_DIR/main.sh" --version); assert_contains "$V" "SENTINEL-X" "version output"
bash "$SX_ROOT_DIR/main.sh" --bogus >/dev/null 2>&1; assert_equal 2 "$?" "unknown option exits with code 2"
bash "$SX_ROOT_DIR/main.sh" </dev/null >/dev/null 2>&1; assert_equal 1 "$?" "interactive mode without a terminal exits cleanly"
# widgets
draw_progress_bar 50 10 85; strip_ansi "$REPLY"; assert_equal 10 "${#REPLY}" "progress bar has exact width"
draw_progress_bar 500 10 85; strip_ansi "$REPLY"; assert_equal 10 "${#REPLY}" "progress bar clamps >100%"
health_factor 10 85; assert_equal 100 "$REPLY" "health factor healthy = 100"
health_factor 85 85; assert_equal 50 "$REPLY" "health factor at warning = 50"
health_factor 100 85; assert_equal 0 "$REPLY" "health factor at 100% = 0"
health_calc; assert_true "health total within 0-100" test "$HEALTH_TOTAL" -ge 0 -a "$HEALTH_TOTAL" -le 100
t_summary
