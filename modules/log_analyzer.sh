#!/usr/bin/env bash
# =============================================================================
# modules/log_analyzer.sh - read recent logs, filter by severity, search
#
# Handles: no journald, no systemd, unreadable log files (permissions).  The
# application's own log is always available as a fallback source.
# =============================================================================

LOG_SRC=""               # key of the selected source
LOG_SOURCES=()           # "key|label"

log_detect_sources() {
    LOG_SOURCES=()
    have journalctl && timeout 4 journalctl -q -n 1 --no-pager >/dev/null 2>&1 && LOG_SOURCES+=("journal|systemd journal")
    [[ -r /var/log/syslog   ]] && LOG_SOURCES+=("syslog|/var/log/syslog")
    [[ -r /var/log/messages ]] && LOG_SOURCES+=("messages|/var/log/messages")
    [[ -r /var/log/kern.log ]] && LOG_SOURCES+=("kern|/var/log/kern.log")
    [[ -r /var/log/auth.log ]] && LOG_SOURCES+=("auth|/var/log/auth.log (authentication)")
    [[ -r /var/log/secure   ]] && LOG_SOURCES+=("secure|/var/log/secure (authentication)")
    have dmesg && dmesg >/dev/null 2>&1 && LOG_SOURCES+=("dmesg|kernel ring buffer (dmesg)")
    [[ -r $SX_LOG_FILE ]] && LOG_SOURCES+=("sentinel|Sentinel-X application log")
    [[ -z $LOG_SRC && ${#LOG_SOURCES[@]} -gt 0 ]] && LOG_SRC=${LOG_SOURCES[0]%%|*}
    return 0
}

log_label() {  # key -> REPLY
    local s; REPLY=$1
    for s in "${LOG_SOURCES[@]}"; do [[ ${s%%|*} == "$1" ]] && { REPLY=${s#*|}; return; }; done
}

# Print the last N lines of a source
log_fetch() {  # key n
    case $1 in
        journal)  timeout 6 journalctl -q --no-pager -n "$2" 2>/dev/null ;;
        syslog)   tail -n "$2" /var/log/syslog 2>/dev/null ;;
        messages) tail -n "$2" /var/log/messages 2>/dev/null ;;
        kern)     tail -n "$2" /var/log/kern.log 2>/dev/null ;;
        auth)     tail -n "$2" /var/log/auth.log 2>/dev/null ;;
        secure)   tail -n "$2" /var/log/secure 2>/dev/null ;;
        dmesg)    dmesg 2>/dev/null | tail -n "$2" ;;
        sentinel) tail -n "$2" "$SX_LOG_FILE" 2>/dev/null ;;
        *)        return 1 ;;
    esac
}

LOG_ERR_RE='error|fail(ed|ure)?|critical|fatal|panic|denied|segfault|oom|crash'
LOG_WARN_RE='warn(ing)?'

# Filtered view -> text with highlighted severity
log_view_text() {  # key severity(all|error|warning) keyword n
    local key=$1 sev=$2 kw=$3 n=${4:-400} line count=0
    log_label "$key"; section "LOG: $REPLY   (filter: $sev${kw:+, keyword '$kw'})"
    echo
    local data; data=$(log_fetch "$key" 3000)
    if [[ -z $data ]]; then echo "  No data: source empty or not readable."; return; fi
    local out=""
    while IFS= read -r line; do
        case $sev in
            error)   [[ ${line,,} =~ $LOG_ERR_RE ]] || continue ;;
            warning) [[ ${line,,} =~ $LOG_WARN_RE ]] || continue ;;
        esac
        [[ -n $kw && ${line,,} != *"${kw,,}"* ]] && continue
        out+="$line"$'\n'; (( count++ ))
    done <<< "$data"
    if (( count == 0 )); then echo "  No matching lines in the last 3000 entries."; return; fi
    # keep the newest N and colour them
    while IFS= read -r line; do
        if   [[ ${line,,} =~ $LOG_ERR_RE ]];  then printf '%s%s%s\n' "$C_RED" "${line:0:300}" "$C_RESET"
        elif [[ ${line,,} =~ $LOG_WARN_RE ]]; then printf '%s%s%s\n' "$C_YELLOW" "${line:0:300}" "$C_RESET"
        else printf '%s\n' "${line:0:300}"; fi
    done < <(printf '%s' "$out" | tail -n "$n")
    echo
    echo "${C_GRAY}$count matching line(s) found; newest $n shown.${C_RESET}"
}

