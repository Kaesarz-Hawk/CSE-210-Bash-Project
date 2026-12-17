#!/usr/bin/env bash
# =============================================================================
# core/initializer.sh - paths, configuration and environment detection
# =============================================================================

SX_VERSION="1.0.0"
SX_NAME="SENTINEL-X"

# Every user-tunable setting.  Order here is the order written to settings.conf
SETTING_KEYS=(
    REFRESH_INTERVAL HISTORY_INTERVAL SCAN_INTERVAL
    CPU_WARNING RAM_WARNING DISK_WARNING SWAP_WARNING
    PROC_CPU_THRESHOLD PROC_MEM_THRESHOLD SUSTAINED_SAMPLES
    CONN_THRESHOLD PORTSCAN_THRESHOLD NET_RATE_THRESHOLD_KB AUTH_FAIL_THRESHOLD
    NETWORK_MONITOR SECURITY_MONITOR HISTORY_ENABLED AUTO_SCAN
    ALERT_RETENTION_DAYS HISTORY_RETENTION_DAYS
    SUSPICIOUS_PORTS COLOR UNICODE
)

settings_defaults() {
    REFRESH_INTERVAL=2
    HISTORY_INTERVAL=10
    SCAN_INTERVAL=30
    CPU_WARNING=85
    RAM_WARNING=90
    DISK_WARNING=85
    SWAP_WARNING=50
    PROC_CPU_THRESHOLD=80
    PROC_MEM_THRESHOLD=40
    SUSTAINED_SAMPLES=3
    CONN_THRESHOLD=25
    PORTSCAN_THRESHOLD=6
    NET_RATE_THRESHOLD_KB=5000
    AUTH_FAIL_THRESHOLD=5
    NETWORK_MONITOR=true
    SECURITY_MONITOR=true
    HISTORY_ENABLED=true
    AUTO_SCAN=true
    ALERT_RETENTION_DAYS=30
    HISTORY_RETENTION_DAYS=14
    SUSPICIOUS_PORTS="23,1337,3389,4444,5555,5900,6666,6667,9001,12345,31337"
    COLOR=auto
    UNICODE=auto
}

# --- Runtime directories ------------------------------------------------------
init_paths() {
    SX_CONFIG_DIR=${SENTINEL_CONFIG_DIR:-$HOME/.config/sentinel-x}
    SX_DATA_DIR=${SENTINEL_DATA_DIR:-$HOME/.local/share/sentinel-x}
    SX_CACHE_DIR=${SENTINEL_CACHE_DIR:-$HOME/.cache/sentinel-x}
    SX_REPORT_DIR=${SENTINEL_REPORT_DIR:-$HOME/sentinel-x-reports}

    SX_CONFIG_FILE=$SX_CONFIG_DIR/settings.conf
    SX_BASELINE_DIR=$SX_DATA_DIR/baseline
    SX_BASELINE_FILE=$SX_BASELINE_DIR/baseline-v1.tsv
    SX_HISTORY_DIR=$SX_DATA_DIR/history
    SX_SYS_CSV=$SX_HISTORY_DIR/system-metrics.csv
    SX_NET_CSV=$SX_HISTORY_DIR/network-metrics.csv
    SX_ALERT_DIR=$SX_DATA_DIR/alerts
    SX_ALERT_JSONL=$SX_ALERT_DIR/alerts.jsonl
    SX_STATE_DIR=$SX_DATA_DIR/state
    SX_ALERT_STATE=$SX_STATE_DIR/alert-state.tsv
    SX_ALLOWLIST=$SX_STATE_DIR/allowlist.tsv
    SX_ALERT_COUNTER=$SX_STATE_DIR/alert-counter
    SX_LOG_DIR=$SX_DATA_DIR/logs
    SX_LOG_FILE=$SX_LOG_DIR/sentinel.log
    SX_SOCK_FILE=$SX_CACHE_DIR/sockets.tsv
}

