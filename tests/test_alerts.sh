#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"; t_setup
echo "== alert center"
assert_contains "$(alert_list_text)" "No unresolved alerts" "empty state message"
alert_raise SEC-002 HIGH PERFORMANCE "Process using high CPU: yes" "cpu:yes" "pid=1|cpu=99%" "check it"
alert_raise SEC-001 LOW NETWORK "New listening port observed: tcp/9" "tcp/9" "port=9" "verify"
T=$(alert_list_text); assert_contains "$T" "SX-000001" "list shows alert id"
first=$(grep -n 'HIGH' <<< "$T" | head -1 | cut -d: -f1); second=$(grep -n 'LOW' <<< "$T" | head -1 | cut -d: -f1)
assert_true "HIGH listed before LOW" test "$first" -lt "$second"
D=$(alert_detail_text SX-000001)
assert_contains "$D" "Evidence" "detail has evidence section"
assert_contains "$D" "Recommended investigation" "detail has recommendation"
assert_contains "$D" "cpu" "detail shows evidence keys"
assert_contains "$(alert_detail_text SX-424242)" "not found" "unknown id handled"
AL_STATUS=all AL_SEV=HIGH AL_FILTER=""; alert_build_items; assert_equal 1 "${#LV_ITEMS[@]}" "severity filter"
AL_SEV=all AL_FILTER="tcp/9"; alert_build_items; assert_equal 1 "${#LV_ITEMS[@]}" "text search filter"
AL_FILTER=""; AL_STATUS=ACK; alert_build_items; assert_equal 0 "${#LV_ITEMS[@]}" "status filter with no ACK alerts"
alert_set_status SX-000001 ACK; AL_STATUS=ACK; alert_build_items; assert_equal 1 "${#LV_ITEMS[@]}" "acknowledged alert persists and filters"
alert_allowlist_add "SEC-001:tcp/9"; assert_true "allowlist add" alert_is_allowlisted "SEC-001:tcp/9"
alert_raise SEC-001 LOW NETWORK "x" "tcp/9" "port=9" "r"; assert_equal allowlisted "$ALERT_LAST" "allowlisted condition ignored"
alert_allowlist_remove "SEC-001:tcp/9"; assert_false "allowlist removal" alert_is_allowlisted "SEC-001:tcp/9"
t_summary
