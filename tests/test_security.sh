#!/usr/bin/env bash
# Detection engine against fixtures: expected alerts, evidence, dedup, inactive, allowlist
source "$(dirname "$0")/lib.sh"; t_setup
echo "== security detection"
F=$TESTS_DIR/fixtures
export SX_PIDMAP_FILE=$F/pidmap.txt
mkdir -p "$T_TMP/net1" "$T_TMP/net2"; cp "$F"/proc_net/* "$T_TMP/net1/"; cp "$F"/proc_net/* "$T_TMP/net2/"
# net2 = net1 + a NEW listener on 31337 + a NEW external remote host
echo '   9: 00000000:7A69 00000000:0000 0A 00000000:00000000 00:00000000 00000000  1000        0 1100 1 0 100 0 0 10 0' >> "$T_TMP/net2/tcp"
echo '  10: 0F02000A:C360 4D0200C0:01BB 01 00000000:00000000 00:00000000 00000000  1000        0 1101 1 0 100 0 0 10 0' >> "$T_TMP/net2/tcp"
CONN_THRESHOLD=3; PORTSCAN_THRESHOLD=3; SUSTAINED_SAMPLES=1
arow() { grep -F -- $'\t'"$1"$'\t' "$SX_ALERT_STATE"; }
nrows() { wc -l < "$SX_ALERT_STATE"; }

# 1. baseline from the "normal" network state
export SX_PROC_NET=$T_TMP/net1
collect_procs; collect_sockets; baseline_create
assert_true "baseline created"         baseline_exists
baseline_load
assert_equal 1 "$BL_VALID" "baseline loads and validates"
assert_true "baseline knows tcp/4444"  test -n "${BL_PORTS[tcp/4444]:-}"
assert_true "baseline knows remote host" test -n "${BL_REMOTES[34.216.184.93]:-}"

# 2. allowlist one condition up-front
alert_allowlist_add "SEC-003:34.216.184.93" "test"

# 3. scan the "changed" network state
export SX_PROC_NET=$T_TMP/net2
sec_scan 1
assert_equal 0 "$?" "sec_scan returns success"
assert_contains "$(arow SEC-001:tcp/31337)" "local_port=31337" "SEC-001 new listening port with evidence"
assert_contains "$(arow SEC-001:tcp/31337)" "MEDIUM" "SEC-001 severity MEDIUM"
assert_contains "$(arow SEC-001:tcp/31337)" "exposure=all interfaces" "SEC-001 notes exposure"
assert_equal "" "$(arow SEC-001:tcp/4444)" "known port 4444 NOT flagged as new"
assert_contains "$(arow SEC-009:listen:tcp/31337)" "SEC-009" "SEC-009 watch-listed listener"
assert_contains "$(arow SEC-009:conn:198.51.100.7:4444)" "remote_port=4444" "SEC-009 watch-listed outbound connection"
assert_contains "$(arow SEC-010:203.0.113.9)" "distinct_local_ports=3" "SEC-010 possible port scan"
assert_contains "$(arow SEC-006:192.0.2.77)" "remote_ip=192.0.2.77" "SEC-006 new external host"
assert_equal "" "$(arow SEC-003:34.216.184.93)" "allowlisted condition not raised"
assert_equal "" "$(arow SEC-006:34.216.184.93)" "baseline host not flagged as new"
assert_equal "" "$(arow SEC-006:10.0.2.15)" "private/own addresses not flagged"

# 4. deduplication: identical scan must not create new alerts
n1=$(nrows); sec_scan 1; n2=$(nrows)
assert_equal "$n1" "$n2" "repeat scan creates no duplicate alerts"
assert_equal 0 "$SCAN_NEW" "repeat scan reports zero NEW alerts"
assert_contains "$(arow SEC-001:tcp/31337)" $'\t2\t1' "occurrence count increased, still active"

# 5. condition disappears -> inactive, NOT resolved
export SX_PROC_NET=$T_TMP/net1
sec_scan 1
row=$(arow SEC-001:tcp/31337)
assert_contains "$row" $'NEW\t' "disappeared alert keeps its status (not auto-resolved)"
assert_equal "0" "${row##*$'\t'}" "disappeared alert marked inactive"

# 6. acknowledge / resolve then condition returns -> reopened
id=$(cut -f1 <<< "$row")
alert_set_status "$id" RESOLVED
export SX_PROC_NET=$T_TMP/net2
sec_scan 1
assert_contains "$(arow SEC-001:tcp/31337)" $'NEW\t' "resolved alert reopens when condition returns"

# 7. audit log is valid JSON Lines
if command -v python3 >/dev/null; then
    assert_true "alerts.jsonl is valid JSON Lines" python3 -c "
import json,sys
lines=[json.loads(l) for l in open('$SX_ALERT_JSONL')]
assert lines and all('alert_id' in l and 'evidence' in l and l['rule_id'].startswith('SEC') for l in lines)"
fi
assert_equal "600" "$(stat -c %a "$SX_ALERT_STATE")" "alert state file is mode 600"

# 8. invalid baseline is handled safely
printf 'garbage\n' > "$SX_BASELINE_FILE"
assert_false "invalid baseline rejected" baseline_load
# 9. no baseline: first scan creates one instead of crashing
rm -f "$SX_BASELINE_FILE"; sec_scan 1
assert_true "scan without baseline creates one" baseline_exists
# 10. disabled monitoring
SECURITY_MONITOR=false; sec_scan 1; assert_equal 1 "$?" "disabled security monitor refuses to scan"
t_summary
