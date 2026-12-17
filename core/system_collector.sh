#!/usr/bin/env bash
# =============================================================================
# core/system_collector.sh - gathers live data from /proc and system tools
#
# Collectors only READ the system and store results in global variables/arrays.
# They know nothing about the UI.  A value that cannot be read is reported as
# "unavailable" (-1 or empty), never silently turned into zero.
# =============================================================================

SX_PROC_NET=${SX_PROC_NET:-/proc/net}      # overridable for tests (fixtures)
CLK_TCK=$(getconf CLK_TCK 2>/dev/null); [[ $CLK_TCK =~ ^[0-9]+$ ]] || CLK_TCK=100
PAGE_KB=$(( $(getconf PAGESIZE 2>/dev/null || echo 4096) / 1024 ))

# -----------------------------------------------------------------------------
# CPU  (/proc/stat) - usage is a delta between two samples
# -----------------------------------------------------------------------------
CPU_PCT=0; CPU_COUNT=1; CORE_PCT=()
declare -gA _CPU_PREV_T=() _CPU_PREV_I=()

collect_cpu() {
    local name u n s i w irq sirq st rest total idle dt di pct
    CORE_PCT=()
    while read -r name u n s i w irq sirq st rest; do
        [[ $name == cpu* ]] || break
        total=$(( u + n + s + i + w + irq + sirq + st ))
        idle=$(( i + w ))
        dt=$(( total - ${_CPU_PREV_T[$name]:-0} ))
        di=$(( idle  - ${_CPU_PREV_I[$name]:-0} ))
        pct=0
        (( dt > 0 )) && pct=$(( (dt - di) * 100 / dt ))
        _CPU_PREV_T[$name]=$total; _CPU_PREV_I[$name]=$idle
        if [[ $name == cpu ]]; then CPU_PCT=$pct; else CORE_PCT+=("$pct"); fi
    done < /proc/stat
    CPU_COUNT=${#CORE_PCT[@]}; (( CPU_COUNT == 0 )) && CPU_COUNT=1
    return 0
}

collect_load() {
    LOAD1=0.00 LOAD5=0.00 LOAD15=0.00
    { read -r LOAD1 LOAD5 LOAD15 _ < /proc/loadavg; } 2>/dev/null
    local up
    { read -r up _ < /proc/uptime; } 2>/dev/null
    UP_SEC=${up%.*}; [[ $UP_SEC =~ ^[0-9]+$ ]] || UP_SEC=0
}

# -----------------------------------------------------------------------------
# Memory and swap (/proc/meminfo, values in KiB)
# -----------------------------------------------------------------------------
collect_mem() {
    local k v unit
    MEM_TOTAL=0 MEM_FREE=0 MEM_AVAIL=-1 MEM_BUFFERS=0 MEM_CACHED=0 SWAP_TOTAL=0 SWAP_FREE=0
    while read -r k v unit; do
        case $k in
            MemTotal:)     MEM_TOTAL=$v ;;
            MemFree:)      MEM_FREE=$v ;;
            MemAvailable:) MEM_AVAIL=$v ;;
            Buffers:)      MEM_BUFFERS=$v ;;
            Cached:)       MEM_CACHED=$v ;;
            SwapTotal:)    SWAP_TOTAL=$v ;;
            SwapFree:)     SWAP_FREE=$v ;;
        esac
    done < /proc/meminfo
    (( MEM_AVAIL < 0 )) && MEM_AVAIL=$(( MEM_FREE + MEM_BUFFERS + MEM_CACHED ))
    MEM_USED=$(( MEM_TOTAL - MEM_AVAIL )); (( MEM_USED < 0 )) && MEM_USED=0
    pct_of "$MEM_USED" "$MEM_TOTAL"; MEM_PCT=$REPLY
    SWAP_USED=$(( SWAP_TOTAL - SWAP_FREE ))
    pct_of "$SWAP_USED" "$SWAP_TOTAL"; SWAP_PCT=$REPLY
}

