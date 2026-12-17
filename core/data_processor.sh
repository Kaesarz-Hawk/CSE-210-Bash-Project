#!/usr/bin/env bash
# =============================================================================
# core/data_processor.sh - Formatting and calculation helpers
#
# Convention: hot-path helpers return their result in the global variable
# REPLY (no sub-shell, so no extra process is forked on every screen refresh).
# =============================================================================

# Current time in milliseconds -> NOW_MS  (EPOCHREALTIME needs Bash 5)
now_ms() {
    if [[ -n ${EPOCHREALTIME:-} ]]; then
        local t=$EPOCHREALTIME frac=${EPOCHREALTIME#*.}
        NOW_MS=$(( ${t%.*} * 1000 + 10#${frac:0:3} ))
    else
        NOW_MS=$(( $(date +%s) * 1000 ))
    fi
}

now_epoch()  { printf -v REPLY '%(%s)T' -1; }
ts_human()   { printf -v REPLY '%(%Y-%m-%d %H:%M:%S)T' "${1:--1}"; }
ts_clock()   { printf -v REPLY '%(%H:%M:%S)T' "${1:--1}"; }
ts_file()    { printf -v REPLY '%(%Y%m%d-%H%M%S)T' -1; }
ts_iso() {                      # 2026-12-16T14:05:11+06:00
    local z
    printf -v REPLY '%(%Y-%m-%dT%H:%M:%S)T' -1
    printf -v z '%(%z)T' -1
    REPLY+="${z:0:3}:${z:3:2}"
}

# Bytes -> "1.5 GiB"
fmt_bytes() {
    local b=${1:-0} i=0 frac=0
    local -a u=(B KiB MiB GiB TiB PiB)
    while (( b >= 1024 && i < 5 )); do
        frac=$(( (b % 1024) * 10 / 1024 )); b=$(( b / 1024 )); (( i++ ))
    done
    if (( i == 0 )); then REPLY="$b B"; else REPLY="$b.$frac ${u[i]}"; fi
}

# Kibibytes -> human readable
fmt_kb() { fmt_bytes $(( ${1:-0} * 1024 )); }

# Bytes per second -> "12.3 KiB/s"
fmt_rate() { fmt_bytes "${1:-0}"; REPLY+="/s"; }

# Seconds -> "3d 4h 12m" / "5m 03s"
fmt_duration() {
    local s=${1:-0} d h m
    d=$(( s / 86400 )); h=$(( s % 86400 / 3600 )); m=$(( s % 3600 / 60 ))
    if   (( d > 0 )); then REPLY="${d}d ${h}h ${m}m"
    elif (( h > 0 )); then REPLY="${h}h ${m}m"
    else printf -v REPLY '%dm %02ds' "$m" $(( s % 60 )); fi
}

# Percentage of a/b as an integer -> REPLY (0 when b is 0)
pct_of() { if (( ${2:-0} > 0 )); then REPLY=$(( $1 * 100 / $2 )); else REPLY=0; fi; }

clamp() { local v=$1 lo=$2 hi=$3; (( v < lo )) && v=$lo; (( v > hi )) && v=$hi; REPLY=$v; }

# Truncate plain text to N characters, adding an ellipsis.
trunc() {
    local s=$1 n=$2
    if (( ${#s} > n )); then
        if (( n > 1 )); then REPLY="${s:0:n-1}~"; else REPLY="${s:0:n}"; fi
    else REPLY=$s; fi
}

# JSON string escaping (no jq dependency)
json_escape() {
    local s=$1
    s=${s//\\/\\\\}; s=${s//\"/\\\"}
    s=${s//$'\n'/\\n}; s=${s//$'\r'/\\r}; s=${s//$'\t'/\\t}
    s=${s//[[:cntrl:]]/}
    REPLY=$s
}

# CSV field quoting (RFC 4180)
csv_escape() {
    local s=$1
    if [[ $s == *[,\"$'\n']* ]]; then s=${s//\"/\"\"}; REPLY="\"$s\""; else REPLY=$s; fi
}

# HTML escaping for the HTML report
html_escape() {
    # replacements are quoted so "&" is literal on every Bash version
    # (Bash 5.2 treats an unquoted & in a replacement as "the matched text")
    local s=$1
    s=${s//&/"&amp;"}; s=${s//</"&lt;"}; s=${s//>/"&gt;"}; s=${s//\"/"&quot;"}
    REPLY=$s
}

# Spark-line from a list of integers scaled 0..MAX:  sparkline MAX v1 v2 ...
sparkline() {
    local max=$1; shift
    local -a lv
    if (( UI_UNICODE )); then lv=(▁ ▂ ▃ ▄ ▅ ▆ ▇ █); else lv=(. : - = + '*' '#' '@'); fi
    (( max < 1 )) && max=1
    local out="" v i
    for v in "$@"; do
        (( v < 0 )) && v=0; (( v > max )) && v=$max
        i=$(( v * 7 / max ))
        out+=${lv[i]}
    done
    REPLY=$out
}

# Hex helpers ---------------------------------------------------------------
hex2dec() { REPLY=$(( 16#$1 )); }
