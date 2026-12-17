#!/usr/bin/env bash
# =============================================================================
# modules/disk_analyzer.sh - filesystems, inodes, largest files/folders
#
# Never scans "/" by default; scans stay on one filesystem (-xdev / du -x) and
# are time-limited so the interface cannot hang on huge trees.
# =============================================================================

DISK_SCAN_TIMEOUT=45

disk_text() {
    collect_disks
    section "FILESYSTEM USAGE"
    echo
    local i bw=24 sz us av col
    table_header "$(printf '%-18s %-7s %9s %9s %9s  %-*s %s' FILESYSTEM TYPE SIZE USED AVAIL "$((bw+7))" USAGE MOUNT)"
    for i in "${!DK_DEV[@]}"; do
        fmt_kb "${DK_SIZE[i]}"; sz=$REPLY; fmt_kb "${DK_USED[i]}"; us=$REPLY; fmt_kb "${DK_AVAIL[i]}"; av=$REPLY
        draw_progress_bar "${DK_PCT[i]}" "$bw" "$DISK_WARNING"; local bar=$REPLY
        pct_text "${DK_PCT[i]}" "$DISK_WARNING"
        printf '%-18s %-7s %9s %9s %9s  [%s] %s  %s' "${DK_DEV[i]:0:18}" "${DK_TYPE[i]:0:7}" "$sz" "$us" "$av" "$bar" "$REPLY" "${DK_MNT[i]}"
        (( DK_PCT[i] >= DISK_WARNING )) && printf '  %s<< above %s%% warning%s' "$C_BRED" "$DISK_WARNING" "$C_RESET"
        echo
    done
    echo
    section "INODE USAGE"
    echo
    timeout 5 df -P -i 2>/dev/null | awk 'NR==1 || ($5+0 > 0 && $1 !~ /^(tmpfs|devtmpfs|udev)$/)' | sed 's/^/  /' | head -12
}

# Largest sub-directories under a path -> plain text
disk_dirs_text() {  # path
    local path=$1
    section "LARGEST FOLDERS under $path"
    echo
    local out
    out=$(timeout "$DISK_SCAN_TIMEOUT" du -x -k --max-depth=1 "$path" 2>/dev/null | sort -rn | head -21)
    if [[ -z $out ]]; then echo "  Nothing could be measured (permission denied or scan timed out)."; return; fi
    local kb p max=1 first=1 sz bar
    while read -r kb p; do
        (( first )) && { max=$(( kb > 0 ? kb : 1 )); first=0; }
        fmt_kb "$kb"; sz=$REPLY
        draw_progress_bar $(( kb * 100 / max )) 16 101; bar=$REPLY
        printf '  %10s [%s] %s\n' "$sz" "$bar" "$p"
    done <<< "$out"
    echo
    echo "${C_GRAY}(first row is the total for the path itself; scan limited to ${DISK_SCAN_TIMEOUT}s and one filesystem)${C_RESET}"
}

# Largest files under a path -> plain text
disk_files_text() {  # path min_mb
    local path=$1 mb=$2
    section "LARGEST FILES under $path (>= ${mb} MB)"
    echo
    local out
    out=$(timeout "$DISK_SCAN_TIMEOUT" find "$path" -xdev -type f -size +"${mb}"M -printf '%s\t%p\n' 2>/dev/null | sort -rn | head -25)
    if [[ -z $out ]]; then echo "  No files of that size found (or permission denied / scan timed out)."; return; fi
    local sz p
    while IFS=$'\t' read -r sz p; do fmt_bytes "$sz"; printf '  %10s  %s\n' "$REPLY" "$p"; done <<< "$out"
}

disk_report() { disk_text; }

# Ask for a directory (validated) -> DISK_PATH ; returns 1 if cancelled/invalid
disk_ask_path() {
    ui_input "Directory to analyse:" "default: $HOME   (scanning / is slow and needs confirmation)"
    local p=${REPLY:-$HOME}
    p=${p/#\~/$HOME}
    if ! validate_dir "$p"; then ui_error "Invalid directory: $VALIDATION_MSG"; return 1; fi
    p=$(cd "$p" 2>/dev/null && pwd -P) || { ui_error "Cannot enter that directory."; return 1; }
    if [[ $p == / ]]; then ui_confirm "Scanning the whole root filesystem can take a long time. Continue (limited to ${DISK_SCAN_TIMEOUT}s)?" || return 1; fi
    DISK_PATH=$p
}

disk_analyzer_main() {
    local -a items=(
        "Filesystem usage & warnings"
        "Largest folders in a directory"
        "Largest files in a directory"
        "Inode usage"
    )
    while true; do
        collect_disks
        SUBMENU_ITEMS=("${items[@]}")
        submenu "Disk Analyzer" "Root usage: ${DISK_PCT}% (warning at ${DISK_WARNING}%)"
        (( MENU_CHOICE < 0 )) && return
        case $MENU_CHOICE in
            0) view_function "Disk ${CH_ARROW} Filesystems" disk_text ;;
            1) disk_ask_path && { ui_message_nowait "Scanning" "Measuring folders in $DISK_PATH ... please wait (max ${DISK_SCAN_TIMEOUT}s)."; view_function "Disk ${CH_ARROW} Largest folders" disk_dirs_text "$DISK_PATH"; } ;;
            2) if disk_ask_path; then
                   ui_input "Minimum file size in MB:" "default 10"
                   local mb=${REPLY:-10}
                   if ! is_int_range "$mb" 1 100000; then ui_error "Size must be a whole number between 1 and 100000."; continue; fi
                   ui_message_nowait "Scanning" "Searching $DISK_PATH for files >= ${mb} MB ... please wait (max ${DISK_SCAN_TIMEOUT}s)."
                   view_function "Disk ${CH_ARROW} Largest files" disk_files_text "$DISK_PATH" "$mb"
               fi ;;
            3) view_function "Disk ${CH_ARROW} Inodes" bash -c 'df -P -i 2>/dev/null | head -20' ;;
        esac
    done
}
