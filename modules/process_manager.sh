#!/usr/bin/env bash
# =============================================================================
# modules/process_manager.sh - list, sort, search, inspect and (safely) signal
#
# Safety rules (docs/FEATURES.md section 3):
#   * nothing is ever terminated automatically
#   * PIDs are validated; the process identity (start time + name) is
#     re-checked immediately before signalling, so a recycled PID is never hit
#   * Sentinel-X itself, its parents, PID 1 and kernel threads are protected
#   * SIGTERM first; SIGKILL only as a separately confirmed escalation
# =============================================================================

PM_SORT=cpu PM_FILTER="" PM_TREE=0 PM_SEL_PID="" PM_ORDER=()
declare -gA _KIDS=()
TREE_ORDER=()

proc_state_name() {  # letter -> REPLY
    case $1 in
        R) REPLY="Running" ;;      S) REPLY="Sleeping" ;;     D) REPLY="Disk wait (uninterruptible)" ;;
        Z) REPLY="Zombie (finished, waiting for parent)" ;;   T|t) REPLY="Stopped" ;;
        I) REPLY="Idle kernel thread" ;;   X) REPLY="Dead" ;;   *) REPLY="Other ($1)" ;;
    esac
}

# Identity of a live PID -> ID_START ID_COMM ID_UID.  Returns 1 if it is gone.
proc_identity() {
    local line tmp rest k v
    local -a f
    [[ -r /proc/$1/stat ]] || return 1
    { IFS= read -r line < "/proc/$1/stat"; } 2>/dev/null || return 1
    tmp=${line#*\(}; ID_COMM=${tmp%\)*}; rest=${line##*\) }
    read -ra f <<< "$rest"
    ID_START=${f[19]:-}
    ID_UID=0
    { while read -r k v _; do [[ $k == Uid: ]] && { ID_UID=$v; break; }; done < "/proc/$1/status"; } 2>/dev/null
    [[ -n $ID_START ]]
}

_tree_walk() {  # index depth
    local idx=$1 depth=$2 c
    TREE_ORDER+=("$idx:$depth")
    (( depth >= 14 )) && return
    for c in ${_KIDS[${P_PID[idx]}]:-}; do _tree_walk "$c" $(( depth + 1 )); done
}

proc_build_items() {
    local i key sort_args line txt prefix d
    collect_procs
    local -a idxs=()
    LV_ITEMS=() PM_ORDER=()

    if (( PM_TREE )); then
        _KIDS=(); TREE_ORDER=()
        for i in "${!P_PID[@]}"; do
            [[ -n ${IDX_OF[${P_PPID[i]}]:-} && ${P_PPID[i]} != 0 && ${P_PID[i]} != "${P_PPID[i]}" ]] && _KIDS[${P_PPID[i]}]+=" $i"
        done
        for i in "${!P_PID[@]}"; do
            if [[ -z ${IDX_OF[${P_PPID[i]}]:-} || ${P_PPID[i]} == 0 ]]; then _tree_walk "$i" 0; fi
        done
    else
        local -a keyed=()
        for i in "${!P_PID[@]}"; do
            case $PM_SORT in
                cpu)  key=${P_CPU[i]} ;;   mem) key=${P_MEM[i]} ;;
                pid)  key=${P_PID[i]} ;;   time) key=${P_ETIME[i]} ;;
                name) key=${P_COMM[i],,} ;;
            esac
            keyed+=("$key"$'\t'"$i")
        done
        case $PM_SORT in
            pid)  sort_args=(-t$'\t' -k1,1n) ;;
            name) sort_args=(-t$'\t' -k1,1) ;;
            *)    sort_args=(-t$'\t' -k1,1nr) ;;
        esac
        TREE_ORDER=()
        while IFS=$'\t' read -r _ i; do TREE_ORDER+=("$i:0"); done < <(printf '%s\n' "${keyed[@]}" | sort "${sort_args[@]}")
    fi

    local entry cpu mem rss etime cmd
    local procw=$(( UI_W - 4 - 2 - 7 - 11 - 2 - 6 - 6 - 9 - 9 - 8 ))
    (( procw < 10 )) && procw=10
    LV_HEADER=$(printf '%-7s %-10s %-2s %5s %5s %9s %9s %s' PID USER ST 'CPU%' 'MEM%' RSS TIME COMMAND)
    for entry in "${TREE_ORDER[@]}"; do
        i=${entry%%:*}; d=${entry##*:}
        cmd=${P_CMD[i]}
        if [[ -n $PM_FILTER ]]; then
            txt="${P_PID[i]} ${P_USER[i]} ${P_COMM[i]} ${cmd}"
            [[ ${txt,,} == *"${PM_FILTER,,}"* ]] || continue
        fi
        prefix=""; (( d > 0 )) && { prefix=${SPACES:0:d*2}; prefix+="${B_BL}${B_H}"; }
        printf -v cpu '%d.%d' $(( P_CPU[i] / 10 )) $(( P_CPU[i] % 10 ))
        printf -v mem '%d.%d' $(( P_MEM[i] / 10 )) $(( P_MEM[i] % 10 ))
        fmt_kb "${P_RSS[i]}"; rss=$REPLY
        fmt_duration "${P_ETIME[i]}"; etime=$REPLY
        cell "${P_USER[i]}" 10; local uc=$REPLY
        cell "${prefix}${cmd}" "$procw"; local cc=$REPLY
        local col=""
        (( P_CPU[i] >= PROC_CPU_THRESHOLD * 10 )) && col=$C_BRED
        [[ -z $col && ${P_STATE[i]} == Z ]] && col=$C_BYELLOW
        printf -v line '%-7s %s %-2s %5s %5s %9s %9s %s' "${P_PID[i]}" "$uc" "${P_STATE[i]}" "$cpu" "$mem" "$rss" "$etime" "$cc"
        LV_ITEMS+=("${col}${line}${C_RESET}")
        PM_ORDER+=("$i")
    done
}

