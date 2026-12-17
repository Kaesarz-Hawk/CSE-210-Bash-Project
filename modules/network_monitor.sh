#!/usr/bin/env bash
# =============================================================================
# modules/network_monitor.sh - interfaces, sockets, remote hosts, live traffic
#
# Scope note: inside WSL this shows the Linux environment's own network
# namespace.  It does NOT show Windows host traffic (and says so on screen).
# =============================================================================

NV_RAW=() NV_MODE=all NV_FILTER=""

# Remote hosts grouped: ip<TAB>connections<TAB>ports<TAB>process<TAB>scope
net_group_remotes() {
    [[ -r $SX_SOCK_FILE ]] || return 0
    awk -F'\t' '
        $1=="tcp" && $6!="LISTEN" && $5>0 && $11!="loopback" && $11!="any" {
            c[$4]++
            if (!(($4,$5) in pp)) { pp[$4,$5]=1; ports[$4]=ports[$4] (ports[$4]==""?"":",") $5 }
            if ($10!="-" && proc[$4]=="") proc[$4]=$10
            sc[$4]=$11
        }
        END { for (i in c) print i "\t" c[i] "\t" ports[i] "\t" (proc[i]==""?"-":proc[i]) "\t" sc[i] }
    ' "$SX_SOCK_FILE" | sort -t$'\t' -k2,2nr
}

# "ip:port" with IPv6 bracketed -> REPLY
fmt_endpoint() {  # ip port
    if [[ $1 == *:* ]]; then REPLY="[$1]:$2"; else REPLY="$1:$2"; fi
}

# Addresses of one interface -> REPLY (uses `ip` when installed)
iface_addrs() {  # name
    REPLY=""
    if have ip; then
        local line fam addr out=""
        while read -r _ _ fam addr _; do
            [[ $fam == inet || $fam == inet6 ]] && out+="${addr} "
        done < <(ip -o addr show dev "$1" 2>/dev/null)
        REPLY=${out% }
    fi
    [[ -n $REPLY ]] || REPLY="-"
}

# DNS servers from resolv.conf -> REPLY
dns_servers() {
    REPLY=""
    local k v
    if [[ -r /etc/resolv.conf ]]; then
        while read -r k v _; do [[ $k == nameserver ]] && REPLY+="$v "; done < /etc/resolv.conf
    fi
    REPLY=${REPLY% }; [[ -n $REPLY ]] || REPLY="unavailable"
}

# -----------------------------------------------------------------------------
# Plain-text views (screen + report)
# -----------------------------------------------------------------------------
net_interfaces_text() {
    collect_net; primary_iface; default_gateway; dns_servers
    section "NETWORK INTERFACES"
    echo
    kv "Scope" "$SCOPE_LABEL"; echo "$REPLY"
    kv "Default gateway" "$GATEWAY"; echo "$REPLY"
    kv "Primary interface" "${PRIMARY_IF:-unavailable}"; echo "$REPLY"
    dns_servers; kv "DNS servers" "$REPLY"; echo "$REPLY"
    echo
    local i name state mac mtu addrs
    for i in "${!NET_IF[@]}"; do
        name=${NET_IF[i]}
        state="unknown"; [[ -r /sys/class/net/$name/operstate ]] && read -r state < "/sys/class/net/$name/operstate"
        mac="-"; [[ -r /sys/class/net/$name/address ]] && read -r mac < "/sys/class/net/$name/address"
        mtu="-"; [[ -r /sys/class/net/$name/mtu ]] && read -r mtu < "/sys/class/net/$name/mtu"
        iface_addrs "$name"; addrs=$REPLY
        local kind=info; [[ $state == up || $state == unknown ]] && kind=ok; [[ $state == down ]] && kind=bad
        state_badge "$state" "$kind"
        printf '%s%s%s  [%s]\n' "$C_BOLD" "$name" "$C_RESET" "$REPLY"
        kv "  Addresses" "$addrs" 14; echo "$REPLY"
        kv "  MAC / MTU" "$mac / $mtu" 14; echo "$REPLY"
        fmt_bytes "${NET_RXB[i]}"; local rxs=$REPLY; fmt_bytes "${NET_TXB[i]}"; local txs=$REPLY
        kv "  Received" "$rxs  (${NET_RXP[i]} packets, ${NET_RXE[i]} errors)" 14; echo "$REPLY"
        kv "  Sent" "$txs  (${NET_TXP[i]} packets, ${NET_TXE[i]} errors)" 14; echo "$REPLY"
        echo
    done
    section "Routes"
    if have ip; then ip route 2>/dev/null | head -12 | sed 's/^/  /'
    else echo "  'ip' not installed; default gateway shown above is read from /proc/net/route."; fi
}

