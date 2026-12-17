#!/usr/bin/env bash
# =============================================================================
# SENTINEL-X - Linux System Intelligence & Security Monitor
# CSE 210 Operating Systems Lab - Bash project
#
# Entry point: argument parsing, initialisation, main menu loop, shutdown.
# Run  ./main.sh --help  for command-line options.
# =============================================================================

if [ -z "${BASH_VERSINFO:-}" ] || [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
    echo "SENTINEL-X needs Bash 4 or newer (found: ${BASH_VERSION:-none})." >&2
    exit 1
fi

shopt -s extglob
set -o pipefail

SX_ROOT=$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd -P)

# Controlled module loader: one central, ordered list (no circular sourcing).
sx_load() {
    local f=$SX_ROOT/$1
    if [[ ! -r $f ]]; then echo "ERROR: missing module $1 (is the project complete?)" >&2; exit 1; fi
    # shellcheck source=/dev/null
    source "$f"
}
for _m in core/validator core/data_processor core/initializer core/event_manager core/dependency_checker \
          core/system_collector core/cleanup \
          ui/colors ui/renderer ui/components ui/navigation ui/dialogs ui/dashboard_ui \
          storage/storage_manager storage/alert_store storage/baseline_manager storage/history_manager \
          modules/hardware modules/process_manager modules/network_monitor modules/security_analyzer \
          modules/security_center modules/log_analyzer modules/disk_analyzer modules/alert_manager \
          modules/performance_history modules/health_analyzer modules/report_generator \
          modules/administration modules/dashboard; do
    sx_load "$_m.sh"
done
unset _m

usage() {
    cat <<EOF
$SX_NAME $SX_VERSION - Linux System Intelligence & Security Monitor

Usage: ./main.sh [options]

  (no options)           start the interactive terminal interface
  --check                check required/optional dependencies and exit
  --snapshot             print one plain-text dashboard snapshot and exit
  --scan                 run one security scan, print findings and exit
  --report TYPE [FMT]    write a report and exit
                         TYPE: ${REPORT_TYPES[*]}
                         FMT : txt (default), csv, html
  --collect SECONDS      record performance history for SECONDS seconds
  --no-color             disable colours      --ascii   disable Unicode drawing
  --version              show version         --help    show this help

Examples:
  ./main.sh --report full html
  ./main.sh --scan
  ./main.sh --collect 60
EOF
}

# --- non-interactive modes -----------------------------------------------------
cli_scan() {
    echo "Running security scan (sampling ${SUSTAINED_SAMPLES}s)..."
    prime_samples
    sec_scan "$SUSTAINED_SAMPLES" || { echo "Scan could not run: ${SCAN_NOTES[*]}" >&2; return 1; }
    printf 'New alerts: %s   Updated: %s\n' "$SCAN_NEW" "$SCAN_UPDATED"
    local n; for n in "${SCAN_NOTES[@]}"; do echo "Note: $n"; done
    echo
    section "Unresolved alerts"
    alert_list_text 30
}

cli_collect() {
    local secs=$1
    is_int_range "$secs" 1 86400 || die "--collect needs a number of seconds between 1 and 86400"
    echo "Recording history for ${secs}s (sample every ${HISTORY_INTERVAL}s) -> $SX_SYS_CSV"
    collect_cpu; collect_net; sleep 1
    local end=$(( SECONDS + secs ))
    while (( SECONDS < end )); do
        collect_cpu; collect_mem; collect_disks; collect_net
        hist_record force
        sleep "$HISTORY_INTERVAL"
    done
    echo "Done. $(( $(wc -l < "$SX_SYS_CSV") - 1 )) samples stored."
}

# --- main menu -------------------------------------------------------------------
MAIN_ITEMS=(
    "Dashboard                  live CPU / RAM / disk / network"
    "Hardware & OS              full system specifications"
    "Process Manager            list, search, inspect, stop"
    "Network Monitor            interfaces, ports, remote hosts"
    "Security Center            suspicious activity & alerts"
    "Disk Analyzer              usage, large files & folders"
    "System Log Analyzer        errors, warnings, services"
    "Alert Center               review and manage alerts"
    "Performance History        charts over time"
    "System Health              transparent 0-100 score"
    "Report Generator           TXT / CSV / HTML reports"
    "Administration             settings, dependencies, cleanup"
)

