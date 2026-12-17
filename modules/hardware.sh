#!/usr/bin/env bash
# =============================================================================
# modules/hardware.sh - hardware & OS inspector
#
# Every value is labelled as detected or "unavailable".  Inside WSL / VMs the
# numbers describe the VIRTUALISED environment; physical hardware is never
# guessed from them.
# =============================================================================

# Value of a "key : value" line from /proc/cpuinfo (first match) -> REPLY
_cpuinfo() {
    REPLY=""
    local k v
    while IFS=: read -r k v; do
        k=${k%"${k##*[![:space:]]}"}
        if [[ $k == "$1" ]]; then REPLY=${v# }; return 0; fi
    done < /proc/cpuinfo
    return 1
}

# value of a key in `lscpu` output -> REPLY
_lscpu() {
    REPLY=""
    have lscpu || return 1
    REPLY=$(lscpu 2>/dev/null | awk -F: -v k="$1" '$1==k {sub(/^[ \t]+/,"",$2); print $2; exit}')
    [[ -n $REPLY ]]
}

_unavail() { printf '%sunavailable%s' "$C_GRAY" "$C_RESET"; }

hw_virtualization() {  # -> REPLY
    local v=""
    if (( IS_WSL )); then v="Windows Subsystem for Linux (${ENV_KIND})"
    elif have systemd-detect-virt && v=$(systemd-detect-virt 2>/dev/null) && [[ $v != none ]]; then :
    elif grep -qw hypervisor /proc/cpuinfo 2>/dev/null; then v="hypervisor detected (virtual machine)"
    elif [[ -f /.dockerenv ]]; then v="container"
    else v="none detected (possibly bare metal)"; fi
    REPLY=$v
}

hw_text() {
    collect_identity; collect_mem; collect_load; collect_disks; collect_net; primary_iface; default_gateway
    section "OPERATING SYSTEM"
    echo
    kv "Distribution" "$OS_PRETTY"; echo "$REPLY"
    kv "Kernel" "$KERNEL_REL"; echo "$REPLY"
    kv "Architecture" "$ARCH"; echo "$REPLY"
    kv "Hostname" "$HOST_NAME"; echo "$REPLY"
    kv "Environment" "$ENV_KIND"; echo "$REPLY"
    kv "Monitoring scope" "$SCOPE_LABEL"; echo "$REPLY"
    fmt_duration "$UP_SEC"; kv "Uptime" "$REPLY"; echo "$REPLY"
    local boot; printf -v boot '%(%Y-%m-%d %H:%M:%S)T' $(( $(printf '%(%s)T' -1) - UP_SEC ))
    kv "Booted at" "$boot"; echo "$REPLY"
    kv "Init system" "$( (( HAS_SYSTEMD )) && echo systemd || echo 'not systemd / unavailable')"; echo "$REPLY"
    kv "Shell" "Bash ${BASH_VERSION%%(*}"; echo "$REPLY"
    kv "Current user" "$CURRENT_USER (uid $CURRENT_UID)"; echo "$REPLY"
    hw_virtualization; kv "Virtualization" "$REPLY"; echo "$REPLY"
    local dmi
    if [[ -r /sys/class/dmi/id/product_name ]]; then read -r dmi < /sys/class/dmi/id/product_name; kv "Machine model" "$dmi"; echo "$REPLY"; fi
    echo

    section "PROCESSOR"
    echo
    local model cores sockets tps mhz cache arch_mode
    _cpuinfo "model name" && model=$REPLY || { _cpuinfo "Hardware" && model=$REPLY || model="$(_unavail)"; }
    kv "Model" "$model"; echo "$REPLY"
    local logical; logical=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null)
    kv "Logical CPUs" "${logical:-unavailable}"; echo "$REPLY"
    if _lscpu "Socket(s)"; then sockets=$REPLY; _lscpu "Core(s) per socket" && cores=$REPLY; _lscpu "Thread(s) per core" && tps=$REPLY
        kv "Topology" "${sockets:-?} socket(s) x ${cores:-?} core(s) x ${tps:-?} thread(s)"; echo "$REPLY"
    fi
    if _cpuinfo "cpu MHz"; then kv "Frequency" "${REPLY%.*} MHz (current, as reported)"; echo "$REPLY"; fi
    if _lscpu "L3 cache"; then kv "L3 cache" "$REPLY"; echo "$REPLY"; elif _cpuinfo "cache size"; then kv "Cache" "$REPLY"; echo "$REPLY"; fi
    local feat=""
    grep -qw -E 'vmx|svm' /proc/cpuinfo 2>/dev/null && feat+="hardware-virtualization "
    grep -qw avx2 /proc/cpuinfo 2>/dev/null && feat+="AVX2 "
    grep -qw aes  /proc/cpuinfo 2>/dev/null && feat+="AES-NI "
    kv "Notable features" "${feat:-none detected}"; echo "$REPLY"
    kv "Load average" "$LOAD1 / $LOAD5 / $LOAD15  (1 / 5 / 15 min)"; echo "$REPLY"
    echo

    section "MEMORY"
    echo
    fmt_kb "$MEM_TOTAL"; kv "Total RAM" "$REPLY"; echo "$REPLY"
    fmt_kb "$MEM_USED"; kv "Used" "$REPLY (${MEM_PCT}%)"; echo "$REPLY"
    fmt_kb "$MEM_AVAIL"; kv "Available" "$REPLY"; echo "$REPLY"
    fmt_kb "$MEM_CACHED"; kv "Cached" "$REPLY"; echo "$REPLY"
    fmt_kb "$SWAP_TOTAL"; local st=$REPLY; fmt_kb "$SWAP_USED"
    kv "Swap" "$st total, $REPLY used (${SWAP_PCT}%)"; echo "$REPLY"
    (( IS_WSL )) && echo "  ${C_GRAY}Note: under WSL the RAM size is the limit given to the VM (see .wslconfig), not necessarily the PC's RAM.${C_RESET}"
    echo

    section "STORAGE"
    echo
    if have lsblk; then
        lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT 2>/dev/null | head -20 | sed 's/^/  /'
        echo
    else
        echo "  $(_unavail) (lsblk not installed)"
    fi
    table_header "$(printf '  %-22s %-8s %10s %10s %10s %5s  %s' FILESYSTEM TYPE SIZE USED AVAIL USE% MOUNT)"
    local i
    for i in "${!DK_DEV[@]}"; do
        fmt_kb "${DK_SIZE[i]}"; local sz=$REPLY; fmt_kb "${DK_USED[i]}"; local us=$REPLY; fmt_kb "${DK_AVAIL[i]}"
        printf '  %-22s %-8s %10s %10s %10s %4s%%  %s\n' "${DK_DEV[i]:0:22}" "${DK_TYPE[i]:0:8}" "$sz" "$us" "$REPLY" "${DK_PCT[i]}" "${DK_MNT[i]}"
    done
    echo

    section "GRAPHICS (GPU)"
    echo
    local gpu=""
    if have nvidia-smi && gpu=$(timeout 5 nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv,noheader 2>/dev/null) && [[ -n $gpu ]]; then
        kv "NVIDIA GPU" "$gpu"; echo "$REPLY"
    elif [[ -e /dev/dxg ]]; then
        echo "  WSL GPU passthrough device present (/dev/dxg) but no nvidia-smi - GPU details unavailable here."
    elif have lspci && gpu=$(lspci 2>/dev/null | grep -iE 'vga|3d|display' | head -3) && [[ -n $gpu ]]; then
        echo "$gpu" | sed 's/^/  /'
    else
        echo "  No GPU information available (optional; depends on drivers and virtualization)."
    fi
    echo

    section "NETWORK SUMMARY"
    echo
    kv "Primary interface" "${PRIMARY_IF:-unavailable}"; echo "$REPLY"
    kv "Default gateway" "$GATEWAY"; echo "$REPLY"
    local n; for n in "${NET_IF[@]}"; do iface_addrs "$n"; kv "  $n" "$REPLY"; echo "$REPLY"; done
    echo
    echo "${C_GRAY}Values are what this Linux environment reports; in a VM/WSL they describe virtual hardware.${C_RESET}"
}