net_remotes_text() {
    collect_sockets; baseline_load
    section "REMOTE HOSTS (grouped by IP address)"
    echo
    echo "An IP address alone does not prove anything. 'external' = public address,"
    echo "'private' = LAN/VPN. NEW = not present in the security baseline."
    echo
    table_header "$(printf '%-40s %-7s %-9s %-18s %s' REMOTE-IP CONNS SCOPE PROCESS 'REMOTE PORTS')"
    local ip cnt ports proc scope n=0 col fl
    while IFS=$'\t' read -r ip cnt ports proc scope; do
        col=""; fl=""
        if (( BL_VALID )) && [[ $scope == external && -z ${BL_REMOTES[$ip]:-} ]]; then col=$C_BYELLOW; fl=" NEW"; fi
        printf '%s%-40s %-7s %-9s %-18s %s%s%s\n' "$col" "$ip" "$cnt" "$scope" "${proc:0:18}" "${ports:0:24}" "$fl" "$C_RESET"
        (( n++ ))
    done < <(net_group_remotes)
    (( n == 0 )) && echo "  (no active remote connections visible)"
    echo
    section "Connection states"
    if [[ -r $SX_SOCK_FILE ]]; then
        awk -F'\t' '$1=="tcp"{c[$6]++} END{for(s in c) printf "  %-14s %d\n", s, c[s]}' "$SX_SOCK_FILE" | sort
    fi
}

net_listeners_text() {
    collect_sockets; baseline_load
    section "LISTENING PORTS"
    table_header "$(printf '%-5s %-6s %-22s %-7s %-18s %s' PROTO PORT ADDRESS PID PROCESS FLAGS)"
    local proto lport lip pid comm n=0
    while IFS=$'\t' read -r proto lport lip pid comm; do
        [[ -n $proto ]] || continue
        sec_port_flags "$proto" "$lport" "$lip"
        printf '%-5s %-6s %-22s %-7s %-18s %s\n' "$proto" "$lport" "$lip" "$pid" "${comm:0:18}" "$REPLY"
        (( n++ ))
    done < <(sock_listeners)
    (( n == 0 )) && echo "  (none visible)"
    if (( ! UID_IS_ROOT )); then
        echo
        echo "Note: process names are only shown for your own processes. Run as root to see all owners."
    fi
}

net_report() {
    net_interfaces_text; echo
    net_listeners_text; echo
    net_remotes_text
}

