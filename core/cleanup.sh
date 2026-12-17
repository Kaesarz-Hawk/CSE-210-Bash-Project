#!/usr/bin/env bash
# =============================================================================
# core/cleanup.sh - guaranteed terminal restore and temp-file cleanup
#
# Runs on normal exit, errors, Ctrl+C (INT), TERM and terminal hang-up (HUP),
# so the user's terminal is never left in the alternate screen with a hidden
# cursor.
# =============================================================================

SX_CLEANED=0

sx_cleanup() {
    (( SX_CLEANED )) && return 0
    SX_CLEANED=1
    ui_cleanup 2>/dev/null
    store_unlock 2>/dev/null
    # remove stray temp files this program may have left in its own directories
    [[ -n ${SX_CACHE_DIR:-} && -d $SX_CACHE_DIR ]] && rm -f "$SX_CACHE_DIR"/.sock.* "$SX_CACHE_DIR"/.map.* 2>/dev/null
    [[ -n ${SX_STATE_DIR:-} && -d $SX_STATE_DIR ]] && rm -f "$SX_STATE_DIR"/.tmp.* 2>/dev/null
    return 0
}

install_traps() {
    trap sx_cleanup EXIT
    trap 'sx_cleanup; exit 130' INT
    trap 'sx_cleanup; exit 143' TERM HUP
    trap 'UI_RESIZED=1' WINCH
}
