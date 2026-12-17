#!/usr/bin/env bash
source "$(dirname "$0")/lib.sh"; t_setup
echo "== storage"
echo "hello" | atomic_write "$T_TMP/f.txt"; assert_equal "hello" "$(<"$T_TMP/f.txt")" "atomic_write writes content"
assert_equal "600" "$(stat -c %a "$T_TMP/f.txt")" "atomic_write sets mode 600"
ln -s "$T_TMP/f.txt" "$T_TMP/link.txt"
assert_false "atomic_write refuses symlink target" bash -c "source '$SX_ROOT_DIR/main.sh'; SX_LOG_FILE=/dev/null; echo x | atomic_write '$T_TMP/link.txt'"
assert_equal "hello" "$(<"$T_TMP/f.txt")" "symlink target untouched"
assert_equal "700" "$(stat -c %a "$SX_DATA_DIR")" "data dir is mode 700"
assert_equal "" "$(ls -A "$T_TMP" | grep '^\.tmp' )" "no temp files left behind"

# alerts
alert_raise SEC-001 MEDIUM NETWORK "desc with	tab" "k1" "a=1|b=two" "do x"
assert_equal new "$ALERT_LAST" "first raise creates"
alert_raise SEC-001 MEDIUM NETWORK "desc" "k1" "a=1|b=two" "do x"
assert_equal updated "$ALERT_LAST" "second raise only updates"
assert_equal 1 "$(wc -l < "$SX_ALERT_STATE")" "still one row after duplicate"
alert_raise SEC-001 HIGH NETWORK "other" "k2" "a=2" "r"
assert_equal 2 "$(wc -l < "$SX_ALERT_STATE")" "different key -> new alert"
assert_false "set_status rejects malformed id"   alert_set_status "'; rm" ACK
assert_false "set_status rejects unknown id"     alert_set_status SX-999999 ACK
assert_false "set_status rejects bad status"     alert_set_status SX-000001 DONE
assert_true  "set_status ACK works"              alert_set_status SX-000001 ACK
alert_summary
assert_equal 2 "$ALERT_UNRES" "summary counts unresolved (ACK still unresolved)"
alert_set_status SX-000001 RESOLVED; alert_summary
assert_equal 1 "$ALERT_UNRES" "resolved alert leaves unresolved count"
alert_purge_resolved 0; assert_equal 0 "$REPLY" "purge keeps resolved alerts newer than cutoff"
assert_equal 2 "$(wc -l < "$SX_ALERT_STATE")" "nothing deleted prematurely"
# fields never empty / evidence JSON
evidence_json 'a=1|b="q"'; assert_equal '{"a": "1", "b": "\"q\""}' "$REPLY" "evidence_json escapes values"

# history
SYS_ROWS=0; CPU_PCT=12 MEM_USED=1024000 MEM_TOTAL=2048000 SWAP_USED=0 DISK_PCT=40 NET_RX_TOTAL=100 NET_TX_TOTAL=50; NET_IF=(eth0) NET_RXB=(1000) NET_TXB=(500)
hist_record force
assert_equal "$SYS_CSV_HEADER" "$(head -1 "$SX_SYS_CSV")" "history CSV has header"
assert_contains "$(tail -1 "$SX_SYS_CSV")" ",12,1000,2000,0,40" "history row values"
HISTORY_INTERVAL=3600; _HIST_LAST=$(date +%s); hist_record
assert_equal 2 "$(wc -l < "$SX_SYS_CSV")" "history respects interval"
HISTORY_ENABLED=false; hist_record force; assert_equal 2 "$(wc -l < "$SX_SYS_CSV")" "history disabled writes nothing"
echo '2000-01-01 00:00:00,1,1,1,1,1' >> "$SX_SYS_CSV"
HISTORY_RETENTION_DAYS=1; hist_prune; assert_true "prune removed the 2000-01-01 row" test "$REPLY" -ge 1
assert_not_contains "$(<"$SX_SYS_CSV")" "2000-01-01" "old row gone after prune"
t_summary