# -----------------------------------------------------------------------------
# Interactive connection browser
# -----------------------------------------------------------------------------
net_build_items() {
    LV_ITEMS=() NV_RAW=()
    collect_sockets || return 1
    baseline_load
    local proto lip lport rip rport state uid inode pid comm rscope
    local avail=$(( UI_W - 4 - 2 )) w flagw=0 procw=12
    (( UI_W >= 112 )) && flagw=14
    w=$(( (avail - 4 - 1 - 11 - 1 - 6 - 1 - procw - 1 - flagw - (flagw>0?1:0) - 2) / 2 ))
    (( w > 24 )) && w=24; (( w < 15 )) && w=15
    LV_HEADER=$(printf '%-4s %-*s %-*s %-11s %-6s %-*s %s' PROT "$w" LOCAL "$w" REMOTE STATE PID "$procw" PROCESS "$( (( flagw )) && echo FLAGS)")
    local -A watch=(); local p; IFS=, read -ra _w <<< "$SUSPICIOUS_PORTS"; for p in "${_w[@]}"; do watch[$p]=1; done
    local line l r fl col shown=0 total=0
    while IFS=$'\t' read -r proto lip lport rip rport state uid inode pid comm rscope; do
        [[ -n $proto ]] || continue
        case $NV_MODE in
            tcp)       [[ $proto == tcp && $state == ESTABLISHED ]] || continue ;;
            listen)    [[ $state == LISTEN || ( $proto == udp && $state == UNCONN && $lport -gt 0 ) ]] || continue ;;
            udp)       [[ $proto == udp ]] || continue ;;
            external)  [[ $rscope == external ]] || continue ;;
        esac
        fmt_endpoint "$lip" "$lport"; l=$REPLY
        if [[ $rport == 0 ]]; then r="-"; else fmt_endpoint "$rip" "$rport"; r=$REPLY; fi
        line="$proto $l $r $state $pid $comm"
        if [[ -n $NV_FILTER ]]; then [[ ${line,,} == *"${NV_FILTER,,}"* ]] || continue; fi
        fl=""
        [[ $rscope == external ]] && fl+="EXT "
        [[ -n ${watch[$lport]:-} || -n ${watch[$rport]:-} ]] && fl+="WATCH "
        cell "$l" "$w"; local lc=$REPLY; cell "$r" "$w"; local rc=$REPLY
        cell "$comm" "$procw"; local pc=$REPLY
        printf -v line '%-4s %s %s %-11s %-6s %s %s' "$proto" "$lc" "$rc" "${state:0:11}" "$pid" "$pc" "$( (( flagw )) && echo "$fl")"
        col=""; [[ $fl == *WATCH* ]] && col=$C_BRED; [[ -z $col && $fl == *EXT* ]] && col=$C_CYAN
        LV_ITEMS+=("${col}${line}${C_RESET}")
        NV_RAW+=("$proto"$'\t'"$lip"$'\t'"$lport"$'\t'"$rip"$'\t'"$rport"$'\t'"$state"$'\t'"$uid"$'\t'"$inode"$'\t'"$pid"$'\t'"$comm"$'\t'"$rscope")
    done < <(cat "$SX_SOCK_FILE" 2>/dev/null)
    return 0
}

net_show_detail() {
    local raw=${NV_RAW[LV_SEL]:-}
    [[ -n $raw ]] || return 0
    local proto lip lport rip rport state uid inode pid comm rscope
    IFS=$'\t' read -r proto lip lport rip rport state uid inode pid comm rscope <<< "$raw"
    local owner=${UID_NAME[$uid]:-$uid}
    local note="Process ownership is only visible for your own processes (run as root to see all)."
    [[ $pid != - ]] && note=""
    ui_message "Socket details" "Protocol:     $proto
State:        $state
Local:        $lip port $lport
Remote:       $rip port $rport
Remote scope: $rscope
Owner (uid):  $owner
Process:      $comm (PID $pid)
Inode:        $inode
$note
An address or port alone is not proof of malicious activity."
}

net_connections_view() {  # mode title
    NV_MODE=$1; LV_TITLE="Network Monitor ${CH_ARROW} $2"
    LV_HINT="[${CH_UP}/${CH_DOWN}] Move [Enter] Details [1]All [2]Established [3]Listening [4]UDP [5]External [/]Filter [C]lear [Q] Back"
    list_reset
    while true; do
        LV_INFO=("${C_GRAY}Mode:${C_RESET} ${NV_MODE}   ${C_GRAY}Filter:${C_RESET} ${NV_FILTER:-none}   ${C_GRAY}Scope:${C_RESET} ${ENV_KIND}")
        net_build_items || { ui_error "Socket tables are not readable on this system."; return; }
        list_run 3
        case $KEY in
            ENTER) net_show_detail ;;
            1) NV_MODE=all ;;      2) NV_MODE=tcp ;;   3) NV_MODE=listen ;;
            4) NV_MODE=udp ;;      5) NV_MODE=external ;;
            c|C) NV_FILTER="" ;;
            /) ui_input "Filter by port, address, state or process name (max 64 chars):" "empty input clears the filter"
               if [[ -z $REPLY ]]; then NV_FILTER=""
               elif is_safe_search "$REPLY"; then NV_FILTER=$REPLY; list_reset
               else ui_error "Invalid filter text."; fi ;;
            q|Q|ESC|LEFT|EOF) return ;;
        esac
    done
}

