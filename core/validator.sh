#!/usr/bin/env bash
# =============================================================================
# core/validator.sh - Input validation helpers
#
# Every value that comes from the user (keyboard, config file, CLI argument)
# passes through one of these functions before it is used.  All functions are
# pure: they only return 0 (valid) or 1 (invalid) and never print anything.
# =============================================================================

# Unsigned decimal integer, at most 9 digits (prevents arithmetic overflow).
is_uint() { [[ $1 =~ ^[0-9]{1,9}$ ]]; }

# Integer within an inclusive range:  is_int_range VALUE MIN MAX
is_int_range() { is_uint "$1" && (( 10#$1 >= $2 && 10#$1 <= $3 )); }

# Linux PID: positive number, no leading zero, within pid_max (4194304).
is_valid_pid() { [[ $1 =~ ^[1-9][0-9]{0,6}$ ]] && (( $1 <= 4194304 )); }

# TCP/UDP port 1-65535.
is_valid_port() { is_int_range "$1" 1 65535; }

# Dotted-quad IPv4 address, every octet 0-255.
is_valid_ipv4() {
    local ip=$1 o
    [[ $ip =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || return 1
    local IFS=.
    for o in $ip; do (( 10#$o <= 255 )) || return 1; done
    return 0
}

# Loose IPv6 check (hex digits, colons, optional embedded IPv4 tail).
is_valid_ipv6() { [[ $1 == *:* && $1 =~ ^[0-9a-fA-F:.]{2,45}$ ]]; }

is_valid_ip() { is_valid_ipv4 "$1" || is_valid_ipv6 "$1"; }

is_bool() { [[ $1 == true || $1 == false ]]; }

# Comma separated list of valid ports, e.g. "22,80,4444"
is_port_list() {
    local list=$1 p
    [[ -n $list ]] || return 1
    local IFS=,
    for p in $list; do is_valid_port "$p" || return 1; done
    return 0
}

# Search text: printable, no control characters, at most 64 characters.
is_safe_search() { [[ ${#1} -le 64 && $1 != *[[:cntrl:]]* ]]; }

# Directory that exists and is readable.  Sets VALIDATION_MSG on failure.
validate_dir() {
    VALIDATION_MSG=""
    local d=$1
    if [[ -z $d ]];        then VALIDATION_MSG="path is empty";            return 1; fi
    if [[ $d == *[[:cntrl:]]* ]]; then VALIDATION_MSG="path has control characters"; return 1; fi
    if [[ ! -e $d ]];      then VALIDATION_MSG="'$d' does not exist";      return 1; fi
    if [[ ! -d $d ]];      then VALIDATION_MSG="'$d' is not a directory";  return 1; fi
    if [[ ! -r $d || ! -x $d ]]; then VALIDATION_MSG="'$d' is not readable (permission denied)"; return 1; fi
    return 0
}

# Make a value safe for a tab-separated record: no tabs/newlines/control
# characters, and never empty (empty fields would collapse when read back).
sanitize_field() {
    local s=$1
    s=${s//$'\t'/ }
    s=${s//$'\n'/ }
    s=${s//$'\r'/ }
    s=${s//[[:cntrl:]]/}
    [[ -n $s ]] || s="-"
    REPLY=$s
}

# Validate one configuration setting.  Sets VALIDATION_MSG describing the rule.
validate_setting() {
    local k=$1 v=$2
    VALIDATION_MSG=""
    case $k in
        REFRESH_INTERVAL)       is_int_range "$v" 1 60        || VALIDATION_MSG="must be a whole number 1-60 (seconds)" ;;
        HISTORY_INTERVAL)       is_int_range "$v" 1 3600      || VALIDATION_MSG="must be a whole number 1-3600 (seconds)" ;;
        SCAN_INTERVAL)          is_int_range "$v" 5 3600      || VALIDATION_MSG="must be a whole number 5-3600 (seconds)" ;;
        CPU_WARNING|RAM_WARNING|DISK_WARNING|SWAP_WARNING)
                                is_int_range "$v" 1 100       || VALIDATION_MSG="must be a percentage 1-100" ;;
        PROC_CPU_THRESHOLD)     is_int_range "$v" 1 800       || VALIDATION_MSG="must be 1-800 (% of one CPU core)" ;;
        PROC_MEM_THRESHOLD)     is_int_range "$v" 1 100       || VALIDATION_MSG="must be a percentage 1-100" ;;
        SUSTAINED_SAMPLES)      is_int_range "$v" 1 20        || VALIDATION_MSG="must be 1-20 samples" ;;
        CONN_THRESHOLD)         is_int_range "$v" 2 10000     || VALIDATION_MSG="must be 2-10000 connections" ;;
        PORTSCAN_THRESHOLD)     is_int_range "$v" 2 1000      || VALIDATION_MSG="must be 2-1000 distinct ports" ;;
        NET_RATE_THRESHOLD_KB)  is_int_range "$v" 1 100000000 || VALIDATION_MSG="must be 1-100000000 (KB/s)" ;;
        AUTH_FAIL_THRESHOLD)    is_int_range "$v" 1 10000     || VALIDATION_MSG="must be 1-10000 attempts" ;;
        ALERT_RETENTION_DAYS|HISTORY_RETENTION_DAYS)
                                is_int_range "$v" 1 3650      || VALIDATION_MSG="must be 1-3650 (days)" ;;
        NETWORK_MONITOR|SECURITY_MONITOR|HISTORY_ENABLED|AUTO_SCAN)
                                is_bool "$v"                  || VALIDATION_MSG="must be true or false" ;;
        COLOR|UNICODE)          [[ $v == auto || $v == on || $v == off ]] || VALIDATION_MSG="must be auto, on or off" ;;
        SUSPICIOUS_PORTS)       is_port_list "$v"             || VALIDATION_MSG="must be a comma separated list of ports (e.g. 23,4444)" ;;
        *)                      VALIDATION_MSG="unknown setting" ;;
    esac
    [[ -z $VALIDATION_MSG ]]
}