menu_refresh_info() {
    collect_cpu; collect_load; collect_mem; collect_disks_cached
    local half=$(( (UI_W - 4 - 3) / 2 )) gw l r
    gw=$(( half - 12 )); (( gw < 8 )) && gw=8
    draw_gauge CPU "$CPU_PCT" "$gw" "$CPU_WARNING"; l=$REPLY; draw_gauge RAM "$MEM_PCT" "$gw" "$RAM_WARNING"; r=$REPLY
    LV_INFO=("$(menu_pair "$l" "$r")")
    draw_gauge DISK "$DISK_PCT" "$gw" "$DISK_WARNING"; l=$REPLY; draw_gauge SWAP "$SWAP_PCT" "$gw" "$SWAP_WARNING"; r=$REPLY
    LV_INFO+=("$(menu_pair "$l" "$r")")
    fmt_duration "$UP_SEC"
    LV_INFO+=("${C_GRAY}${HOST_NAME} | ${OS_PRETTY} | kernel ${KERNEL_REL} | up ${REPLY} | ${ENV_KIND}${C_RESET}")
    alert_summary
    local a="${C_BGREEN}no unresolved alerts${C_RESET}"
    (( ALERT_UNRES > 0 )) && a="${C_BYELLOW}${ALERT_UNRES} unresolved alert(s)${C_RESET}"
    LV_INFO+=("Security: ${a}   ${C_GRAY}scope: ${SCOPE_LABEL:0:60}${C_RESET}")
    LV_INFO+=("")
}

menu_pair() {  # left right -> string (same layout as box_row2 but returned)
    local half=$(( (UI_W - 4 - 3) / 2 ))
    pad_to "$1" "$half"
    printf '%s %s|%s %s' "$REPLY" "$C_GRAY" "$C_RESET" "$2"
}

_DISK_CACHE_T=0
collect_disks_cached() {
    local now; now_epoch; now=$REPLY
    (( now - _DISK_CACHE_T >= 15 )) && { collect_disks; _DISK_CACHE_T=$now; }
}

first_run_baseline() {
    [[ $SECURITY_MONITOR == true ]] || return 0
    baseline_load && return 0
    ui_message "First run: security baseline" "SENTINEL-X will now record a BASELINE: a snapshot of the listening ports, running commands and external hosts visible right now.

Later scans compare against it to spot NEW things. The baseline is an observation of 'now' - it is not proof that this system is clean.

Press any key to create it."
    ui_message_nowait "Baseline" "Recording baseline..."
    collect_procs; collect_sockets
    baseline_create
    ui_info "Baseline created: ${BL_COUNT_L} listening ports, ${BL_COUNT_P} command names, ${BL_COUNT_R} external hosts."
}

open_module() {
    case $1 in
        0) dashboard_main ;;
        1) view_function "Hardware & OS" hw_text ;;
        2) process_manager_main ;;
        3) network_monitor_main ;;
        4) security_center_main ;;
        5) disk_analyzer_main ;;
        6) log_analyzer_main ;;
        7) alert_manager_main ;;
        8) performance_history_main ;;
        9) ui_message_nowait "System Health" "Measuring..."; view_function "System Health" health_text ;;
        10) report_generator_main ;;
        11) administration_main ;;
    esac
}