# -----------------------------------------------------------------------------
# Static identity information (read once)
# -----------------------------------------------------------------------------
collect_identity() {
    HOST_NAME=${HOSTNAME:-}
    [[ -z $HOST_NAME && -r /proc/sys/kernel/hostname ]] && read -r HOST_NAME < /proc/sys/kernel/hostname
    [[ -n $HOST_NAME ]] || HOST_NAME="unknown"
    KERNEL_REL="unavailable"; [[ -r /proc/sys/kernel/osrelease ]] && read -r KERNEL_REL < /proc/sys/kernel/osrelease
    ARCH=$(uname -m 2>/dev/null); [[ -n $ARCH ]] || ARCH="unknown"
    OS_PRETTY="Linux"; OS_ID="linux"; OS_VERSION=""
    local line k v f
    for f in /etc/os-release /usr/lib/os-release; do
        [[ -r $f ]] || continue
        while IFS= read -r line; do
            [[ $line =~ ^([A-Z_]+)=\"?([^\"]*)\"?$ ]] || continue
            k=${BASH_REMATCH[1]} v=${BASH_REMATCH[2]}
            case $k in PRETTY_NAME) OS_PRETTY=$v ;; ID) OS_ID=$v ;; VERSION_ID) OS_VERSION=$v ;; esac
        done < "$f"
        break
    done
    CURRENT_USER=${USER:-$(id -un 2>/dev/null)}
    CURRENT_UID=$(id -u 2>/dev/null || echo 0)
    UID_IS_ROOT=0; (( CURRENT_UID == 0 )) && UID_IS_ROOT=1
    # uid -> name map (parsed from /etc/passwd, no extra process per lookup)
    declare -gA UID_NAME=()
    local name x uid
    while IFS=: read -r name x uid _; do [[ $uid =~ ^[0-9]+$ ]] && UID_NAME[$uid]=$name; done < /etc/passwd
}

# -----------------------------------------------------------------------------
# Filesystems (df)
# -----------------------------------------------------------------------------
DK_DEV=() DK_TYPE=() DK_SIZE=() DK_USED=() DK_AVAIL=() DK_PCT=() DK_MNT=()
DISK_PCT=0 DISK_MNT="/"

collect_disks() {
    DK_DEV=() DK_TYPE=() DK_SIZE=() DK_USED=() DK_AVAIL=() DK_PCT=() DK_MNT=()
    DISK_PCT=0 DISK_MNT="/"
    local dev type size used avail pct mnt first=1
    while read -r dev type size used avail pct mnt; do
        [[ $type =~ ^(tmpfs|devtmpfs|squashfs|efivarfs|overlay|proc|sysfs|cgroup2?|devpts)$ ]] && continue
        [[ $size =~ ^[0-9]+$ && $size -gt 0 ]] || continue
        pct=${pct%\%}; [[ $pct =~ ^[0-9]+$ ]] || continue
        DK_DEV+=("$dev"); DK_TYPE+=("$type"); DK_SIZE+=("$size"); DK_USED+=("$used")
        DK_AVAIL+=("$avail"); DK_PCT+=("$pct"); DK_MNT+=("$mnt")
        if [[ $mnt == "/" ]]; then DISK_PCT=$pct DISK_MNT="/"; first=0
        elif (( first )); then DISK_PCT=$pct DISK_MNT=$mnt; first=0; fi
    done < <(timeout 5 df -P -k -T 2>/dev/null | tail -n +2)
}

# -----------------------------------------------------------------------------
# Network interface counters (/proc/net/dev) and rates
# -----------------------------------------------------------------------------
NET_IF=() NET_RXB=() NET_TXB=() NET_RXP=() NET_TXP=() NET_RXE=() NET_TXE=() NET_RXRATE=() NET_TXRATE=()
NET_RX_TOTAL=0 NET_TX_TOTAL=0         # bytes/s, all non-loopback interfaces
declare -gA _NET_PREV_RX=() _NET_PREV_TX=()
_NET_PREV_MS=0

