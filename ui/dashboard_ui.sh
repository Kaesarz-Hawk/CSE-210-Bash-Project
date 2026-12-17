#!/usr/bin/env bash
# =============================================================================
# ui/dashboard_ui.sh - draws the live dashboard from already-collected data
# =============================================================================

DASH_CPU_HIST=() DASH_RX_HIST=() DASH_TX_HIST=()
DASH_PAUSED=0

dash_push_history() {
    DASH_CPU_HIST+=("$CPU_PCT"); DASH_RX_HIST+=("$NET_RX_TOTAL"); DASH_TX_HIST+=("$NET_TX_TOTAL")
    if (( ${#DASH_CPU_HIST[@]} > 60 )); then
        DASH_CPU_HIST=("${DASH_CPU_HIST[@]: -60}"); DASH_RX_HIST=("${DASH_RX_HIST[@]: -60}"); DASH_TX_HIST=("${DASH_TX_HIST[@]: -60}")
    fi
}

dash_draw() {
    local half=$(( (UI_W - 4 - 3) / 2 )) gw i
    gw=$(( half - 12 )); (( gw < 8 )) && gw=8
    fb_begin
    local state="${C_BGREEN}${CH_DOT} ONLINE${C_RESET}"
    (( DASH_PAUSED )) && state="${C_BYELLOW}|| PAUSED${C_RESET}"
    local clock; ts_clock; clock=$REPLY
    box_top "SENTINEL-X ${C_GRAY}${CH_ARROW}${C_RESET}${C_BCYAN} Live Dashboard" "${state}${C_GRAY} ${clock}${C_RESET}"

    fmt_duration "$UP_SEC"
    box_row "${C_BOLD}${HOST_NAME}${C_RESET} ${C_GRAY}|${C_RESET} ${OS_PRETTY} ${C_GRAY}|${C_RESET} kernel ${KERNEL_REL} ${C_GRAY}|${C_RESET} up ${REPLY} ${C_GRAY}|${C_RESET} ${ENV_KIND} ${C_GRAY}|${C_RESET} ${ARCH}"

    box_sep "RESOURCES"
    local l r d1 d2
    draw_gauge CPU "$CPU_PCT" "$gw" "$CPU_WARNING"; l=$REPLY
    draw_gauge RAM "$MEM_PCT" "$gw" "$RAM_WARNING"; r=$REPLY
    box_row2 "$l" "$r"
    fmt_kb "$MEM_USED"; local mu=$REPLY; fmt_kb "$MEM_TOTAL"; local mt=$REPLY; fmt_kb "$MEM_AVAIL"
    box_row2 "${C_GRAY}      load ${LOAD1} ${LOAD5} ${LOAD15}  ${CPU_COUNT} cores${C_RESET}" "${C_GRAY}      ${mu} / ${mt}  (${REPLY} free)${C_RESET}"
    draw_gauge SWAP "$SWAP_PCT" "$gw" "$SWAP_WARNING"; l=$REPLY
    draw_gauge DISK "$DISK_PCT" "$gw" "$DISK_WARNING"; r=$REPLY
    box_row2 "$l" "$r"
    fmt_kb "$SWAP_USED"; d1="${REPLY} / "; fmt_kb "$SWAP_TOTAL"; d1+=$REPLY
    (( SWAP_TOTAL == 0 )) && d1="no swap configured"
    fmt_kb "${DK_USED[0]:-0}"; d2=$REPLY
    box_row2 "${C_GRAY}      ${d1}${C_RESET}" "${C_GRAY}      mount ${DISK_MNT}  (warn at ${DISK_WARNING}%)${C_RESET}"

    # trends
    local sw=$(( half - 16 )); (( sw < 10 )) && sw=10
    local st=$(( ${#DASH_CPU_HIST[@]} - sw )); (( st < 0 )) && st=0
    local -a cpuh=("${DASH_CPU_HIST[@]:st}") rxh=("${DASH_RX_HIST[@]:st}") txh=("${DASH_TX_HIST[@]:st}")
    sparkline 100 "${cpuh[@]}"; local cs=$REPLY
    local max=1 v; for v in "${rxh[@]}" "${txh[@]}"; do (( v > max )) && max=$v; done
    sparkline "$max" "${rxh[@]}"; local rs=$REPLY
    fmt_rate "$NET_RX_TOTAL"; local rt=$REPLY; fmt_rate "$NET_TX_TOTAL"; local tt=$REPLY
    box_sep "TRENDS (last ${#DASH_CPU_HIST[@]} samples)"
    box_row2 "CPU   ${C_CYAN}${cs}${C_RESET}" "${C_BGREEN}${CH_DOWN}${C_RESET} ${rt}  ${C_BCYAN}${CH_UP}${C_RESET} ${tt}  ${C_GREEN}${rs}${C_RESET}"

    # cores
    if (( ${#CORE_PCT[@]} > 1 )); then
        box_sep "CPU CORES"
        local cw=26 cols per row="" n=0 shown=0 maxrows=2
        cols=$(( (UI_W - 4) / cw )); (( cols < 1 )) && cols=1
        for i in "${!CORE_PCT[@]}"; do
            (( shown >= cols * maxrows )) && break
            draw_progress_bar "${CORE_PCT[i]}" 10 "$CPU_WARNING"
            printf -v per '%-3s %s %3d%%  ' "c$i" "$REPLY" "${CORE_PCT[i]}"
            row+=$per; (( n++ )); (( shown++ ))
            if (( n == cols )); then box_row "$row"; row=""; n=0; fi
        done
        (( n > 0 )) && box_row "$row"
    fi

    # top processes
    box_sep "TOP PROCESSES (CPU)"
    local procw=$(( UI_W - 4 - 8 - 11 - 7 - 7 - 4 )); (( procw < 10 )) && procw=10
    box_row "${C_BCYAN}$(printf '%-7s %-10s %5s %5s  %s' PID USER 'CPU%' 'MEM%' COMMAND)${C_RESET}"
    local -a keyed=()
    for i in "${!P_PID[@]}"; do [[ ${P_CMD[i]} == \[* ]] || keyed+=("${P_CPU[i]}"$'\t'"$i"); done
    local rowsleft=$(( FB_MAX - FB_ROW - 5 )); (( rowsleft > 5 )) && rowsleft=5; (( rowsleft < 2 )) && rowsleft=2
    while IFS=$'\t' read -r _ i; do
        [[ -n $i ]] || continue
        cell "${P_CMD[i]}" "$procw"
        box_row "$(printf '%-7s %-10s %5s %5s  %s' "${P_PID[i]}" "${P_USER[i]:0:10}" "$(( P_CPU[i] / 10 )).$(( P_CPU[i] % 10 ))" "$(( P_MEM[i] / 10 )).$(( P_MEM[i] % 10 ))" "$REPLY")"
    done < <(printf '%s\n' "${keyed[@]}" | sort -t$'\t' -k1,1nr | head -"$rowsleft")

    # security
    box_sep "SECURITY"
    local hs; if (( ALERT_UNRES == 0 )); then hs="${C_BGREEN}No unresolved alerts${C_RESET}"
    else hs="${C_BYELLOW}${ALERT_UNRES} unresolved${C_RESET} (${C_BRED}HIGH ${ALERT_SEV_COUNT[HIGH]}${C_RESET} ${C_BYELLOW}MED ${ALERT_SEV_COUNT[MEDIUM]}${C_RESET} ${C_CYAN}LOW ${ALERT_SEV_COUNT[LOW]}${C_RESET})"; fi
    local auto="manual"; [[ $AUTO_SCAN == true ]] && auto="auto every ${SCAN_INTERVAL}s"
    box_row "${hs}   ${C_GRAY}last scan: ${SCAN_LAST_TS} (${auto})${C_RESET}"
    if [[ -n $ALERT_LATEST ]]; then trunc "$ALERT_LATEST" $(( UI_W - 14 )); box_row "${C_GRAY}latest:${C_RESET} $REPLY"
    else box_row "${C_GRAY}Scope: ${SCOPE_LABEL}${C_RESET}"; fi

    (( FB_DIRECT )) || while (( FB_ROW < FB_MAX )); do box_blank; done
    box_bottom
    draw_footer "[Q/Esc] Menu  [R] Refresh  [P] Pause  [S] Scan now  [A] Alerts  [H] Help"
    fb_flush
}
