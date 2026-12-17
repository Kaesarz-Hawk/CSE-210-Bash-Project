#!/usr/bin/env bash
# =============================================================================
# storage/history_manager.sh - performance history (CSV)
#
#   system-metrics.csv : timestamp,cpu_percent,ram_used_mb,ram_total_mb,swap_used_mb,disk_used_percent
#   network-metrics.csv: timestamp,rx_bytes_total,tx_bytes_total,rx_bytes_per_s,tx_bytes_per_s
# =============================================================================

SYS_CSV_HEADER="timestamp,cpu_percent,ram_used_mb,ram_total_mb,swap_used_mb,disk_used_percent"
NET_CSV_HEADER="timestamp,rx_bytes_total,tx_bytes_total,rx_bytes_per_s,tx_bytes_per_s"
_HIST_LAST=0

hist_init() {
    ensure_file_with_header "$SX_SYS_CSV" "$SYS_CSV_HEADER"
    ensure_file_with_header "$SX_NET_CSV" "$NET_CSV_HEADER"
}

# Append one sample (call after collect_* ).  FORCE=1 ignores the interval.
hist_record() {
    [[ $HISTORY_ENABLED == true ]] || return 0
    local now; now_epoch; now=$REPLY
    if [[ ${1:-} != force ]] && (( now - _HIST_LAST < HISTORY_INTERVAL )); then return 0; fi
    _HIST_LAST=$now
    hist_init || return 1
    local ts rx=0 tx=0 i
    ts_human; ts=$REPLY
    for i in "${!NET_IF[@]}"; do
        [[ ${NET_IF[i]} == lo ]] && continue
        rx=$(( rx + NET_RXB[i] )); tx=$(( tx + NET_TXB[i] ))
    done
    printf '%s,%d,%d,%d,%d,%d\n' "$ts" "$CPU_PCT" $(( MEM_USED / 1024 )) $(( MEM_TOTAL / 1024 )) \
        $(( SWAP_USED / 1024 )) "$DISK_PCT" >> "$SX_SYS_CSV"
    printf '%s,%d,%d,%d,%d\n' "$ts" "$rx" "$tx" "$NET_RX_TOTAL" "$NET_TX_TOTAL" >> "$SX_NET_CSV"
}

# Rows newer than WINDOW seconds (0 = all) from FILE, header removed.
hist_rows() {  # file window_seconds
    [[ -r $1 ]] || return 0
    local cutoff=""
    if (( $2 > 0 )); then printf -v cutoff '%(%Y-%m-%d %H:%M:%S)T' $(( $(printf '%(%s)T' -1) - $2 )); fi
    awk -F, -v c="$cutoff" 'NR>1 && NF>=2 && $1>=c' "$1"
}

# Remove samples older than the retention period (after user confirmation).
hist_prune() {
    local f cutoff removed=0 before after
    printf -v cutoff '%(%Y-%m-%d %H:%M:%S)T' $(( $(printf '%(%s)T' -1) - HISTORY_RETENTION_DAYS * 86400 ))
    for f in "$SX_SYS_CSV" "$SX_NET_CSV"; do
        [[ -r $f ]] || continue
        before=$(wc -l < "$f")
        awk -F, -v c="$cutoff" 'NR==1 || $1>=c' "$f" | atomic_write "$f"
        after=$(wc -l < "$f")
        removed=$(( removed + before - after ))
    done
    REPLY=$removed
}
