#!/usr/bin/env bash
# =============================================================================
# modules/alert_manager.sh - Alert Center: list, filter, inspect, acknowledge,
# resolve, allowlist.  Status values: NEW -> ACK -> RESOLVED.
# "active" = the condition was still present at the last scan.
# =============================================================================

AL_STATUS=all AL_SEV=all AL_FILTER="" AL_IDS=()

sev_rank() { case $1 in CRITICAL) REPLY=5 ;; HIGH) REPLY=4 ;; MEDIUM) REPLY=3 ;; LOW) REPLY=2 ;; *) REPLY=1 ;; esac; }

# Plain-text list of unresolved alerts (overview + reports)
alert_list_text() {  # [max]
    local max=${1:-50} i n=0 keyed=() r
    alert_load
    for i in "${!ALERT_ROWS[@]}"; do
        alert_parse "${ALERT_ROWS[i]}"
        [[ $A_STATUS == RESOLVED ]] && continue
        sev_rank "$A_SEV"; keyed+=("$REPLY $A_LAST"$'\t'"$i")
    done
    if (( ${#keyed[@]} == 0 )); then echo "  ${C_BGREEN}No unresolved alerts.${C_RESET}"; return; fi
    while IFS=$'\t' read -r _ i; do
        (( n >= max )) && break
        alert_parse "${ALERT_ROWS[i]}"
        draw_status_badge "$A_SEV"
        local act="gone"; [[ $A_ACTIVE == 1 ]] && act="active"
        printf '  %s %-10s %-6s %-7s %s  (x%s, last %s, %s)\n' "$REPLY" "$A_ID" "$A_RULE" "$A_STATUS" "$A_DESC" "$A_COUNT" "${A_LAST:5:11}" "$act"
        (( n++ ))
    done < <(printf '%s\n' "${keyed[@]}" | sort -t$'\t' -k1,1r)
}

alert_detail_text() {  # id
    local i found=-1 pair
    alert_load
    for i in "${!ALERT_ROWS[@]}"; do alert_parse "${ALERT_ROWS[i]}"; [[ $A_ID == "$1" ]] && { found=$i; break; }; done
    (( found < 0 )) && { echo "Alert $1 not found."; return; }
    section "ALERT $A_ID"
    echo
    draw_status_badge "$A_SEV"; echo "  $REPLY  $A_DESC"
    echo
    kv "Rule" "$A_RULE"; echo "$REPLY"
    kv "Category" "$A_CAT"; echo "$REPLY"
    kv "Status" "$A_STATUS ($( [[ $A_ACTIVE == 1 ]] && echo 'condition still present' || echo 'condition not seen at last scan'))"; echo "$REPLY"
    kv "First seen" "$A_FIRST"; echo "$REPLY"
    kv "Last seen" "$A_LAST"; echo "$REPLY"
    kv "Occurrences" "$A_COUNT"; echo "$REPLY"
    echo
    section "Evidence"
    local -a pairs; IFS='|' read -ra pairs <<< "$A_EVID"
    for pair in "${pairs[@]}"; do printf '  %s%-18s%s %s\n' "$C_GRAY" "${pair%%=*}" "$C_RESET" "${pair#*=}"; done
    echo
    section "Recommended investigation"
    echo "  $A_RECO"
    echo
    echo "${C_GRAY}Fingerprint: $A_FP"
    echo "An alert is a prompt to investigate, not proof of a problem.${C_RESET}"
}

alert_build_items() {
    local i keyed=() r line act st sev_ok st_ok txt
    LV_ITEMS=() AL_IDS=()
    alert_load
    for i in "${!ALERT_ROWS[@]}"; do
        alert_parse "${ALERT_ROWS[i]}"
        case $AL_STATUS in
            active) [[ $A_ACTIVE == 1 && $A_STATUS != RESOLVED ]] || continue ;;
            all) ;;
            *) [[ $A_STATUS == "$AL_STATUS" ]] || continue ;;
        esac
        [[ $AL_SEV == all || $A_SEV == "$AL_SEV" ]] || continue
        if [[ -n $AL_FILTER ]]; then txt="$A_ID $A_RULE $A_CAT $A_DESC $A_EVID"; [[ ${txt,,} == *"${AL_FILTER,,}"* ]] || continue; fi
        keyed+=("$A_LAST"$'\t'"$i")
    done
    LV_HEADER=$(printf '%-10s %-10s %-7s %-6s %-6s %-12s %4s  %s' ID SEVERITY RULE STATUS STATE LAST NO DESCRIPTION)
    (( ${#keyed[@]} == 0 )) && return 0
    local w=$(( UI_W - 4 - 2 - 10 - 10 - 7 - 6 - 6 - 12 - 4 - 8 )); (( w < 12 )) && w=12
    while IFS=$'\t' read -r _ i; do
        alert_parse "${ALERT_ROWS[i]}"
        act="gone"; [[ $A_ACTIVE == 1 ]] && act="active"
        sev_color "$A_SEV"; local sc=$REPLY
        cell "[$A_SEV]" 10; local sv=$REPLY
        cell "$A_DESC" "$w"; local d=$REPLY
        printf -v line '%-10s %s%s%s %-7s %-6s %-6s %-12s %4s  %s' "$A_ID" "$sc" "$sv" "$C_RESET" "$A_RULE" "${A_STATUS:0:6}" "$act" "${A_LAST:5:11}" "$A_COUNT" "$d"
        [[ $A_STATUS == RESOLVED ]] && line="${C_GRAY}${line}${C_RESET}"
        LV_ITEMS+=("$line"); AL_IDS+=("$A_ID")
    done < <(printf '%s\n' "${keyed[@]}" | sort -t$'\t' -k1,1r)
}

alert_cycle() {  # varname values...
    local var=$1; shift
    local -a vals=("$@"); local i
    for i in "${!vals[@]}"; do [[ ${vals[i]} == "${!var}" ]] && break; done
    printf -v "$var" '%s' "${vals[(i + 1) % ${#vals[@]}]}"
}

alert_manager_main() {
    LV_TITLE="Alert Center"
    list_reset
    local id
    while true; do
        alert_build_items
        alert_summary
        LV_INFO=("${C_GRAY}Unresolved:${C_RESET} ${ALERT_UNRES}  (${C_BRED}H:${ALERT_SEV_COUNT[HIGH]}${C_RESET} ${C_BYELLOW}M:${ALERT_SEV_COUNT[MEDIUM]}${C_RESET} ${C_CYAN}L:${ALERT_SEV_COUNT[LOW]}${C_RESET})   ${C_GRAY}Status:${C_RESET} $AL_STATUS  ${C_GRAY}Severity:${C_RESET} $AL_SEV  ${C_GRAY}Search:${C_RESET} ${AL_FILTER:-none}")
        LV_HINT="[Enter] Detail [A]ck [R]esolve [W]hitelist [U]nresolve [F]ilter status [V]sev [/]Search [P]urge [S]can [Q]"
        LV_EMPTY="No alerts match. Run a scan (S) or change filters (F/V/C)."
        list_run 5
        id=${AL_IDS[LV_SEL]:-}
        case $KEY in
            ENTER) [[ -n $id ]] && ui_pager "Alert $id" "$(alert_detail_text "$id")" ;;
            a|A) [[ -n $id ]] && { alert_set_status "$id" ACK && log_info "acknowledged $id"; } ;;
            r|R) [[ -n $id ]] && { alert_set_status "$id" RESOLVED && log_info "resolved $id"; } ;;
            u|U) [[ -n $id ]] && alert_set_status "$id" NEW ;;
            w|W) if [[ -n $id ]]; then
                     alert_load; local i fp=""
                     for i in "${!ALERT_ROWS[@]}"; do alert_parse "${ALERT_ROWS[i]}"; [[ $A_ID == "$id" ]] && { fp=$A_FP; break; }; done
                     if ui_confirm "Allowlist this condition?