log_summary_text() {
    log_detect_sources
    section "LOG SUMMARY (last 3000 entries per source)"
    echo
    if (( ${#LOG_SOURCES[@]} == 0 )); then echo "  No readable log sources."; return; fi
    printf '%s\n' "$(table_header "$(printf '  %-40s %8s %9s %8s' SOURCE ERRORS WARNINGS LINES)")"
    local s key lbl data e w l
    for s in "${LOG_SOURCES[@]}"; do
        key=${s%%|*}; lbl=${s#*|}
        data=$(log_fetch "$key" 3000)
        l=0; e=0; w=0
        if [[ -n $data ]]; then
            l=$(wc -l <<< "$data")
            e=$(grep -ciE "$LOG_ERR_RE" <<< "$data"); w=$(grep -ciE "$LOG_WARN_RE" <<< "$data")
        fi
        printf '  %-40s %8s %9s %8s\n' "${lbl:0:40}" "$e" "$w" "$l"
    done
    echo
    section "Failed services"
    if collect_failed_services; then
        if (( ${#FAILED_SERVICES[@]} == 0 )); then echo "  ${C_BGREEN}No failed systemd units.${C_RESET}"
        else local u; for u in "${FAILED_SERVICES[@]}"; do echo "  ${C_BRED}FAILED${C_RESET}  $u"; done; fi
    else echo "  systemd not available here (normal on WSL without systemd) - service check skipped."; fi
    echo
    section "Authentication failures"
    if sec_collect_auth; then
        echo "  Source: $AUTH_SOURCE   failed attempts in last 5000 lines: $AUTH_TOTAL"
        local row; for row in "${AUTH_TOP[@]}"; do echo "    $row"; done
    else echo "  No readable authentication log - this check was skipped (not a sign that nothing happened)."; fi
}

log_report() { log_summary_text; }

log_analyzer_main() {
    log_detect_sources
    local kw
    while true; do
        local lbl="none"; [[ -n $LOG_SRC ]] && { log_label "$LOG_SRC"; lbl=$REPLY; }
        local -a items=(
            "Choose log source (current: $lbl)"
            "View recent entries"
            "Errors only"
            "Warnings only"
            "Search by keyword"
            "Summary of all sources & failed services"
        )
        SUBMENU_ITEMS=("${items[@]}")
        submenu "System Log Analyzer" "${#LOG_SOURCES[@]} readable source(s) detected. Missing sources are skipped, never fatal."
        (( MENU_CHOICE < 0 )) && return
        if (( MENU_CHOICE >= 1 && MENU_CHOICE <= 4 )) && [[ -z $LOG_SRC ]]; then
            ui_error "No readable log source on this system."; continue
        fi
        case $MENU_CHOICE in
            0) if (( ${#LOG_SOURCES[@]} == 0 )); then ui_error "No readable log source found."; continue; fi
               local i cur=0
               for i in "${!LOG_SOURCES[@]}"; do [[ ${LOG_SOURCES[i]%%|*} == "$LOG_SRC" ]] && cur=$i; done
               LOG_SRC=${LOG_SOURCES[(cur + 1) % ${#LOG_SOURCES[@]}]%%|*}
               log_label "$LOG_SRC"; ui_info "Log source switched to: $REPLY" ;;
            1) view_function "Logs ${CH_ARROW} recent" log_view_text "$LOG_SRC" all "" 500 ;;
            2) view_function "Logs ${CH_ARROW} errors" log_view_text "$LOG_SRC" error "" 500 ;;
            3) view_function "Logs ${CH_ARROW} warnings" log_view_text "$LOG_SRC" warning "" 500 ;;
            4) ui_input "Keyword to search for (max 64 chars):" "case-insensitive"
               kw=$REPLY
               if [[ -z $kw ]]; then continue; fi
               if ! is_safe_search "$kw"; then ui_error "Invalid search text."; continue; fi
               view_function "Logs ${CH_ARROW} search '$kw'" log_view_text "$LOG_SRC" all "$kw" 500 ;;
            5) view_function "Logs ${CH_ARROW} summary" log_summary_text ;;
        esac
    done
}
