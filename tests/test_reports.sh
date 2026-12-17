#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"; t_setup
echo "== reports"
export SX_PROC_NET=$TESTS_DIR/fixtures/proc_net SX_PIDMAP_FILE=$TESTS_DIR/fixtures/pidmap.txt
prime_samples
for t in hardware process network security performance health disk logs full; do
    report_generate "$t" txt; rc=$?
    assert_equal 0 "$rc" "TXT report '$t' generated"
    assert_file "$REPORT_PATH" "TXT report '$t' not empty"
done
assert_contains "$(<"$REPORT_PATH")" "SENTINEL-X REPORT" "TXT has header"
assert_not_contains "$(<"$REPORT_PATH")" $'\e[' "TXT report has no colour codes"
assert_contains "$(<"$REPORT_PATH")" "Generated" "TXT has timestamp"
report_generate process csv
assert_equal "pid,ppid,user,state,cpu_percent,mem_percent,rss_kb,elapsed_s,command" "$(head -1 "$REPORT_PATH")" "process CSV header"
report_generate network csv; assert_contains "$(<"$REPORT_PATH")" "protocol,local_ip" "network CSV header"
assert_contains "$(<"$REPORT_PATH")" "34.216.184.93" "network CSV has fixture data"
alert_raise SEC-001 MEDIUM NETWORK 'desc, with "comma"' k "a=1" "r"
report_generate security csv; assert_contains "$(<"$REPORT_PATH")" '"desc, with ""comma"""' "CSV quoting is RFC-4180"
report_generate full csv; assert_true "full CSV is a folder of datasets" test -f "$REPORT_PATH/process.csv" -a -f "$REPORT_PATH/health.csv"
report_generate full html
H=$(<"$REPORT_PATH")
assert_contains "$H" "<!DOCTYPE html>" "HTML doctype"
assert_contains "$H" "Health score" "HTML has health card"
assert_contains "$H" "Listening ports" "HTML has listening ports"
assert_contains "$H" "desc, with" "HTML includes alerts"
assert_not_contains "$H" "<script" "HTML report has no scripts"
report_generate bogus txt;   assert_false "unknown type rejected"   test $? -eq 0
report_generate full pdf;    assert_false "unknown format rejected" test $? -eq 0
SX_REPORT_DIR=/proc/nope; report_generate full txt; assert_false "unwritable report dir handled" test $? -eq 0
t_summary
