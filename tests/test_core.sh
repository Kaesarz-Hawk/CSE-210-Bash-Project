#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"; t_setup
echo "== core: formatting and collectors"
fmt_bytes 0;          assert_equal "0 B" "$REPLY" "fmt_bytes 0"
fmt_bytes 1536;       assert_equal "1.5 KiB" "$REPLY" "fmt_bytes 1536"
fmt_bytes 1073741824; assert_equal "1.0 GiB" "$REPLY" "fmt_bytes 1 GiB"
fmt_duration 59;      assert_equal "0m 59s" "$REPLY" "fmt_duration seconds"
fmt_duration 90061;   assert_equal "1d 1h 1m" "$REPLY" "fmt_duration days"
pct_of 1 4;           assert_equal 25 "$REPLY" "pct_of 1/4"
pct_of 5 0;           assert_equal 0 "$REPLY" "pct_of divide by zero safe"
clamp 150 0 100;      assert_equal 100 "$REPLY" "clamp high"
csv_escape 'a,b';     assert_equal '"a,b"' "$REPLY" "csv_escape comma"
csv_escape 'say "hi"'; assert_equal '"say ""hi"""' "$REPLY" "csv_escape quotes"
json_escape $'a"b\\c'; assert_equal 'a\"b\\c' "$REPLY" "json_escape"
html_escape '<b>&'; assert_equal '&lt;b&gt;&amp;' "$REPLY" "html_escape"
UI_UNICODE=0; sparkline 100 0 50 100; assert_equal ".=@" "$REPLY" "sparkline ascii"
collect_mem
assert_true "meminfo total > 0" test "$MEM_TOTAL" -gt 0
assert_true "mem percent 0-100" test "$MEM_PCT" -ge 0 -a "$MEM_PCT" -le 100
collect_cpu; sleep 0.3; collect_cpu
assert_true "cpu percent 0-100" test "$CPU_PCT" -ge 0 -a "$CPU_PCT" -le 100
collect_load; assert_true "uptime > 0" test "$UP_SEC" -gt 0
collect_disks; assert_true "disk list not empty" test ${#DK_MNT[@]} -gt 0
collect_procs
assert_true "process list found itself" test -n "${IDX_OF[$$]:-}"
assert_true "is_self_or_child($$)" is_self_or_child $$
assert_false "init is not self" is_self_or_child 1
assert_true "required deps present" check_required_deps
assert_contains "$(dep_report)" "REQUIRED TOOLS" "dependency report lists required tools"
assert_contains "$(dep_report)" "OPTIONAL TOOLS" "dependency report lists optional tools"
t_summary
