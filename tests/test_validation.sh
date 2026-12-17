#!/usr/bin/env bash
# Input validation: empty, letters, negatives, out-of-range, malformed PIDs, long text
source "$(dirname "$0")/lib.sh"; t_setup
echo "== validation"
assert_true  "is_uint accepts 42"            is_uint 42
assert_false "is_uint rejects empty"         is_uint ""
assert_false "is_uint rejects letters"       is_uint abc
assert_false "is_uint rejects negative"      is_uint -5
assert_false "is_uint rejects 10 digits"     is_uint 1234567890
assert_true  "range accepts boundary 1"      is_int_range 1 1 60
assert_true  "range accepts boundary 60"     is_int_range 60 1 60
assert_false "range rejects 61"              is_int_range 61 1 60
assert_false "range rejects 0"               is_int_range 0 1 60
assert_true  "range handles leading zero 08" is_int_range 08 1 60
assert_true  "PID 1 valid"                   is_valid_pid 1
assert_false "PID 0 invalid"                 is_valid_pid 0
assert_false "PID with letters invalid"      is_valid_pid 12a
assert_false "PID leading zero invalid"      is_valid_pid 0123
assert_false "PID beyond pid_max invalid"    is_valid_pid 9999999
assert_false "PID empty invalid"             is_valid_pid ""
assert_false "PID negative invalid"          is_valid_pid -1
assert_false "PID injection invalid"         is_valid_pid '1; rm -rf /'
assert_true  "port 80 valid"                 is_valid_port 80
assert_false "port 0 invalid"                is_valid_port 0
assert_false "port 65536 invalid"            is_valid_port 65536
assert_true  "IPv4 valid"                    is_valid_ipv4 192.168.1.10
assert_false "IPv4 octet 256 invalid"        is_valid_ipv4 256.1.1.1
assert_false "IPv4 short invalid"            is_valid_ipv4 1.2.3
assert_true  "IPv6 valid"                    is_valid_ip 2001:db8::1
assert_false "garbage IP invalid"            is_valid_ip "not-an-ip"
assert_true  "port list valid"               is_port_list "22,80,4444"
assert_false "port list with bad entry"      is_port_list "22,abc"
assert_false "empty port list invalid"       is_port_list ""
assert_true  "search text ok"                is_safe_search "python"
assert_false "search text too long"          is_safe_search "$(printf 'x%.0s' {1..70})"
assert_false "search text with control chars" is_safe_search $'bad\x01text'
assert_true  "bool true"                     is_bool true
assert_false "bool yes invalid"              is_bool yes
assert_true  "setting REFRESH_INTERVAL=5"    validate_setting REFRESH_INTERVAL 5
assert_false "setting REFRESH_INTERVAL=0"    validate_setting REFRESH_INTERVAL 0
assert_false "setting CPU_WARNING=150"       validate_setting CPU_WARNING 150
assert_false "setting CPU_WARNING=-3"        validate_setting CPU_WARNING -3
assert_false "unknown setting rejected"      validate_setting EVIL_KEY 1
assert_false "COLOR=purple rejected"         validate_setting COLOR purple
validate_dir /nonexistent_dir_xyz; assert_contains "$VALIDATION_MSG" "does not exist" "validate_dir explains missing dir"
validate_dir /etc/hostname;        assert_contains "$VALIDATION_MSG" "not a directory" "validate_dir explains file"
assert_true  "validate_dir accepts /tmp"     validate_dir /tmp
sanitize_field $'a\tb\nc'; assert_equal "a b c" "$REPLY" "sanitize_field strips tab/newline"
sanitize_field "";         assert_equal "-" "$REPLY" "sanitize_field replaces empty"

# config file: invalid values rejected, code never executed
cat > "$T_TMP/bad.conf" <<'CONF'
REFRESH_INTERVAL="abc"
CPU_WARNING="70"
EVIL="$(touch /tmp/sentinel-pwned-test)"
RAM_WARNING="$(touch /tmp/sentinel-pwned-test)"
this is garbage
CONF
rm -f /tmp/sentinel-pwned-test
load_config "$T_TMP/bad.conf"
assert_equal 2  "$REFRESH_INTERVAL" "invalid config value falls back to default"
assert_equal 70 "$CPU_WARNING"      "valid config value applied"
assert_equal 90 "$RAM_WARNING"      "command-substitution value rejected"
assert_false "config file never executes code" test -e /tmp/sentinel-pwned-test
assert_true  "config warnings recorded"        test ${#CONFIG_WARNINGS[@]} -ge 3
t_summary