# Create runtime directories with restrictive permissions (700).
init_dirs() {
    local d
    for d in "$SX_CONFIG_DIR" "$SX_DATA_DIR" "$SX_CACHE_DIR" "$SX_BASELINE_DIR" \
             "$SX_HISTORY_DIR" "$SX_ALERT_DIR" "$SX_STATE_DIR" "$SX_LOG_DIR"; do
        if ! mkdir -p "$d" 2>/dev/null; then
            echo "ERROR: cannot create directory $d" >&2
            return 1
        fi
        chmod 700 "$d" 2>/dev/null
    done
    return 0
}

# --- Configuration ------------------------------------------------------------
# The config file is NEVER sourced (that would execute arbitrary code).  It is
# parsed line by line, each key is checked against a whitelist and each value is
# validated before being applied.
CONFIG_WARNINGS=()

load_config() {
    settings_defaults
    CONFIG_WARNINGS=()
    local file=${1:-$SX_CONFIG_FILE}

    if [[ ! -f $file ]]; then
        # first run: install default config shipped with the project
        if [[ -f $SX_ROOT/config/settings.conf ]]; then
            cp "$SX_ROOT/config/settings.conf" "$file" 2>/dev/null && chmod 600 "$file" 2>/dev/null
        fi
        [[ -f $file ]] || return 0
    fi
    if [[ ! -r $file ]]; then
        CONFIG_WARNINGS+=("config file not readable, using defaults")
        return 0
    fi

    local line key val n=0
    while IFS= read -r line || [[ -n $line ]]; do
        (( n++ ))
        line=${line%%#*}                              # strip comments
        line=${line#"${line%%[![:space:]]*}"}         # ltrim
        line=${line%"${line##*[![:space:]]}"}         # rtrim
        [[ -z $line ]] && continue
        if [[ $line =~ ^([A-Z_]+)=(.*)$ ]]; then
            key=${BASH_REMATCH[1]} val=${BASH_REMATCH[2]}
            val=${val#\"}; val=${val%\"}
            if validate_setting "$key" "$val"; then
                printf -v "$key" '%s' "$val"
            else
                CONFIG_WARNINGS+=("line $n: $key=$val rejected ($VALIDATION_MSG); default kept")
            fi
        else
            CONFIG_WARNINGS+=("line $n: not a KEY=VALUE line, ignored")
        fi
    done < "$file"
    return 0
}

# Write every setting back to disk atomically.
save_config() {
    local k tmp
    tmp=$(mktemp "$SX_CONFIG_DIR/.settings.XXXXXX") || return 1
    {
        echo "# SENTINEL-X settings - edit here or via Administration > Settings."
        echo "# Values are validated on load; invalid values fall back to defaults."
        for k in "${SETTING_KEYS[@]}"; do printf '%s="%s"\n' "$k" "${!k}"; done
    } > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$SX_CONFIG_FILE"
}

# --- Environment detection ----------------------------------------------------
detect_environment() {
    ENV_KIND="Native Linux"
    IS_WSL=0
    if [[ -r /proc/version ]] && grep -qi -E 'microsoft|wsl' /proc/version 2>/dev/null; then
        IS_WSL=1
        if grep -qi 'wsl2' /proc/version 2>/dev/null || [[ -n ${WSL_INTEROP:-} ]]; then
            ENV_KIND="WSL2"
        else
            ENV_KIND="WSL1"
        fi
    elif [[ -f /.dockerenv ]]; then
        ENV_KIND="Container"
    fi
    if (( IS_WSL )); then
        SCOPE_LABEL="Linux environment (${ENV_KIND}) - Windows host processes are not visible"
    else
        SCOPE_LABEL="Linux system ($ENV_KIND)"
    fi
    HAS_SYSTEMD=0
    [[ -d /run/systemd/system ]] && HAS_SYSTEMD=1
    return 0
}

# Resolve a tri-state (auto/on/off) switch.
resolve_switch() { # value auto_default
    case $1 in on) return 0 ;; off) return 1 ;; *) [[ $2 == 1 ]] ;; esac
}