# -----------------------------------------------------------------------------
# Live traffic monitor
# -----------------------------------------------------------------------------
net_live_traffic() {
    local -a hist_rx=() hist_tx=()
    local i name rx tx max=1
    collect_net; primary_iface; sleep 0.5; collect_net
    while true; do
        (( UI_RESIZED )) && ui_get_size
        collect_net
        hist_rx+=("$NET_RX_TOTAL"); hist_tx+=("$NET_TX_TOTAL")
        (( ${#hist_rx[@]} > 50 )) && { hist_rx=("${hist_rx[@]: -50}"); hist_tx=("${hist_tx[@]: -50}"); }
        if ui_too_small; then draw_too_small; else
            fb_begin; ui_title_bar "Network Monitor ${CH_ARROW} Live Traffic"
            box_row "${C_GRAY}Scope: ${SCOPE_LABEL}${C_RESET}"
            box_sep "INTERFACES"
            box_row "${C_BOLD}$(printf '%-14s %14s %14s %12s %12s' IFACE 'DOWN /s' 'UP /s' 'RX TOTAL' 'TX TOTAL')${C_RESET}"
            for i in "${!NET_IF[@]}"; do
                name=${NET_IF[i]}
                fmt_rate "${NET_RXRATE[i]}"; rx=$REPLY; fmt_rate "${NET_TXRATE[i]}"; tx=$REPLY
                fmt_bytes "${NET_RXB[i]}"; local a=$REPLY; fmt_bytes "${NET_TXB[i]}"
                box_row "$(printf '%-14s %14s %14s %12s %12s' "$name" "$rx" "$tx" "$a" "$REPLY")"
            done
            box_sep "TOTAL (all non-loopback interfaces)"
            max=1; for rx in "${hist_rx[@]}" "${hist_tx[@]}"; do (( rx > max )) && max=$rx; done
            fmt_rate "$NET_RX_TOTAL"; local rt=$REPLY; fmt_rate "$NET_TX_TOTAL"; local tt=$REPLY
            sparkline "$max" "${hist_rx[@]}"
            box_row "${C_BGREEN}${CH_DOWN} Download ${C_RESET}$(printf '%-14s' "$rt") ${C_GREEN}${REPLY}${C_RESET}"
            sparkline "$max" "${hist_tx[@]}"
            box_row "${C_BCYAN}${CH_UP} Upload   ${C_RESET}$(printf '%-14s' "$tt") ${C_CYAN}${REPLY}${C_RESET}"
            fmt_rate "$max"; box_row "${C_GRAY}Graph scale: 0 - ${REPLY} (last ${#hist_rx[@]} samples)${C_RESET}"
            while (( FB_ROW < FB_MAX )); do box_blank; done
            box_bottom
            draw_footer "[Q/Esc] Back   updates every second"
            fb_flush
        fi
        read_key 1
        case $KEY in q|Q|ESC|LEFT|EOF) return ;; esac
    done
}

# -----------------------------------------------------------------------------
# Network menu
# -----------------------------------------------------------------------------
network_monitor_main() {
    local -a items=(
        "Interfaces, addresses & routes"
        "Active connections (live list)"
        "Listening ports (live list)"
        "UDP sockets (live list)"
        "Remote hosts summary"
        "Live traffic monitor"
        "Search / filter connections"
        "Suspicious network activity check"
    )
    while true; do
        SUBMENU_ITEMS=("${items[@]}")
        submenu "Network Monitor" "Inspect interfaces, sockets and remote hosts"
        (( MENU_CHOICE < 0 )) && return
        case $MENU_CHOICE in
            0) view_function "Network ${CH_ARROW} Interfaces" net_interfaces_text ;;
            1) NV_FILTER=""; net_connections_view tcp "Active connections" ;;
            2) NV_FILTER=""; net_connections_view listen "Listening ports" ;;
            3) NV_FILTER=""; net_connections_view udp "UDP sockets" ;;
            4) view_function "Network ${CH_ARROW} Remote hosts" net_remotes_text ;;
            5) net_live_traffic ;;
            6) ui_input "Filter text (port, IP, state or process name):" "example: 443  or  ESTABLISHED  or  python"
               if [[ -n $REPLY ]]; then
                   if is_safe_search "$REPLY"; then NV_FILTER=$REPLY; net_connections_view all "Filtered: $NV_FILTER"
                   else ui_error "Invalid filter text (max 64 printable characters)."; fi
               fi ;;
            7) view_function "Security ${CH_ARROW} Suspicious activity" sec_overview_text ;;
        esac
    done
}
