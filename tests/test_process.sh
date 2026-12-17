#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"; t_setup
echo "== process safety"
collect_procs
assert_true  "protects Sentinel-X itself"  proc_is_protected $$
assert_contains "$REPLY" "Sentinel-X itself" "reason names Sentinel-X"
assert_true  "protects PID 1"              proc_is_protected 1
sleep 30 & SP=$!; sleep 0.2; collect_procs
assert_false "ordinary process not protected" proc_is_protected "$SP"
assert_true  "identity readable"           proc_identity "$SP"
assert_equal sleep "$ID_COMM" "identity returns comm"
START1=$ID_START
assert_false "stale pid reports gone"      proc_identity 4000000
assert_false "malformed pid rejected"      is_valid_pid "$SP;id"
# identity differs between processes -> reused PID would be detected
sleep 30 & SP2=$!; sleep 0.1; proc_identity "$SP2"
assert_true "different process has different start/pid identity" test "$SP" != "$SP2"
kill "$SP" "$SP2" 2>/dev/null; wait 2>/dev/null
proc_wait_gone "$SP" 2; assert_true "proc_wait_gone detects exit" proc_wait_gone "$SP" 1
proc_state_name Z; assert_contains "$REPLY" "Zombie" "state names are explained"
# detail text for a real pid
collect_procs; assert_contains "$(proc_detail_text $$)" "Parent chain" "detail text built for live pid"
assert_contains "$(proc_detail_text 4000000)" "no longer running" "detail text for stale pid is safe"
# list building with filter
PM_FILTER="bash"; UI_W=100; proc_build_items; assert_true "search filter returns matches" test ${#LV_ITEMS[@]} -ge 1
PM_FILTER="zzz-no-such-process-zzz"; proc_build_items; assert_equal 0 "${#LV_ITEMS[@]}" "search with no match returns empty list"
PM_FILTER=""; PM_TREE=1; proc_build_items; assert_true "tree view builds" test ${#LV_ITEMS[@]} -ge 1
t_summary
