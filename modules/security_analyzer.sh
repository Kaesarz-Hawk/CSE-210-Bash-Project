#!/usr/bin/env bash
# =============================================================================
# modules/security_analyzer.sh - rule-based security / change detection
#
# Sentinel-X is NOT an antivirus.  It compares what it sees now with a
# baseline and with configurable thresholds, then raises EXPLAINABLE alerts:
# every alert carries the rule id, severity, evidence and a recommended
# investigation step.  An unfamiliar port or IP is "noteworthy", never
# automatically "malicious".
#
# Rules (see docs/DETECTION_RULES.md)
#   SEC-001 MEDIUM  new listening port vs baseline (includes process/service)
#   SEC-002 MEDIUM  process above CPU/RAM threshold for N consecutive samples
#   SEC-003 MEDIUM  many connections to ONE remote host
#   SEC-004 HIGH    repeated failed authentication (log must be readable)
#   SEC-005 LOW     process command never seen in the baseline
#   SEC-006 LOW     connection to an external IP not present in the baseline
#   SEC-007 MEDIUM  interface traffic above threshold for N samples
#   SEC-008 HIGH    failed system service (systemd)
#   SEC-009 MEDIUM  traffic/listener on a watch-listed port
#   SEC-010 MEDIUM  one remote host touching many of OUR listening ports
# =============================================================================

declare -gA STREAK_CPU=() STREAK_MEM=() STREAK_NET=()
SCAN_NEW=0 SCAN_UPDATED=0 SCAN_FINDINGS=0 SCAN_LAST_TS="never" SCAN_LAST_EPOCH=0
SCAN_NOTES=() SCAN_RULES_RUN=() SCAN_BASELINE_CREATED=0
AUTH_AVAILABLE=0 AUTH_SOURCE="" AUTH_TOTAL=0 AUTH_TOP=()
SCAN_PROGRESS_FN=""
# very common short-lived helper commands are not reported by SEC-005 (noise reduction)
SEC_TRANSIENT_RE="^(sleep|ps|sort|awk|mawk|gawk|grep|sed|cat|ls|find|df|date|head|tail|wc|tr|cut|uniq|stat|mktemp|timeout|true|false|sh|dash|cut|tee|xargs|readlink|dirname|basename|id|uname|tput|stty)$"

SEC_RULES=(
 "SEC-001|MEDIUM|New listening port|A TCP/UDP port is listening that was not in the baseline|(baseline)"
 "SEC-002|MEDIUM|Resource-hungry process|One process stays above the CPU or RAM threshold for several samples|PROC_CPU_THRESHOLD, PROC_MEM_THRESHOLD, SUSTAINED_SAMPLES"
 "SEC-003|MEDIUM|Many connections to one host|One remote IP holds more connections than the threshold|CONN_THRESHOLD"
 "SEC-004|HIGH|Repeated failed logins|Failed-authentication lines exceed the threshold (needs readable auth log)|AUTH_FAIL_THRESHOLD"
 "SEC-005|LOW|New process command|A command name that was not running when the baseline was taken|(baseline)"
 "SEC-006|LOW|New external host|Connection to a public IP address not seen in the baseline|(baseline)"
 "SEC-007|MEDIUM|High network traffic|An interface exceeds the data-rate threshold for several samples|NET_RATE_THRESHOLD_KB, SUSTAINED_SAMPLES"
 "SEC-008|HIGH|Failed service|A systemd unit is in the failed state (systemd only)|-"
 "SEC-009|MEDIUM|Watch-listed port|Listener or connection uses a port from the watch list|SUSPICIOUS_PORTS"
 "SEC-010|MEDIUM|Possible port scan|One remote host touches many distinct local listening ports|PORTSCAN_THRESHOLD"
)

sec_note() { SCAN_NOTES+=("$1"); }

# raise an alert and keep scan counters
_raise() {
    alert_raise "$@"
    case $ALERT_LAST in
        new)               (( SCAN_NEW++ ));     (( SCAN_FINDINGS++ )) ;;
        updated|reopened)  (( SCAN_UPDATED++ )); (( SCAN_FINDINGS++ )) ;;
    esac
}