# -----------------------------------------------------------------------------
# Detail text for one PID
# -----------------------------------------------------------------------------
proc_detail_text() {  # pid
    local pid=$1 i=${IDX_OF[$1]:-}
    if [[ -z $i ]]; then echo "Process $pid is no longer running."; return; fi
    local ppid=${P_PPID[i]} exe cwd cmdline parent_name child
    exe=$(readlink "/proc/$pid/exe" 2>/dev/null); [[ -n $exe ]] || exe="(not accessible)"
    cwd=$(readlink "/proc/$pid/cwd" 2>/dev/null); [[ -n $cwd ]] || cwd="(not accessible)"
    parent_name="-"; [[ -n ${IDX_OF[$ppid]:-} ]] && parent_name=${P_COMM[${IDX_OF[$ppid]}]}
    proc_state_name "${P_STATE[i]}"; local st=$REPLY
    fmt_kb "${P_RSS[i]}"; local rss=$REPLY; fmt_duration "${P_ETIME[i]}"; local up=$REPLY

    section "PROCESS $pid  ${P_COMM[i]}"
    echo
    kv "PID / PPID" "$pid / $ppid ($parent_name)"; echo "$REPLY"
    kv "User" "${P_USER[i]} (uid ${P_UID[i]})"; echo "$REPLY"
    kv "State" "${P_STATE[i]} - $st"; echo "$REPLY"
    kv "CPU" "$(( P_CPU[i] / 10 )).$(( P_CPU[i] % 10 ))% of one core (sampled)"; echo "$REPLY"
    kv "Memory" "$(( P_MEM[i] / 10 )).$(( P_MEM[i] % 10 ))% ($rss resident)"; echo "$REPLY"
    kv "Threads" "${P_THREADS[i]}"; echo "$REPLY"
    kv "Running for" "$up"; echo "$REPLY"
    kv "Executable" "$exe"; echo "$REPLY"
    kv "Working dir" "$cwd"; echo "$REPLY"
    kv "Command line" "${P_CMD[i]:0:300}"; echo "$REPLY"
    echo
    section "Parent chain"
    local cur=$pid depth=0 chain=""
    while [[ -n $cur && $cur -gt 0 && $depth -lt 10 ]]; do
        local ci=${IDX_OF[$cur]:-}; [[ -n $ci ]] || break
        chain="${P_COMM[ci]}($cur)${chain:+ <- $chain}"
        cur=${P_PPID[ci]}; (( depth++ ))
    done
    echo "  $chain"
    echo
    section "Child processes"
    local n=0
    for child in "${!P_PID[@]}"; do
        if [[ ${P_PPID[child]} == "$pid" ]]; then
            printf '  %-7s %-10s %s\n' "${P_PID[child]}" "${P_USER[child]}" "${P_COMM[child]}"; (( n++ ))
        fi
    done
    (( n == 0 )) && echo "  (none)"
    echo
    section "Network sockets owned by this process"
    if [[ -r $SX_SOCK_FILE ]]; then
        local out
        out=$(awk -F'\t' -v p="$pid" '$9==p {printf "  %-4s %-22s -> %-24s %s\n", $1, $2":"$3, ($5>0?$4":"$5:"-"), $6}' "$SX_SOCK_FILE")
        [[ -n $out ]] && echo "$out" || echo "  (none visible)"
    else echo "  (socket table not collected)"; fi
}

