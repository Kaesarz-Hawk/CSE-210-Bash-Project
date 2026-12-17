#!/usr/bin/env bash
# =============================================================================
# modules/administration.sh - settings, dependencies, baseline, cleanup, logs
# =============================================================================

admin_settings_menu() {
    local k i
    while true; do
        LV_ITEMS=()
        for k in "${SETTING_KEYS[@]}"; do LV_ITEMS+=("$(printf '%-24s %s' "$k" "${!k}")"); done
        LV_TITLE="Administration ${CH_ARROW} Settings"
        LV_HEADER=$(printf '%-24s %s' SETTING VALUE)
        LV_INFO=("${C_GRAY}Select a setting and press Enter to change it. Values are validated before saving.${C_RESET}")
        LV_HINT="[${CH_UP}/${CH_DOWN}] Move [Enter] Edit [D] Reset all to defaults [Q/Esc] Back"
        list_run
        k=${SETTING_KEYS[LV_SEL]}
        case $KEY in
            ENTER)
                validate_setting "$k" "${!k}" >/dev/null
                ui_input "New value for $k (current: ${!k}):" "empty input cancels"
                if [[ -n $REPLY ]]; then
                    if validate_setting "$k" "$REPLY"; then
                        printf -v "$k" '%s' "$REPLY"
                        save_config && log_info "setting $k changed" || ui_error "Could not save settings file."
                    else
                        validate_setting "$k" "$REPLY"; ui_error "Rejected: $k $VALIDATION_MSG"
                    fi
                fi ;;
            d|D) if ui_confirm "Reset ALL settings to their defaults?"; then settings_defaults; save_config; ui_info "Defaults restored."; fi ;;
            q|Q|ESC|LEFT|EOF) LV_INFO=(); return ;;
        esac
    done
}

admin_cleanup_menu() {
    local prev; prev=$(storage_cleanup_preview)
    if [[ -z $prev ]]; then ui_info "Nothing to clean: no data is older than the retention settings."; return; fi
    if ui_confirm "The following old data would be removed:

$prev

Reports and active/unresolved alerts are NEVER removed. Proceed?"; then
        alert_purge_resolved "$ALERT_RETENTION_DAYS"; local a=$REPLY
        hist_prune; local h=$REPLY
        rm -f "$SX_LOG_FILE.1" 2>/dev/null
        ui_info "Cleaned: $a alert(s), $h history row(s), old rotated log."
    fi
}

admin_paths_text() {
    section "ABOUT & PATHS"
    echo
    kv "Version" "$SX_NAME $SX_VERSION"; echo "$REPLY"
    kv "Install dir" "$SX_ROOT"; echo "$REPLY"
    kv "Configuration" "$SX_CONFIG_FILE"; echo "$REPLY"
    kv "Baseline" "$SX_BASELINE_FILE"; echo "$REPLY"
    kv "Alerts (state)" "$SX_ALERT_STATE"; echo "$REPLY"
    kv "Alerts (log)" "$SX_ALERT_JSONL"; echo "$REPLY"
    kv "History" "$SX_HISTORY_DIR"; echo "$REPLY"
    kv "Application log" "$SX_LOG_FILE"; echo "$REPLY"
    kv "Reports" "$SX_REPORT_DIR"; echo "$REPLY"
    echo
    echo "Data stays on this machine; nothing is uploaded. Stored: performance samples, alerts"
    echo "(may include process names, local/remote IPs and ports) - keep screenshots free of private data."
    if (( ${#CONFIG_WARNINGS[@]} )); then echo; section "Config warnings"; printf '  %s\n' "${CONFIG_WARNINGS[@]}"; fi
}

admin_log_text() {
    section "APPLICATION LOG (last 200 lines)"
    echo
    if [[ -r $SX_LOG_FILE ]]; then tail -n 200 "$SX_LOG_FILE"; else echo "  (log is empty)"; fi
}

administration_main() {
    local -a items=(
        "Settings (view / edit thresholds & intervals)"
        "Dependency & version status"
        "Rebuild security baseline"
        "Clean old data (preview first)"
        "View application log"
        "About & storage paths"
    )
    while true; do
        SUBMENU_ITEMS=("${items[@]}")
        submenu "Administration" "Changes that remove data always ask for confirmation"
        (( MENU_CHOICE < 0 )) && return
        case $MENU_CHOICE in
            0) admin_settings_menu ;;
            1) view_function "Administration ${CH_ARROW} Dependencies" dep_report ;;
            2) sec_baseline_menu ;;
            3) admin_cleanup_menu ;;
            4) view_function "Administration ${CH_ARROW} Log" admin_log_text ;;
            5) view_function "Administration ${CH_ARROW} About" admin_paths_text ;;
        esac
    done
}