collect_net() {
    local line name vals rxb rxp rxe rxd tx1 tx2 tx3 tx4 txb txp txe txd now dms r t
    now_ms; now=$NOW_MS; dms=$(( now - _NET_PREV_MS ))
    NET_IF=() NET_RXB=() NET_TXB=() NET_RXP=() NET_TXP=() NET_RXE=() NET_TXE=() NET_RXRATE=() NET_TXRATE=()
    NET_RX_TOTAL=0 NET_TX_TOTAL=0
    [[ -r $SX_PROC_NET/dev ]] || return 1
    while IFS= read -r line; do
        [[ $line == *:* ]] || continue
        name=${line%%:*}; name=${name//[[:space:]]/}
        vals=${line#*:}
        read -r rxb rxp rxe rxd _ _ _ _ txb txp txe txd _ <<< "$vals"
        r=0; t=0
        if (( _NET_PREV_MS > 0 && dms > 0 )) && [[ -n ${_NET_PREV_RX[$name]:-} ]]; then
            # a counter smaller than before means reset / interface re-created: rate 0
            (( rxb >= _NET_PREV_RX[$name] )) && r=$(( (rxb - _NET_PREV_RX[$name]) * 1000 / dms ))
            (( txb >= _NET_PREV_TX[$name] )) && t=$(( (txb - _NET_PREV_TX[$name]) * 1000 / dms ))
        fi
        _NET_PREV_RX[$name]=$rxb; _NET_PREV_TX[$name]=$txb
        NET_IF+=("$name"); NET_RXB+=("$rxb"); NET_TXB+=("$txb"); NET_RXP+=("$rxp"); NET_TXP+=("$txp")
        NET_RXE+=("$rxe"); NET_TXE+=("$txe"); NET_RXRATE+=("$r"); NET_TXRATE+=("$t")
        if [[ $name != lo ]]; then NET_RX_TOTAL=$(( NET_RX_TOTAL + r )); NET_TX_TOTAL=$(( NET_TX_TOTAL + t )); fi
    done < "$SX_PROC_NET/dev"
    _NET_PREV_MS=$now
}

# Name of the primary (default route) interface.
primary_iface() {
    PRIMARY_IF=""
    local iface dest gw rest
    if [[ -r $SX_PROC_NET/route ]]; then
        while read -r iface dest gw rest; do
            [[ $dest == 00000000 ]] && { PRIMARY_IF=$iface; break; }
        done < <(tail -n +2 "$SX_PROC_NET/route")
    fi
    if [[ -z $PRIMARY_IF ]]; then
        local n
        for n in "${NET_IF[@]}"; do [[ $n != lo ]] && { PRIMARY_IF=$n; break; }; done
    fi
    return 0
}

# Default gateway, decoded from the little-endian hex in /proc/net/route.
default_gateway() {
    GATEWAY="unavailable"
    local iface dest gw rest
    [[ -r $SX_PROC_NET/route ]] || return 1
    while read -r iface dest gw rest; do
        if [[ $dest == 00000000 && ${#gw} -eq 8 ]]; then
            GATEWAY="$((16#${gw:6:2})).$((16#${gw:4:2})).$((16#${gw:2:2})).$((16#${gw:0:2}))"
            break
        fi
    done < <(tail -n +2 "$SX_PROC_NET/route")
}

# -----------------------------------------------------------------------------
# Process table (/proc/<pid>/...) - CPU% is a delta between two samples
# -----------------------------------------------------------------------------
P_PID=() P_PPID=() P_USER=() P_STATE=() P_CPU=() P_MEM=() P_RSS=() P_ETIME=() P_COMM=() P_CMD=() P_START=() P_THREADS=() P_UID=()
declare -gA PPID_OF=() IDX_OF=() _PROC_PREV=()
_PROC_PREV_MS=0
PROC_COUNT=0

collect_procs() {
    local f pid line tmp comm rest state ppid pgrp sess tty tpgid flags minf cminf majf cmajf utime stime
    local cutime cstime prio nice nthr itr start vsize rss k v uid user cmd etime ticks dms mem cpu prevspec
    local -a parts
    local -A newprev=()
    now_ms; dms=$(( NOW_MS - _PROC_PREV_MS ))
    P_PID=() P_PPID=() P_USER=() P_STATE=() P_CPU=() P_MEM=() P_RSS=() P_ETIME=() P_COMM=() P_CMD=() P_START=() P_THREADS=() P_UID=()
    PPID_OF=() IDX_OF=()
    [[ -n ${UP_SEC:-} ]] || collect_load
    [[ ${MEM_TOTAL:-0} -gt 0 ]] || collect_mem

    for f in /proc/[0-9]*/stat; do
        pid=${f#/proc/}; pid=${pid%/stat}
        { IFS= read -r line < "$f"; } 2>/dev/null || continue
        tmp=${line#*\(}; comm=${tmp%\)*}
        rest=${line##*\) }
        read -r state ppid pgrp sess tty tpgid flags minf cminf majf cmajf utime stime cutime cstime \
                prio nice nthr itr start vsize rss _ <<< "$rest"
        [[ $ppid =~ ^[0-9]+$ ]] || continue

        uid=0
        { while read -r k v _; do [[ $k == Uid: ]] && { uid=$v; break; }; done < "/proc/$pid/status"; } 2>/dev/null
        user=${UID_NAME[$uid]:-$uid}

        cmd=""
        { mapfile -d '' -t parts < "/proc/$pid/cmdline"; } 2>/dev/null
        cmd="${parts[*]}"
        [[ -n $cmd ]] || cmd="[$comm]"                       # kernel thread
        (( ${#cmd} > 200 )) && cmd="${cmd:0:200}"
        cmd=${cmd//[[:cntrl:]]/ }

        ticks=$(( utime + stime ))
        cpu=0
        prevspec=${_PROC_PREV[$pid]:-}
        if [[ -n $prevspec && $dms -gt 0 && ${prevspec#*:} == "$start" ]]; then
            local pt=${prevspec%:*}
            (( ticks >= pt )) && cpu=$(( (ticks - pt) * 1000000 / (CLK_TCK * dms) ))   # tenths of a percent
        fi
        newprev[$pid]="$ticks:$start"

        etime=$(( UP_SEC - start / CLK_TCK )); (( etime < 0 )) && etime=0
        mem=0
        (( MEM_TOTAL > 0 )) && mem=$(( rss * PAGE_KB * 1000 / MEM_TOTAL ))                # tenths of a percent

        IDX_OF[$pid]=${#P_PID[@]}
        PPID_OF[$pid]=$ppid
        P_PID+=("$pid"); P_PPID+=("$ppid"); P_USER+=("$user"); P_UID+=("$uid"); P_STATE+=("$state")
        P_CPU+=("$cpu"); P_MEM+=("$mem"); P_RSS+=("$(( rss * PAGE_KB ))"); P_ETIME+=("$etime")
        P_COMM+=("$comm"); P_CMD+=("$cmd"); P_START+=("$start"); P_THREADS+=("$nthr")
    done
    _PROC_PREV=()
    for k in "${!newprev[@]}"; do _PROC_PREV[$k]=${newprev[$k]}; done
    _PROC_PREV_MS=$NOW_MS
    PROC_COUNT=${#P_PID[@]}
    return 0
}

# Is $1 this program or one of its descendants?  (so Sentinel-X never reports
# its own helper commands as suspicious).
is_self_or_child() {
    local pid=$1 depth=0
    while [[ -n $pid && $pid -gt 1 && $depth -lt 12 ]]; do
        [[ $pid == "$$" ]] && return 0
        pid=${PPID_OF[$pid]:-}
        (( depth++ ))
    done
    return 1
}

# -----------------------------------------------------------------------------
# Sockets (/proc/net/tcp, tcp6, udp, udp6)
#
# Output: $SX_SOCK_FILE, one socket per line, TAB separated:
#   proto  local_ip  local_port  remote_ip  remote_port  state  uid  inode  pid  process  remote_scope
# `pid`/`process` are "-" when ownership is not visible (other users' sockets
# need root).  The /proc parser works the same on WSL and native Linux.
# -----------------------------------------------------------------------------
read -r -d '' _SOCK_AWK <<'AWK'
function hex2dec(h,   i,n,c) { n = 0; h = tolower(h)
    for (i = 1; i <= length(h); i++) { c = index("0123456789abcdef", substr(h, i, 1)) - 1; n = n * 16 + c }
    return n }
function ip4(h) { return hex2dec(substr(h,7,2)) "." hex2dec(substr(h,5,2)) "." hex2dec(substr(h,3,2)) "." hex2dec(substr(h,1,2)) }
function ip6(h,   i, w, g, k, j, best, bestlen, cur, curstart, s, g6, g7, g8) {
    for (i = 0; i < 4; i++) {
        w = substr(h, i*8+1, 8)
        g[i*2+1] = tolower(substr(w,7,2) substr(w,5,2))
        g[i*2+2] = tolower(substr(w,3,2) substr(w,1,2))
    }
    # IPv4-mapped (::ffff:a.b.c.d) -> plain IPv4
    if (g[1]=="0000" && g[2]=="0000" && g[3]=="0000" && g[4]=="0000" && g[5]=="0000" && g[6]=="ffff")
        return hex2dec(substr(g[7],1,2)) "." hex2dec(substr(g[7],3,2)) "." hex2dec(substr(g[8],1,2)) "." hex2dec(substr(g[8],3,2))
    for (k = 1; k <= 8; k++) { sub(/^0+/, "", g[k]); if (g[k] == "") g[k] = "0" }
    best = 0; bestlen = 0; cur = 0; curstart = 0
    for (k = 1; k <= 8; k++) {
        if (g[k] == "0") { if (cur == 0) curstart = k; cur++; if (cur > bestlen) { bestlen = cur; best = curstart } }
        else cur = 0
    }
    s = ""
    if (bestlen >= 2) {
        for (k = 1; k < best; k++) s = s (k>1 ? ":" : "") g[k]
        s = s "::"
        for (k = best + bestlen; k <= 8; k++) s = s (k>best+bestlen ? ":" : "") g[k]
    } else { for (k = 1; k <= 8; k++) s = s (k>1 ? ":" : "") g[k] }
    return s
}
function scope(ip) {
    if (ip == "0.0.0.0" || ip == "::") return "any"
    if (ip ~ /^127\./ || ip == "::1") return "loopback"
    if (ip ~ /^10\./ || ip ~ /^192\.168\./ || ip ~ /^172\.(1[6-9]|2[0-9]|3[01])\./) return "private"
    if (ip ~ /^169\.254\./ || ip ~ /^fe[89ab][0-9a-f]:/) return "link-local"
    if (ip ~ /^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\./) return "cgnat"
    if (ip ~ /^f[cd][0-9a-f][0-9a-f]:/) return "private"
    if (ip ~ /^2(2[4-9]|3[0-9])\./ || ip ~ /^ff[0-9a-f][0-9a-f]:/) return "multicast"
    return "external"
}
BEGIN {
    FS = " "; OFS = "\t"
    st["01"]="ESTABLISHED"; st["02"]="SYN_SENT"; st["03"]="SYN_RECV"; st["04"]="FIN_WAIT1"; st["05"]="FIN_WAIT2"
    st["06"]="TIME_WAIT"; st["07"]="CLOSE"; st["08"]="CLOSE_WAIT"; st["09"]="LAST_ACK"; st["0A"]="LISTEN"; st["0B"]="CLOSING"
    if (MAP != "") while ((getline l < MAP) > 0) { split(l, a, " "); pid[a[1]] = a[2]; comm[a[1]] = a[3] }
}
FNR == 1 { next }
{
    split($2, L, ":"); split($3, R, ":")
    lip = (length(L[1]) == 8) ? ip4(L[1]) : ip6(L[1]); rip = (length(R[1]) == 8) ? ip4(R[1]) : ip6(R[1])
    lport = hex2dec(L[2]); rport = hex2dec(R[2])
    code = toupper($4)
    if (PROTO ~ /^udp/) state = (code == "07") ? "UNCONN" : ((code == "01") ? "ESTABLISHED" : code)
    else state = (code in st) ? st[code] : code
    ino = $10
    p = (ino in pid) ? pid[ino] : "-"; c = (ino in comm) ? comm[ino] : "-"
    print PROTO, lip, lport, rip, rport, state, $8, ino, p, c, scope(rip)
}
AWK

collect_sockets() {
    local mapfile_tmp out_tmp proto f
    mkdir -p "$SX_CACHE_DIR" 2>/dev/null
    out_tmp=$(mktemp "$SX_CACHE_DIR/.sock.XXXXXX") || return 1
    mapfile_tmp=$(mktemp "$SX_CACHE_DIR/.map.XXXXXX") || { rm -f "$out_tmp"; return 1; }

    # inode -> pid/process map.  Only sockets of processes we may inspect appear.
    if [[ -n ${SX_PIDMAP_FILE:-} && -r ${SX_PIDMAP_FILE} ]]; then
        cp "$SX_PIDMAP_FILE" "$mapfile_tmp"
    else
        find /proc/[0-9]*/fd -maxdepth 1 -lname 'socket:*' -printf '%p %l\n' 2>/dev/null | awk '
            { split($1, a, "/"); pid = a[3]
              if (!(pid in c)) { f = "/proc/" pid "/comm"; n = "-"; if ((getline n < f) <= 0) n = "-"; close(f); gsub(/ /, "_", n); c[pid] = n }
              ino = $2; gsub(/socket:\[|\]/, "", ino); print ino, pid, c[pid] }' > "$mapfile_tmp"
    fi

    for proto in tcp tcp6 udp udp6; do
        f=$SX_PROC_NET/$proto
        [[ -r $f ]] || continue
        awk -v PROTO="${proto%6}" -v MAP="$mapfile_tmp" "$_SOCK_AWK" "$f" >> "$out_tmp" 2>/dev/null
    done
    rm -f "$mapfile_tmp"
    if [[ ! -s $out_tmp && ! -r $SX_PROC_NET/tcp ]]; then rm -f "$out_tmp"; SOCK_AVAILABLE=0; return 1; fi
    SOCK_AVAILABLE=1
    chmod 600 "$out_tmp"; mv -f "$out_tmp" "$SX_SOCK_FILE"
}

# Listening sockets as TSV: proto lport lip pid process
#   (TCP LISTEN and bound-but-unconnected UDP sockets)
sock_listeners() {
    [[ -r $SX_SOCK_FILE ]] || return 0
    awk -F'\t' '$6=="LISTEN" || ($1=="udp" && $6=="UNCONN" && $3>0) { print $1 "\t" $3 "\t" $2 "\t" $9 "\t" $10 }' "$SX_SOCK_FILE" | sort -t$'\t' -k1,1 -k2,2n -u
}

# Established/active outbound-style connections (remote address is set).
sock_connections() {
    [[ -r $SX_SOCK_FILE ]] || return 0
    awk -F'\t' '$1=="tcp" && $6!="LISTEN" && $6!="CLOSE" && $5>0' "$SX_SOCK_FILE"
}

# -----------------------------------------------------------------------------
# Services (systemd) - optional
# -----------------------------------------------------------------------------
collect_failed_services() {
    FAILED_SERVICES=() SERVICES_AVAILABLE=0
    have systemctl || return 1
    (( HAS_SYSTEMD )) || return 1
    local out line
    out=$(timeout 5 systemctl --failed --no-legend --plain 2>/dev/null) || return 1
    SERVICES_AVAILABLE=1
    while IFS= read -r line; do
        [[ -n $line ]] || continue
        line=${line#● }; FAILED_SERVICES+=("${line%% *}")
    done <<< "$out"
    return 0
}

# Take two quick samples so CPU/network/process rates are meaningful at once.
prime_samples() {
    collect_load; collect_mem; collect_cpu; collect_net; collect_procs
    sleep 0.4
    collect_cpu; collect_net; collect_procs; collect_load; collect_mem
}