# -----------------------------------------------------------------------------
# Signalling (SIGTERM / SIGKILL) with every safety check
# -----------------------------------------------------------------------------
proc_is_protected() {  # pid -> REPLY reason, return 0 if protected
    local pid=$1 cur
    if [[ $pid == "$$" ]];   then REPLY="This is Sentinel-X itself."; return 0; fi
    cur=$$
    local depth=0
    while [[ -n $cur && $cur -gt 1 && $depth -lt 10 ]]; do
        [[ $cur == "$pid" ]] && { REPLY="This process is a parent of Sentinel-X (it would close this program)."; return 0; }
        cur=${PPID_OF[$cur]:-}; (( depth++ ))
    done
    if [[ $pid == 1 ]]; then REPLY="PID 1 is the init process; stopping it would shut down the system."; return 0; fi
    local i=${IDX_OF[$pid]:-}
    if [[ -n $i && ${P_CMD[i]} == \[* ]]; then REPLY="Kernel threads cannot be terminated."; return 0; fi
    return 1
}

proc_wait_gone() {  # pid seconds
    local t=$(( $2 * 5 ))
    while (( t-- > 0 )); do [[ -d /proc/$1 ]] || return 0; sleep 0.2; done
    [[ -d /proc/$1 ]] && return 1 || return 0
}

proc_signal_flow() {  # pid expected_start expected_comm
    local pid=$1 exp_start=$2 exp_comm=$3 reason
    if ! is_valid_pid "$pid"; then ui_error "'$pid' is not a valid process ID."; return 1; fi
    if proc_is_protected "$pid"; then ui_error "Refused: $REPLY"; return 1; fi
    if ! proc_identity "$pid"; then ui_error "Process $pid no longer exists (it already exited). Nothing was signalled."; return 1; fi
    if [[ $ID_START != "$exp_start" || $ID_COMM != "$exp_comm" ]]; then
        ui_error "PID $pid now belongs to a DIFFERENT process (the PID was reused). Nothing was signalled."; return 1
    fi
    if (( ID_UID != CURRENT_UID && ! UID_IS_ROOT )); then
        ui_error "Permission denied: process $pid belongs to ${UID_NAME[$ID_UID]:-uid $ID_UID}. You can only stop your own processes (Sentinel-X does not use sudo)."; return 1
    fi
    local msg="Send SIGTERM (polite stop request) to:

  PID $pid   $exp_comm   (user ${UID_NAME[$ID_UID]:-$ID_UID})

The program may save its work and exit. Unsaved data in that program could be lost."
    if (( ID_UID == 0 )) || [[ $exp_comm =~ ^(systemd|sshd|dbus-daemon|NetworkManager|Xorg|gnome-shell|login|init|cron|wslservice)$ ]]; then
        ui_confirm_typed "$msg

This looks like a SYSTEM process. Stopping it may break the system." "TERM" || { return 1; }
    else
        ui_confirm "$msg" || return 1
    fi
    # identity re-check right before the signal
    if ! proc_identity "$pid" || [[ $ID_START != "$exp_start" ]]; then ui_error "The process changed while confirming. Nothing was signalled."; return 1; fi
    local err
    if ! err=$(kill -TERM "$pid" 2>&1); then ui_error "Could not signal $pid: ${err##*: }"; log_warn "SIGTERM failed pid=$pid: $err"; return 1; fi
    log_info "SIGTERM sent to pid=$pid comm=$exp_comm"
    if proc_wait_gone "$pid" 3; then ui_info "Process $pid ($exp_comm) has exited."; return 0; fi
    if ui_confirm "Process $pid ($exp_comm) is still running after SIGTERM.

Escalate with SIGKILL? This forces the process to stop immediately and cannot be caught or cleaned up."; then
        if ! proc_identity "$pid" || [[ $ID_START != "$exp_start" ]]; then ui_info "The process has already exited."; return 0; fi
        if err=$(kill -KILL "$pid" 2>&1); then log_info "SIGKILL sent to pid=$pid"; proc_wait_gone "$pid" 2; ui_info "SIGKILL sent to $pid."
        else ui_error "Could not kill $pid: ${err##*: }"; fi
    fi
}

# -----------------------------------------------------------------------------
# Interactive screen
# -----------------------------------------------------------------------------
process_manager_main() {
    LV_TITLE="Process Manager"
    list_reset
    local sorts=(cpu mem pid time name) idx pid i
    while true; do
        proc_build_items
        # keep the same process selected after a refresh
        if [[ -n $PM_SEL_PID ]]; then
            for idx in "${!PM_ORDER[@]}"; do [[ ${P_PID[${PM_ORDER[idx]}]} == "$PM_SEL_PID" ]] && { LV_SEL=$idx; break; }; done
        fi
        collect_load; collect_mem
        local mode="sort: $PM_SORT"; (( PM_TREE )) && mode="tree view"
        LV_INFO=("${C_GRAY}Processes:${C_RESET} ${PROC_COUNT}  ${C_GRAY}Load:${C_RESET} ${LOAD1} ${LOAD5} ${LOAD15}  ${C_GRAY}RAM:${C_RESET} ${MEM_PCT}%  ${C_GRAY}View:${C_RESET} ${mode}  ${C_GRAY}Filter:${C_RESET} ${PM_FILTER:-none}")
        LV_HINT="[Enter] Details [K] Terminate [S] Sort [T] Tree [/] Search [C] Clear [R] Refresh [Q] Back"
        list_run "$REFRESH_INTERVAL"
        i=${PM_ORDER[LV_SEL]:-}
        [[ -n $i ]] && PM_SEL_PID=${P_PID[i]} || PM_SEL_PID=""
        case $KEY in
            TIMEOUT|r|R) ;;
            ENTER) [[ -n $i ]] && ui_pager "Process ${P_PID[i]} details" "$(proc_detail_text "${P_PID[i]}")" ;;
            k|K)   if [[ -n $i ]]; then proc_signal_flow "${P_PID[i]}" "${P_START[i]}" "${P_COMM[i]}"; else ui_error "No process selected."; fi ;;
            s|S)   for idx in "${!sorts[@]}"; do [[ ${sorts[idx]} == "$PM_SORT" ]] && break; done
                   PM_SORT=${sorts[(idx + 1) % ${#sorts[@]}]}; PM_TREE=0; list_reset ;;
            t|T)   PM_TREE=$(( 1 - PM_TREE )); list_reset ;;
            /)     ui_input "Search by name, user, PID or command (max 64 chars):" "empty input clears the search"
                   if [[ -z $REPLY ]]; then PM_FILTER=""
                   elif is_safe_search "$REPLY"; then PM_FILTER=$REPLY; list_reset
                   else ui_error "Invalid search text."; fi ;;
            c|C)   PM_FILTER=""; list_reset ;;
            q|Q|ESC|LEFT|EOF) return ;;
        esac
    done
}