# -----------------------------------------------------------------------------
# One process sample: updates consecutive-sample streaks for SEC-002.
# -----------------------------------------------------------------------------
sec_sample_processes() {
    local i pid key cpu mem
    local -A seen=()
    collect_procs
    for i in "${!P_PID[@]}"; do
        pid=${P_PID[i]}
        [[ ${P_CMD[i]} == \[* ]] && continue            # kernel thread
        is_self_or_child "$pid" && continue             # never flag ourselves
        key="$pid:${P_START[i]}"
        if (( P_CPU[i] >= PROC_CPU_THRESHOLD * 10 )); then
            STREAK_CPU[$key]=$(( ${STREAK_CPU[$key]:-0} + 1 )); seen["c$key"]=1
            SEC_LAST_CPU[$key]="${P_COMM[i]}|$pid|${P_USER[i]}|${P_CPU[i]}"
        fi
        if (( P_MEM[i] >= PROC_MEM_THRESHOLD * 10 )); then
            STREAK_MEM[$key]=$(( ${STREAK_MEM[$key]:-0} + 1 )); seen["m$key"]=1
            SEC_LAST_MEM[$key]="${P_COMM[i]}|$pid|${P_USER[i]}|${P_MEM[i]}"
        fi
    done
    for key in "${!STREAK_CPU[@]}"; do [[ -z ${seen[c$key]:-} ]] && unset 'STREAK_CPU[$key]'; done
    for key in "${!STREAK_MEM[@]}"; do [[ -z ${seen[m$key]:-} ]] && unset 'STREAK_MEM[$key]'; done
}
declare -gA SEC_LAST_CPU=() SEC_LAST_MEM=()

sec_rule_processes() {          # SEC-002
    local key comm pid user val
    for key in "${!STREAK_CPU[@]}"; do
        (( STREAK_CPU[$key] >= SUSTAINED_SAMPLES )) || continue
        IFS='|' read -r comm pid user val <<< "${SEC_LAST_CPU[$key]}"
        _raise SEC-002 MEDIUM PERFORMANCE "Process using high CPU: $comm" "cpu:$comm" \
            "pid=$pid|command=$comm|user=$user|cpu=$(( val / 10 ))%|threshold=${PROC_CPU_THRESHOLD}%|samples=${STREAK_CPU[$key]}" \
            "Check whether this workload is expected (build, update, game). Inspect it in Process Manager before taking action."
    done
    for key in "${!STREAK_MEM[@]}"; do
        (( STREAK_MEM[$key] >= SUSTAINED_SAMPLES )) || continue
        IFS='|' read -r comm pid user val <<< "${SEC_LAST_MEM[$key]}"
        _raise SEC-002 MEDIUM PERFORMANCE "Process using high memory: $comm" "mem:$comm" \
            "pid=$pid|command=$comm|user=$user|memory=$(( val / 10 ))%|threshold=${PROC_MEM_THRESHOLD}%|samples=${STREAK_MEM[$key]}" \
            "Check for a memory leak or a large legitimate job. Inspect it in Process Manager."
    done
}

sec_rule_new_processes() {      # SEC-005
    (( BL_VALID )) || return 0
    local i comm key
    local -A done_names=()
    for i in "${!P_COMM[@]}"; do
        [[ ${P_CMD[i]} == \[* ]] && continue
        is_self_or_child "${P_PID[i]}" && continue
        comm=${P_COMM[i]// /_}
        [[ -n ${BL_PROCS[$comm]:-} || -n ${done_names[$comm]:-} ]] && continue
        [[ $comm =~ $SEC_TRANSIENT_RE ]] && continue          # ubiquitous short-lived utilities
        done_names[$comm]=1
        _raise SEC-005 LOW PROCESS "New process command observed: $comm" "$comm" \
            "pid=${P_PID[i]}|command=${P_CMD[i]:0:100}|user=${P_USER[i]}|first_seen=$(printf '%(%H:%M:%S)T' -1)" \
            "New programs are common. Confirm you started it; if not, inspect its parent and path in Process Manager."
    done
}

# -----------------------------------------------------------------------------
# Socket based rules: SEC-001 / 003 / 006 / 009 / 010
# -----------------------------------------------------------------------------
sec_rule_sockets() {
    local proto lport lip pid comm exposure
    local -A watch=() lports=()
    local p
    IFS=, read -ra _wp <<< "$SUSPICIOUS_PORTS"
    for p in "${_wp[@]}"; do watch[$p]=1; done

    # ---- listeners
    while IFS=$'\t' read -r proto lport lip pid comm; do
        [[ -n $proto ]] || continue
        lports[$lport]=1
        case $lip in
            0.0.0.0|::) exposure="all interfaces (reachable from the network)" ;;
            127.*|::1)  exposure="loopback only (this machine)" ;;
            *)          exposure="bound to $lip" ;;
        esac
        if (( BL_VALID )) && [[ -z ${BL_PORTS[$proto/$lport]:-} ]]; then          # SEC-001
            _raise SEC-001 MEDIUM NETWORK "New listening port observed: $proto/$lport" "$proto/$lport" \
                "protocol=$proto|local_address=$lip|local_port=$lport|process=$comm|pid=$pid|exposure=$exposure" \
                "Verify the service is expected (dev server? new install?). Use Network Monitor > Listening ports to inspect; allowlist it if legitimate."
        fi
        if [[ -n ${watch[$lport]:-} ]]; then                                       # SEC-009 (listener)
            _raise SEC-009 MEDIUM NETWORK "Listener on watch-listed port $proto/$lport" "listen:$proto/$lport" \
                "protocol=$proto|local_port=$lport|local_address=$lip|process=$comm|pid=$pid|exposure=$exposure" \
                "This port is commonly used by remote-access tools or legacy backdoors, but may also be a legitimate service. Confirm what owns it."
        fi
    done < <(sock_listeners)

    # ---- connections (single pass, aggregate per remote IP)
    local lip2 rip rport state uid inode pid2 comm2 rscope
    local -A conn_cnt=() conn_ports=() conn_proc=() scan_ports=() newips=()
    local new_ip_budget=15 suppressed=0 sep
    while IFS=$'\t' read -r proto lip2 lport rip rport state uid inode pid2 comm2 rscope; do
        [[ -n $proto ]] || continue
        [[ $rscope == loopback || $rscope == any ]] && continue
        conn_cnt[$rip]=$(( ${conn_cnt[$rip]:-0} + 1 ))
        [[ ${conn_ports[$rip]:-} == *" $rport "* ]] || conn_ports[$rip]+=" $rport "
        [[ -n ${conn_proc[$rip]:-} || $comm2 == - ]] || conn_proc[$rip]="$comm2"
        # inbound to one of our listening ports -> port-scan candidate
        if [[ -n ${lports[$lport]:-} ]]; then
            [[ ${scan_ports[$rip]:-} == *" $lport "* ]] || scan_ports[$rip]+=" $lport "
        fi
        # watch-listed remote port (outbound)
        if [[ -n ${watch[$rport]:-} && $state != LISTEN && $state != TIME_WAIT ]]; then   # SEC-009 (connection)
            _raise SEC-009 MEDIUM NETWORK "Connection to watch-listed port $rport" "conn:$rip:$rport" \
                "remote_ip=$rip|remote_port=$rport|remote_scope=$rscope|state=$state|process=$comm2|pid=$pid2|local_port=$lport" \
                "Check which program opened this connection and whether you expect it. A port alone does not prove malicious intent."
        fi
        # new external host                                                           # SEC-006
        if (( BL_VALID )) && [[ $rscope == external && -z ${BL_REMOTES[$rip]:-} && -z ${newips[$rip]:-} ]]; then
            newips[$rip]=1
            if (( new_ip_budget > 0 )); then
                (( new_ip_budget-- ))
                _raise SEC-006 LOW NETWORK "Connection to new external host $rip" "$rip" \
                    "remote_ip=$rip|remote_port=$rport|state=$state|process=$comm2|pid=$pid2|local_port=$lport" \
                    "An IP address alone does not prove anything. Check the owning process; most new hosts are CDNs, updates or websites you opened."
            else (( suppressed++ )); fi
        fi
    done < <(sock_connections)
    (( suppressed > 0 )) && sec_note "$suppressed additional new external host(s) not individually reported (limit 15 per scan)"

    for rip in "${!conn_cnt[@]}"; do                                                  # SEC-003
        if (( conn_cnt[$rip] >= CONN_THRESHOLD )); then
            sep=${conn_ports[$rip]}; sep=${sep//  / }
            _raise SEC-003 MEDIUM NETWORK "Many connections to one host: $rip" "$rip" \
                "remote_ip=$rip|connections=${conn_cnt[$rip]}|threshold=$CONN_THRESHOLD|remote_ports=${sep:0:60}|process=${conn_proc[$rip]:--}" \
                "Browsers and sync tools open many connections legitimately. Investigate if the process or host is unexpected."
        fi
    done
    local n
    for rip in "${!scan_ports[@]}"; do                                                # SEC-010
        sep=${scan_ports[$rip]}; sep=${sep//  / }
        read -ra _arr <<< "$sep"; n=${#_arr[@]}
        if (( n >= PORTSCAN_THRESHOLD )); then
            _raise SEC-010 MEDIUM NETWORK "Remote host touching many local ports: $rip" "$rip" \
                "remote_ip=$rip|distinct_local_ports=$n|threshold=$PORTSCAN_THRESHOLD|ports=${sep:0:60}" \
                "This pattern can indicate port scanning, or a legitimate client using several services. Review the host and consider a firewall rule (Sentinel-X never changes your firewall)."
        fi
    done
}

# -----------------------------------------------------------------------------
# SEC-007: interface traffic
# -----------------------------------------------------------------------------
sec_sample_network() {
    local i name rate key
    local -A seen=()
    for i in "${!NET_IF[@]}"; do
        name=${NET_IF[i]}; [[ $name == lo ]] && continue
        rate=$(( NET_RXRATE[i] + NET_TXRATE[i] ))
        if (( rate >= NET_RATE_THRESHOLD_KB * 1024 )); then
            STREAK_NET[$name]=$(( ${STREAK_NET[$name]:-0} + 1 )); seen[$name]=1
            SEC_LAST_NET[$name]="${NET_RXRATE[i]}|${NET_TXRATE[i]}"
        fi
    done
    for key in "${!STREAK_NET[@]}"; do [[ -z ${seen[$key]:-} ]] && unset 'STREAK_NET[$key]'; done
}
declare -gA SEC_LAST_NET=()

sec_rule_network() {
    local name rx tx r t
    for name in "${!STREAK_NET[@]}"; do
        (( STREAK_NET[$name] >= SUSTAINED_SAMPLES )) || continue
        IFS='|' read -r rx tx <<< "${SEC_LAST_NET[$name]}"
        fmt_rate "$rx"; r=$REPLY; fmt_rate "$tx"; t=$REPLY
        _raise SEC-007 MEDIUM NETWORK "High traffic on interface $name" "$name" \
            "interface=$name|rx_rate=$r|tx_rate=$t|threshold=${NET_RATE_THRESHOLD_KB} KB/s|samples=${STREAK_NET[$name]}" \
            "Large downloads, backups and streaming are normal. If nothing explains it, check Network Monitor for the busiest connections."
    done
}

# -----------------------------------------------------------------------------
# SEC-004: failed authentication (only when a log source is readable)
# -----------------------------------------------------------------------------
sec_collect_auth() {
    AUTH_AVAILABLE=0 AUTH_SOURCE="" AUTH_TOTAL=0 AUTH_TOP=()
    local lines="" f
    for f in /var/log/auth.log /var/log/secure; do
        if [[ -r $f ]]; then AUTH_SOURCE=$f; lines=$(tail -n 5000 "$f" 2>/dev/null); AUTH_AVAILABLE=1; break; fi
    done
    if (( ! AUTH_AVAILABLE )) && have journalctl; then
        lines=$(timeout 5 journalctl -q --no-pager -n 5000 2>/dev/null)
        if [[ -n $lines ]]; then AUTH_SOURCE="systemd journal"; AUTH_AVAILABLE=1; fi
    fi
    (( AUTH_AVAILABLE )) || return 1
    local fails; fails=$(grep -E 'Failed password|authentication failure|Invalid user|Failed publickey' <<< "$lines")
    if [[ -z $fails ]]; then AUTH_TOTAL=0; return 0; fi
    AUTH_TOTAL=$(wc -l <<< "$fails")
    mapfile -t AUTH_TOP < <(grep -oE '(from|rhost=)[ =]?[0-9a-fA-F:.]{3,45}' <<< "$fails" | sed -E 's/^(from|rhost=)[ =]?//' | sort | uniq -c | sort -rn | head -5)
    return 0
}

sec_rule_auth() {
    sec_collect_auth || { sec_note "Authentication logs not accessible (no readable /var/log/auth.log or journal) - SEC-004 skipped"; return 1; }
    SCAN_RULES_RUN+=(SEC-004)
    local row cnt ip
    if (( AUTH_TOTAL >= AUTH_FAIL_THRESHOLD )); then
        _raise SEC-004 HIGH AUTH "Repeated failed authentication attempts" "total" \
            "source=$AUTH_SOURCE|failed_attempts=$AUTH_TOTAL|threshold=$AUTH_FAIL_THRESHOLD|window=last 5000 log lines" \
            "Mistyped passwords and service noise cause this too. Review who is connecting; consider key-based login and rate limiting."
    fi
    for row in "${AUTH_TOP[@]}"; do
        read -r cnt ip <<< "$row"
        [[ -n $ip ]] || continue
        if (( cnt >= AUTH_FAIL_THRESHOLD )); then
            _raise SEC-004 HIGH AUTH "Failed logins from $ip" "ip:$ip" \
                "source=$AUTH_SOURCE|remote_ip=$ip|failed_attempts=$cnt|threshold=$AUTH_FAIL_THRESHOLD" \
                "Check whether this address belongs to you. An IP alone does not prove an attack; verify before blocking."
        fi
    done
}

# -----------------------------------------------------------------------------
# SEC-008: failed services
# -----------------------------------------------------------------------------
sec_rule_services() {
    collect_failed_services || { sec_note "systemd not available - SEC-008 (failed services) skipped"; return 1; }
    SCAN_RULES_RUN+=(SEC-008)
    local u
    for u in "${FAILED_SERVICES[@]}"; do
        _raise SEC-008 HIGH SERVICE "Service in failed state: $u" "$u" \
            "unit=$u|state=failed|source=systemctl --failed" \
            "Run 'systemctl status $u' and 'journalctl -u $u' to see why it failed."
    done
}

# -----------------------------------------------------------------------------
# Full scan.  SAMPLES > 1 repeats the process/network sampling so "sustained"
# rules can fire within one scan.
# -----------------------------------------------------------------------------
sec_scan() {  # [samples]
    local n=${1:-1} s
    SCAN_NEW=0 SCAN_UPDATED=0 SCAN_FINDINGS=0 SCAN_NOTES=() SCAN_RULES_RUN=() SCAN_BASELINE_CREATED=0
    SEEN_FP=()
    if [[ $SECURITY_MONITOR != true ]]; then sec_note "Security monitoring is disabled in settings"; return 1; fi

    for (( s = 1; s <= n; s++ )); do
        [[ -n $SCAN_PROGRESS_FN ]] && "$SCAN_PROGRESS_FN" "$s" "$n"
        collect_cpu; collect_net
        sec_sample_processes
        sec_sample_network
        (( s < n )) && sleep 1
    done
    collect_sockets || sec_note "Socket table unavailable on this system"

    if ! baseline_load; then
        if baseline_exists; then
            sec_note "Baseline file was invalid; a new baseline was created (old one kept as .bak)"
        fi
        baseline_create && SCAN_BASELINE_CREATED=1
        sec_note "No baseline existed: observations were recorded as the baseline (a snapshot of 'now', not proof the system is clean). Comparison rules start with the next scan."
    fi

    SCAN_RULES_RUN+=(SEC-002 SEC-003 SEC-007 SEC-009 SEC-010)
    sec_rule_processes
    sec_rule_network
    sec_rule_sockets
    if (( BL_VALID && ! SCAN_BASELINE_CREATED )); then
        SCAN_RULES_RUN+=(SEC-001 SEC-005 SEC-006)
        sec_rule_new_processes
    fi
    sec_rule_auth
    sec_rule_services
    alert_sync_active "${SCAN_RULES_RUN[@]}"

    now_epoch; SCAN_LAST_EPOCH=$REPLY; ts_clock; SCAN_LAST_TS=$REPLY
    log_info "scan complete: new=$SCAN_NEW updated=$SCAN_UPDATED"
    return 0
}

# -----------------------------------------------------------------------------
# Text views (shared by screen and reports)
# -----------------------------------------------------------------------------
sec_rules_text() {
    local r id sev name desc setting
    section "DETECTION RULES"
    echo
    printf '%s\n' "Rule-based and explainable. Thresholds come from Administration > Settings."
    printf '%s\n\n' "Alerts show evidence; none of them is proof of compromise."
    for r in "${SEC_RULES[@]}"; do
        IFS='|' read -r id sev name desc setting <<< "$r"
        draw_status_badge "$sev"
        printf '%s %s%-6s%s %s\n' "$REPLY" "$C_BOLD" "$id" "$C_RESET" "$name"
        printf '           %s\n' "$desc"
        printf '           %sconfig: %s%s\n\n' "$C_GRAY" "$setting" "$C_RESET"
    done
    printf 'Current thresholds: CPU>=%s%% RAM>=%s%% x%s samples | connections>=%s | scan ports>=%s | traffic>=%s KB/s | failed logins>=%s\n' \
        "$PROC_CPU_THRESHOLD" "$PROC_MEM_THRESHOLD" "$SUSTAINED_SAMPLES" "$CONN_THRESHOLD" "$PORTSCAN_THRESHOLD" "$NET_RATE_THRESHOLD_KB" "$AUTH_FAIL_THRESHOLD"
    printf 'Watch-listed ports: %s\n' "$SUSPICIOUS_PORTS"
}

# Flags for a listening port -> REPLY
sec_port_flags() {  # proto port ip
    local f=""
    local -A w=()
    local p; IFS=, read -ra _w <<< "$SUSPICIOUS_PORTS"; for p in "${_w[@]}"; do w[$p]=1; done
    [[ -n ${w[$2]:-} ]] && f+="WATCH "
    (( BL_VALID )) && [[ -z ${BL_PORTS[$1/$2]:-} ]] && f+="NEW "
    case $3 in 0.0.0.0|::) f+="EXPOSED " ;; esac
    REPLY=${f% }
}

# Suspicious-activity overview: the data behind "what is going on right now?"
sec_overview_text() {
    collect_sockets; baseline_load; collect_net; primary_iface
    section "SUSPICIOUS ACTIVITY OVERVIEW"
    echo
    kv "Scope" "$SCOPE_LABEL"; echo "$REPLY"
    if (( BL_VALID )); then kv "Baseline" "created $BL_CREATED (ports: $BL_COUNT_L, commands: $BL_COUNT_P, hosts: $BL_COUNT_R)"
    else kv "Baseline" "not created yet - run a scan first"; fi
    echo "$REPLY"
    kv "Watch ports" "$SUSPICIOUS_PORTS"; echo "$REPLY"
    echo
    section "Listening ports  (flags: NEW = not in baseline, WATCH = watch-listed, EXPOSED = all interfaces)"
    table_header "$(printf '%-5s %-6s %-22s %-7s %-18s %s' PROTO PORT ADDRESS PID PROCESS FLAGS)"
    local proto lport lip pid comm n=0
    while IFS=$'\t' read -r proto lport lip pid comm; do
        [[ -n $proto ]] || continue
        sec_port_flags "$proto" "$lport" "$lip"
        local fl=$REPLY col=""
        [[ $fl == *WATCH* ]] && col=$C_BRED; [[ -z $col && $fl == *NEW* ]] && col=$C_BYELLOW
        printf '%s%-5s %-6s %-22s %-7s %-18s %s%s\n' "$col" "$proto" "$lport" "$lip" "$pid" "${comm:0:18}" "$fl" "$C_RESET"
        (( n++ ))
    done < <(sock_listeners)
    (( n == 0 )) && echo "  (no listening sockets visible)"
    echo
    section "External hosts this machine is talking to"
    table_header "$(printf '%-40s %-6s %-18s %-14s %s' REMOTE-IP CONNS PROCESS 'REMOTE PORTS' FLAGS)"
    net_group_remotes | while IFS=$'\t' read -r ip cnt ports proc scope; do
        local fl="" col=""
        (( BL_VALID )) && [[ -z ${BL_REMOTES[$ip]:-} && $scope == external ]] && { fl+="NEW "; col=$C_BYELLOW; }
        printf '%s%-40s %-6s %-18s %-14s %s%s\n' "$col" "$ip" "$cnt" "${proc:0:18}" "${ports:0:14}" "$fl" "$C_RESET"
    done
    echo
    section "Authentication failures"
    if sec_collect_auth; then
        kv "Source" "$AUTH_SOURCE"; echo "$REPLY"
        kv "Failed attempts" "$AUTH_TOTAL (last 5000 lines)"; echo "$REPLY"
        local row; for row in "${AUTH_TOP[@]}"; do printf '  %s\n' "$row"; done
    else
        echo "  Not available: no readable /var/log/auth.log or journal on this system."
        echo "  (Normal on WSL without sshd. Not a sign that nothing happened.)"
    fi
    echo
    section "Unresolved alerts"
    alert_list_text 12
}
