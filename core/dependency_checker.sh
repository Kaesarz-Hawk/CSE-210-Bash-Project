#!/usr/bin/env bash
# =============================================================================
# core/dependency_checker.sh - distinguishes REQUIRED from OPTIONAL tools
# =============================================================================

DEP_REQUIRED=(awk grep sed ps df find sort date uname stat mktemp timeout)
# tool:what it improves
DEP_OPTIONAL=(
    "ss:faster socket listing (we read /proc/net directly)"
    "ip:interface addresses and routes"
    "lscpu:CPU topology details"
    "lsblk:block device listing"
    "lsof:extra process/socket inspection"
    "journalctl:systemd journal log source"
    "systemctl:failed-service detection"
    "nvidia-smi:NVIDIA GPU information"
    "flock:safe concurrent writes"
    "curl:optional connectivity checks"
    "tput:terminal capability queries"
    "python3:demo listener for security tests"
)

# Fill DEP_MISSING_REQUIRED[] and print nothing.
check_required_deps() {
    DEP_MISSING_REQUIRED=()
    local t
    for t in "${DEP_REQUIRED[@]}"; do
        command -v "$t" >/dev/null 2>&1 || DEP_MISSING_REQUIRED+=("$t")
    done
    if (( BASH_VERSINFO[0] < 4 )); then DEP_MISSING_REQUIRED+=("bash>=4"); fi
    [[ -r /proc/stat && -r /proc/meminfo ]] || DEP_MISSING_REQUIRED+=("/proc")
    (( ${#DEP_MISSING_REQUIRED[@]} == 0 ))
}

# Print a plain-text dependency table (used by Administration and --check).
dep_report() {
    local t entry name why path ok=0
    printf '%s\n' "Bash version : ${BASH_VERSION}"
    printf '%s\n\n' "Environment  : ${ENV_KIND:-unknown}"
    printf '%s\n' "REQUIRED TOOLS"
    for t in "${DEP_REQUIRED[@]}"; do
        if path=$(command -v "$t" 2>/dev/null); then printf '  [ OK ]   %-12s %s\n' "$t" "$path"
        else printf '  [MISSING] %-11s required - application cannot run correctly\n' "$t"; ok=1; fi
    done
    printf '\n%s\n' "OPTIONAL TOOLS (graceful fallback when absent)"
    for entry in "${DEP_OPTIONAL[@]}"; do
        name=${entry%%:*}; why=${entry#*:}
        if path=$(command -v "$name" 2>/dev/null); then printf '  [ OK ]   %-12s %s\n' "$name" "$path"
        else printf '  [ -- ]   %-12s not installed - %s unavailable\n' "$name" "$why"; fi
    done
    return $ok
}

have() { command -v "$1" >/dev/null 2>&1; }