# Plain-text process report (top consumers)
proc_report() {
    collect_load; collect_mem; collect_procs; sleep 0.5; collect_procs
    section "PROCESS REPORT"
    echo
    kv "Total processes" "$PROC_COUNT"; echo "$REPLY"
    local i key
    local -a keyed=()
    section "Top 15 by CPU"
    table_header "$(printf '%-7s %-10s %5s %5s %9s  %s' PID USER 'CPU%' 'MEM%' RSS COMMAND)"
    for i in "${!P_PID[@]}"; do keyed+=("${P_CPU[i]}"$'\t'"$i"); done
    while IFS=$'\t' read -r _ i; do
        fmt_kb "${P_RSS[i]}"
        printf '%-7s %-10s %5s %5s %9s  %s\n' "${P_PID[i]}" "${P_USER[i]:0:10}" "$(( P_CPU[i] / 10 )).$(( P_CPU[i] % 10 ))" "$(( P_MEM[i] / 10 )).$(( P_MEM[i] % 10 ))" "$REPLY" "${P_CMD[i]:0:60}"
    done < <(printf '%s\n' "${keyed[@]}" | sort -t$'\t' -k1,1nr | head -15)
    echo
    section "Top 15 by memory"
    table_header "$(printf '%-7s %-10s %5s %5s %9s  %s' PID USER 'CPU%' 'MEM%' RSS COMMAND)"
    keyed=(); for i in "${!P_PID[@]}"; do keyed+=("${P_MEM[i]}"$'\t'"$i"); done
    while IFS=$'\t' read -r _ i; do
        fmt_kb "${P_RSS[i]}"
        printf '%-7s %-10s %5s %5s %9s  %s\n' "${P_PID[i]}" "${P_USER[i]:0:10}" "$(( P_CPU[i] / 10 )).$(( P_CPU[i] % 10 ))" "$(( P_MEM[i] / 10 )).$(( P_MEM[i] % 10 ))" "$REPLY" "${P_CMD[i]:0:60}"
    done < <(printf '%s\n' "${keyed[@]}" | sort -t$'\t' -k1,1nr | head -15)
}