main_menu() {
    local sel num second
    while true; do
        LV_TITLE="Main Menu"; LV_HEADER=""
        LV_HINT="[${CH_UP}/${CH_DOWN}] Navigate  [Enter] Select  [1-9,10-12] Jump  [R] Refresh  [H] Help  [Q] Quit"
        local i; LV_ITEMS=()
        for i in "${!MAIN_ITEMS[@]}"; do
            printf -v REPLY '%s%02d%s  %s' "$C_BCYAN" $(( i + 1 )) "$C_RESET" "${MAIN_ITEMS[i]}"
            LV_ITEMS+=("$REPLY")
        done
        menu_refresh_info
        list_run "$REFRESH_INTERVAL"
        case $KEY in
            TIMEOUT|r|R) ;;
            ENTER) open_module "$LV_SEL"; LV_TITLE="" ;;
            [0-9])
                num=$KEY
                read_key 0.7; second=$KEY
                if [[ $second =~ ^[0-9]$ ]]; then num+=$second; fi
                num=$(( 10#$num ))
                if (( num >= 1 && num <= ${#MAIN_ITEMS[@]} )); then LV_SEL=$(( num - 1 )); open_module "$LV_SEL"; fi
                [[ $second == q || $second == Q ]] && return ;;
            h|H) ui_pager "Help" "$(help_text)" ;;
            q|Q|ESC|EOF) return ;;
        esac
    done
}

# --- entry point ------------------------------------------------------------------
main() {
    local mode=interactive arg1="" arg2=""
    while (( $# )); do
        case $1 in
            -h|--help)    usage; exit 0 ;;
            --version)    echo "$SX_NAME $SX_VERSION"; exit 0 ;;
            --check)      mode=check ;;
            --snapshot)   mode=snapshot ;;
            --scan)       mode=scan ;;
            --report)     mode=report
                          [[ -n ${2:-} ]] || die "--report needs a TYPE (${REPORT_TYPES[*]})"
                          arg1=$2; shift
                          if [[ ${2:-} =~ ^(txt|csv|html)$ ]]; then arg2=$2; shift; else arg2=txt; fi ;;
            --collect)    mode=collect; arg1=${2:-}; [[ -n $arg1 ]] || die "--collect needs SECONDS"; shift ;;
            --no-color)   SX_FORCE_NO_COLOR=1 ;;
            --ascii)      SX_FORCE_ASCII=1 ;;
            *)            echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
        esac
        shift
    done

    if ! check_required_deps; then
        echo "ERROR: required tools are missing: ${DEP_MISSING_REQUIRED[*]}" >&2
        echo "Install them (Ubuntu: sudo apt install procps coreutils gawk grep sed findutils) and retry." >&2
        exit 1
    fi
    init_paths
    init_dirs || exit 1
    detect_environment
    load_config
    [[ ${SX_FORCE_ASCII:-0} == 1 ]] && UNICODE=off
    collect_identity
    ui_colors_init
    ui_detect_unicode
    ui_get_size
    install_traps
    log_info "$SX_NAME $SX_VERSION started (mode=$mode, env=$ENV_KIND)"

    case $mode in
        check)    dep_report; exit $? ;;
        snapshot) UI_W=${SNAPSHOT_WIDTH:-100}; HLINE=${HLINE:0:300}; dashboard_snapshot; exit 0 ;;
        scan)     cli_scan; exit $? ;;
        collect)  cli_collect "$arg1"; exit 0 ;;
        report)
            prime_samples
            if report_generate "$arg1" "$arg2"; then echo "Report written: $REPORT_PATH"; exit 0
            else echo "ERROR: $REPORT_ERROR" >&2; exit 1; fi ;;
    esac

    # ---- interactive ----
    if [[ ! -t 0 || ! -t 1 ]]; then
        echo "SENTINEL-X interactive mode needs a terminal. Use --help for non-interactive options." >&2
        exit 1
    fi
    ui_init
    if (( ${#CONFIG_WARNINGS[@]} )); then
        ui_message "Configuration warnings" "$(printf '%s\n' "${CONFIG_WARNINGS[@]}")

Defaults are used for the rejected values." "$C_BYELLOW"
    fi
    if ui_too_small; then :; fi
    prime_samples
    first_run_baseline
    main_menu
    ui_cleanup
    echo "SENTINEL-X closed. Reports: $SX_REPORT_DIR"
}

# run only when executed (tests source this file to reuse the functions)
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi
