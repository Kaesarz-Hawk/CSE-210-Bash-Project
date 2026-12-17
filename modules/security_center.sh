#!/usr/bin/env bash
# =============================================================================
# modules/security_center.sh - interactive front-end of the detection engine
# =============================================================================

sec_scan_progress() { ui_message_nowait "Security scan" "Sampling processes and network... ($1/$2)"; }

# Dialog that stays on screen while work continues (no key wait)
ui_message_nowait() { dialog_draw "$1" "$C_BCYAN" "$2"; }

sec_run_scan_interactive() {
    SCAN_PROGRESS_FN=sec_scan_progress
    sec_scan "$SUSTAINED_SAMPLES"
    SCAN_PROGRESS_FN=""
    local note msg
    msg="Scan finished at ${SCAN_LAST_TS}.

New alerts:       ${SCAN_NEW}
Updated alerts:   ${SCAN_UPDATED}"
    for note in "${SCAN_NOTES[@]}"; do msg+="

Note: $note"; done
    ui_message "Scan result" "$msg"
    (( SCAN_NEW > 0 )) && alert_manager_main
}

sec_baseline_menu() {
    baseline_load
    local info="No baseline exists yet."
    (( BL_VALID )) && info="Created: $BL_CREATED
Listening ports recorded: $BL_COUNT_L
Command names recorded:   $BL_COUNT_P
External hosts recorded:  $BL_COUNT_R"
    ui_message "Baseline" "$info

The baseline is a snapshot of 'normal for now', used to spot NEW ports, commands and hosts. It is not proof the system is clean."
    if ui_confirm "Rebuild the baseline from the current system state?

The old baseline is backed up first. Do this only when you trust the current state."; then
        collect_procs; collect_sockets
        if baseline_create; then ui_info "Baseline rebuilt ($BL_COUNT_L ports, $BL_COUNT_P commands, $BL_COUNT_R hosts)."; else ui_error "Could not write the baseline file."; fi
    fi
}

sec_allowlist_text() {
    section "ALLOWLIST"
    echo
    if [[ ! -s $SX_ALLOWLIST ]]; then echo "  Empty. Allowlist an alert from the Alert Center (W) when you have verified it is legitimate."; return; fi
    table_header "$(printf '  %-44s %-20s %s' CONDITION ADDED NOTE)"
    local fp when note
    while IFS=$'\t' read -r fp when note; do printf '  %-44s %-20s %s\n' "${fp:0:44}" "$when" "$note"; done < "$SX_ALLOWLIST"
}

sec_allowlist_menu() {
    view_function "Security ${CH_ARROW} Allowlist" sec_allowlist_text
    [[ -s $SX_ALLOWLIST ]] || return
    ui_input "Enter a condition to REMOVE from the allowlist (empty = keep all):" "copy it exactly, e.g. SEC-001:tcp/8088"
    [[ -n $REPLY ]] || return
    if alert_is_allowlisted "$REPLY"; then alert_allowlist_remove "$REPLY"; ui_info "Removed: $REPLY"
    else ui_error "That condition is not on the allowlist."; fi
}

# Auto-scanning monitor screen
sec_live_monitor() {
    local next=0 now i shown
    while true; do
        (( UI_RESIZED )) && ui_get_size
        now_epoch; now=$REPLY
        if (( now >= next )); then
            collect_cpu; collect_net
            sec_scan 1; next=$(( now + SCAN_INTERVAL ))
        fi
        alert_summary
        if ui_too_small; then draw_too_small; else
            fb_begin; ui_title_bar "Security Center ${CH_ARROW} Live Monitor"
            box_row "${C_GRAY}Scanning every ${SCAN_INTERVAL}s | last scan ${SCAN_LAST_TS} | next in $(( next - now ))s | new this scan: ${SCAN_NEW}${C_RESET}"
            box_row "${C_GRAY}Unresolved:${C_RESET} ${ALERT_UNRES}  ${C_BRED}HIGH ${ALERT_SEV_COUNT[HIGH]}${C_RESET}  ${C_BYELLOW}MEDIUM ${ALERT_SEV_COUNT[MEDIUM]}${C_RESET}  ${C_CYAN}LOW ${ALERT_SEV_COUNT[LOW]}${C_RESET}"
            box_sep "LATEST ACTIVITY"
            for i in "${!EVENT_FEED[@]}"; do :; done
            shown=0
            for (( i = ${#EVENT_FEED[@]} - 1; i >= 0; i-- )); do box_row "${EVENT_FEED[i]}"; (( shown++ )); done
            (( shown == 0 )) && box_row "${C_GRAY}No new events yet. Start a test listener (see docs/DEMO_GUIDE.md) to see detection in action.${C_RESET}"
            box_sep "UNRESOLVED ALERTS"
            local line
            while IFS= read -r line; do box_row "${line:0:UI_W-6}"; done < <(alert_list_text 12)
            while (( FB_ROW < FB_MAX )); do box_blank; done
            box_bottom
            draw_footer "[Q/Esc] Back  [S] Scan now  [A] Alert Center"
            fb_flush
        fi
        read_key 1
        case $KEY in
            s|S) next=0 ;;
            a|A) alert_manager_main ;;
            q|Q|ESC|LEFT|EOF) return ;;
        esac
    done
}

security_center_main() {
    local -a items=(
        "Run security scan now"
        "Live security monitor (auto-scan)"
        "Suspicious activity overview"
        "Alert Center"
        "Baseline: view / rebuild"
        "Allowlist (approved conditions)"
        "Detection rules & thresholds"
    )
    while true; do
        alert_summary
        SUBMENU_ITEMS=("${items[@]}")
        submenu "Security Center" "Unresolved alerts: ${ALERT_UNRES}   |   last scan: ${SCAN_LAST_TS}   |   rule-based, explainable, not an antivirus"
        (( MENU_CHOICE < 0 )) && return
        case $MENU_CHOICE in
            0) sec_run_scan_interactive ;;
            1) sec_live_monitor ;;
            2) view_function "Security ${CH_ARROW} Suspicious activity" sec_overview_text ;;
            3) alert_manager_main ;;
            4) sec_baseline_menu ;;
            5) sec_allowlist_menu ;;
            6) view_function "Security ${CH_ARROW} Rules" sec_rules_text ;;
        esac
    done
}
