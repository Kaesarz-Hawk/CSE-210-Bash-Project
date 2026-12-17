#!/usr/bin/env bash
# =============================================================================
# modules/dashboard.sh - live dashboard loop
#
# Each tick: collect -> record history (if due) -> auto-scan (if due) -> draw.
# Expensive work (security scan, disk list) is rate-limited, never run on
# every redraw.
# =============================================================================

DASH_DISK_LAST=0

dash_collect() {
    collect_cpu; collect_load; collect_mem; collect_net; collect_procs
    local now; now_epoch; now=$REPLY
    if (( now - DASH_DISK_LAST >= 10 )); then collect_disks; DASH_DISK_LAST=$now; fi
    dash_push_history
    hist_record
    if [[ $AUTO_SCAN == true && $SECURITY_MONITOR == true ]] && (( now - SCAN_LAST_EPOCH >= SCAN_INTERVAL )); then
        sec_scan 1
    fi
    alert_summary
}

help_text() {
    cat <<EOF
${C_BCYAN}SENTINEL-X help${C_RESET}

${C_BOLD}Navigation${C_RESET}
  Up / Down        move selection          Enter   open / details
  PgUp / PgDn      scroll a page           Home/End  first / last
  Esc or Q         go back (Q on main menu quits)
  /                search / filter where offered
  R                refresh now             H       this help

${C_BOLD}Colours${C_RESET} always come with a text label, so the program works in monochrome.
  green = healthy   yellow = warning   red = critical   cyan = accent

${C_BOLD}Dashboard${C_RESET}   P pause, S security scan now, A open the Alert Center.
${C_BOLD}Security${C_RESET}    Alerts are explainable prompts to investigate, not malware verdicts.
             An unfamiliar port or IP is "noteworthy", never automatically malicious.
${C_BOLD}Safety${C_RESET}      Monitoring is read-only. Stopping a process always asks first and
             never uses sudo. Reports and baselines are never deleted automatically.
${C_BOLD}Scope${C_RESET}       ${SCOPE_LABEL}
${C_BOLD}Data${C_RESET}        config  $SX_CONFIG_DIR
             data    $SX_DATA_DIR
             reports $SX_REPORT_DIR
EOF
}

dashboard_main() {
    DASH_PAUSED=0
    collect_load; collect_mem; collect_cpu; collect_net; collect_procs; collect_disks
    sleep 0.3
    while true; do
        (( UI_RESIZED )) && ui_get_size
        if ui_too_small; then draw_too_small
        else
            (( DASH_PAUSED )) || dash_collect
            dash_draw
        fi
        read_key "$REFRESH_INTERVAL"
        case $KEY in
            TIMEOUT|r|R) ;;
            p|P) DASH_PAUSED=$(( 1 - DASH_PAUSED )) ;;
            s|S) SCAN_PROGRESS_FN=""; sec_scan 1; push_event "manual scan: ${SCAN_NEW} new" ;;
            a|A) alert_manager_main; LV_TITLE="" ;;
            h|H) ui_pager "Help" "$(help_text)" ;;
            q|Q|ESC|LEFT|EOF) return ;;
        esac
    done
}

# Plain-text snapshot of the dashboard for --snapshot (and documentation).
dashboard_snapshot() {
    UI_W=${SNAPSHOT_WIDTH:-100}; UI_H=60; FB_MAX=59
    collect_load; collect_mem; collect_cpu; collect_net; collect_procs; collect_disks
    sleep 0.5
    collect_cpu; collect_load; collect_mem; collect_net; collect_procs
    DASH_CPU_HIST=("$CPU_PCT" "$CPU_PCT"); DASH_RX_HIST=("$NET_RX_TOTAL"); DASH_TX_HIST=("$NET_TX_TOTAL")
    alert_summary
    FB_DIRECT=1
    dash_draw
    FB_DIRECT=0
}
