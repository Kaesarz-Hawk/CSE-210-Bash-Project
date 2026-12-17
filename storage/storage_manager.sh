#!/usr/bin/env bash
# =============================================================================
# storage/storage_manager.sh - safe file persistence primitives
#
#  * atomic writes (temp file in the SAME directory, then rename)
#  * restrictive permissions (600 files / 700 directories)
#  * refuses to write through symbolic links on sensitive paths
#  * optional flock-based locking for read-modify-write cycles
# =============================================================================

# Write stdin to FILE atomically.
atomic_write() {  # target
    local target=$1 dir tmp
    dir=${target%/*}; [[ $dir == "$target" ]] && dir=.
    if [[ -L $target ]]; then
        log_error "refusing to write through symlink: $target"
        return 1
    fi
    tmp=$(mktemp "$dir/.tmp.XXXXXX" 2>/dev/null) || { log_error "cannot create temp file in $dir"; return 1; }
    if cat > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$target"; then
        return 0
    fi
    rm -f "$tmp"
    log_error "atomic write failed for $target"
    return 1
}

# Create a file with a header line if it does not exist yet.
ensure_file_with_header() {  # file header
    [[ -e $1 ]] && return 0
    [[ -L $1 ]] && return 1
    printf '%s\n' "$2" > "$1" 2>/dev/null && chmod 600 "$1"
}

# Exclusive lock for a read-modify-write cycle.  Silently skipped when flock
# is not installed (it is an optional dependency).
STORE_LOCK_FD=""
store_lock() {
    have flock || return 0
    exec {STORE_LOCK_FD}>"$SX_STATE_DIR/.lock" 2>/dev/null || return 0
    flock -w 5 "$STORE_LOCK_FD" 2>/dev/null
}
store_unlock() {
    [[ -n $STORE_LOCK_FD ]] || return 0
    flock -u "$STORE_LOCK_FD" 2>/dev/null
    exec {STORE_LOCK_FD}>&-
    STORE_LOCK_FD=""
}

# Age of a file in whole days -> REPLY
file_age_days() {
    local m now
    m=$(stat -c %Y "$1" 2>/dev/null) || { REPLY=0; return 1; }
    printf -v now '%(%s)T' -1
    REPLY=$(( (now - m) / 86400 ))
}

# Size of a path in bytes -> REPLY
file_size() { REPLY=$(stat -c %s "$1" 2>/dev/null || echo 0); }

# Describe what Administration > Clean old data WOULD remove (preview only).
# Prints one line per candidate; never deletes anything itself.
storage_cleanup_preview() {
    local f age
    # old alerts that are resolved
    if [[ -r $SX_ALERT_STATE ]]; then
        local cutoff; printf -v cutoff '%(%Y-%m-%d %H:%M:%S)T' $(( $(printf '%(%s)T' -1) - ALERT_RETENTION_DAYS * 86400 ))
        local n=0 id fp rule sev cat desc ev reco st first last cnt act
        while IFS=$'\t' read -r id fp rule sev cat desc ev reco st first last cnt act; do
            [[ $st == RESOLVED && $last < $cutoff ]] && (( n++ ))
        done < "$SX_ALERT_STATE"
        (( n > 0 )) && echo "alerts: $n resolved alert(s) older than ${ALERT_RETENTION_DAYS} days"
    fi
    # old history rows
    if [[ -r $SX_SYS_CSV ]]; then
        local hc; printf -v hc '%(%Y-%m-%d %H:%M:%S)T' $(( $(printf '%(%s)T' -1) - HISTORY_RETENTION_DAYS * 86400 ))
        local old; old=$(awk -F, -v c="$hc" 'NR>1 && $1<c' "$SX_SYS_CSV" | wc -l)
        (( old > 0 )) && echo "history: $old performance sample(s) older than ${HISTORY_RETENTION_DAYS} days"
    fi
    for f in "$SX_LOG_FILE.1"; do [[ -e $f ]] && echo "logs: rotated log $f"; done
    return 0
}
