#!/usr/bin/env bash
# =============================================================================
# core/event_manager.sh - application log and in-memory event feed
#
# Diagnostics go to the application log file, NEVER into the terminal UI
# (writing to the screen would corrupt the drawn frame).
# =============================================================================

SX_LOG_MAX_BYTES=1048576      # rotate at 1 MiB
EVENT_FEED=()                 # last few events shown on the dashboard
LAST_ERROR=""

log_msg() {  # LEVEL message...
    local level=$1; shift
    [[ -n ${SX_LOG_FILE:-} ]] || return 0
    local ts size
    printf -v ts '%(%Y-%m-%d %H:%M:%S)T' -1
    if [[ -f $SX_LOG_FILE ]]; then
        size=$(stat -c %s "$SX_LOG_FILE" 2>/dev/null || echo 0)
        if (( size > SX_LOG_MAX_BYTES )); then mv -f "$SX_LOG_FILE" "$SX_LOG_FILE.1" 2>/dev/null; fi
    fi
    printf '%s [%-5s] %s\n' "$ts" "$level" "$*" >> "$SX_LOG_FILE" 2>/dev/null
    [[ -e $SX_LOG_FILE ]] && chmod 600 "$SX_LOG_FILE" 2>/dev/null
    return 0
}
log_info()  { log_msg INFO  "$@"; }
log_warn()  { log_msg WARN  "$@"; }
log_error() { log_msg ERROR "$@"; LAST_ERROR=$*; }

# Push a short event onto the dashboard feed (keeps the newest 6).
push_event() {
    local clock; ts_clock; clock=$REPLY
    EVENT_FEED+=("$clock $*")
    (( ${#EVENT_FEED[@]} > 6 )) && EVENT_FEED=("${EVENT_FEED[@]: -6}")
    log_info "event: $*"
}

die() { echo "ERROR: $*" >&2; exit 1; }