$fp

Future detections of exactly this condition will be ignored (manage in Security Center > Allowlist)."; then
                         alert_allowlist_add "$fp" "from $id"; alert_set_status "$id" RESOLVED
                     fi
                 fi ;;
            f|F) alert_cycle AL_STATUS all active NEW ACK RESOLVED; list_reset ;;
            v|V) alert_cycle AL_SEV all CRITICAL HIGH MEDIUM LOW INFO; list_reset ;;
            c|C) AL_STATUS=all AL_SEV=all AL_FILTER=""; list_reset ;;
            /) ui_input "Search alerts (id, rule, description, evidence):" "empty clears"
               if [[ -z $REPLY ]]; then AL_FILTER=""; elif is_safe_search "$REPLY"; then AL_FILTER=$REPLY; list_reset; else ui_error "Invalid search text."; fi ;;
            p|P) if ui_confirm "Delete RESOLVED alerts older than ${ALERT_RETENTION_DAYS} days? (Unresolved alerts are never deleted.)"; then
                     alert_purge_resolved "$ALERT_RETENTION_DAYS"; ui_info "Removed $REPLY alert(s)."
                 fi ;;
            s|S) ui_message_nowait "Scanning" "Running a security scan (about ${SUSTAINED_SAMPLES} seconds)..."; sec_scan "$SUSTAINED_SAMPLES" ;;
            q|Q|ESC|LEFT|EOF) return ;;
        esac
    done
}
