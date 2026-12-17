#!/usr/bin/env bash
# =============================================================================
# ui/components.sh + tables - small reusable text building blocks
#
# These helpers produce PLAIN-TEXT-FRIENDLY strings (colour codes disappear in
# monochrome mode), so the same output works on screen and in TXT reports.
# =============================================================================

# "Label         value"  (label in grey, fixed width) -> REPLY
kv() {  # key value [keywidth]
    printf -v REPLY '%s%-*s%s %s' "$C_GRAY" "${3:-18}" "$1" "$C_RESET" "$2"
}

# Section heading used inside pager/report text
section() {
    local t=$1 line
    printf '%s%s%s\n' "$C_BCYAN" "$t" "$C_RESET"
    line=${HLINE:0:${#t}}
    printf '%s%s%s\n' "$C_GRAY" "$line" "$C_RESET"
}

# Coloured percentage text  " 42%" -> REPLY
pct_text() {  # pct warn
    level_color "$1" "$2"
    printf -v REPLY '%s%3d%%%s' "$REPLY" "$1" "$C_RESET"
}

# Inline badge for a boolean-ish state -> REPLY
state_badge() {  # text kind(ok|warn|bad|info)
    case $2 in
        ok)   REPLY="${C_BGREEN}${1}${C_RESET}" ;;
        warn) REPLY="${C_BYELLOW}${1}${C_RESET}" ;;
        bad)  REPLY="${C_BRED}${1}${C_RESET}" ;;
        *)    REPLY="${C_CYAN}${1}${C_RESET}" ;;
    esac
}

# Table header line (bold) -> printed
table_header() { printf '%s%s%s\n' "$C_BOLD$C_BCYAN" "$1" "$C_RESET"; }

# Right-trim helper for table cells
cell() {  # text width -> REPLY exactly width chars (left aligned, truncated)
    local s=$1 w=$2
    (( ${#s} > w )) && s="${s:0:w-1}~"
    printf -v REPLY '%-*s' "$w" "$s"
}

# Footer hint text constants
HINT_BACK="[Q/Esc] Back"
