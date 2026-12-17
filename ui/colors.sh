#!/usr/bin/env bash
# =============================================================================
# ui/colors.sh - ANSI colour palette with monochrome fallback
#
# Palette (from docs/UI_SPECIFICATION.md): cyan = accent, green = healthy,
# yellow = warning, red = critical, grey = secondary text.
# Only the 16 basic ANSI colours are used - no true-colour assumptions.
# =============================================================================

SX_COLOR=0

ui_set_color() {   # 1 = colour on, 0 = monochrome
    SX_COLOR=$1
    if (( SX_COLOR )); then
        C_RESET=$'\e[0m';  C_BOLD=$'\e[1m';   C_DIM=$'\e[2m';  C_REV=$'\e[7m'
        C_RED=$'\e[31m';   C_GREEN=$'\e[32m'; C_YELLOW=$'\e[33m'
        C_BLUE=$'\e[34m';  C_MAGENTA=$'\e[35m'; C_CYAN=$'\e[36m'; C_WHITE=$'\e[97m'
        C_GRAY=$'\e[90m';  C_BRED=$'\e[1;31m'; C_BGREEN=$'\e[1;32m'
        C_BYELLOW=$'\e[1;33m'; C_BCYAN=$'\e[1;36m'
        C_SEL=$'\e[1;30;46m'            # selected row: black on cyan
        C_CRIT=$'\e[1;97;41m'           # critical badge: white on red
    else
        C_RESET= C_BOLD= C_DIM= C_REV= C_RED= C_GREEN= C_YELLOW= C_BLUE= C_MAGENTA=
        C_CYAN= C_WHITE= C_GRAY= C_BRED= C_BGREEN= C_BYELLOW= C_BCYAN= C_SEL= C_CRIT=
    fi
}

# Run a function with colours disabled (used when writing plain-text reports).
with_plain() {
    local saved=$SX_COLOR
    ui_set_color 0
    "$@"
    ui_set_color "$saved"
}

# Colour for a usage percentage given a warning threshold -> REPLY
level_color() {  # pct warn
    if   (( $1 >= $2 ));            then REPLY=$C_BRED
    elif (( $1 >= $2 * 70 / 100 )); then REPLY=$C_BYELLOW
    else                                 REPLY=$C_BGREEN; fi
}

# Colour for an alert severity -> REPLY
sev_color() {
    case $1 in
        CRITICAL) REPLY=$C_CRIT ;;
        HIGH)     REPLY=$C_BRED ;;
        MEDIUM)   REPLY=$C_BYELLOW ;;
        LOW)      REPLY=$C_CYAN ;;
        *)        REPLY=$C_BLUE ;;
    esac
}

ui_colors_init() {
    local want=0
    case ${COLOR:-auto} in
        on)  want=1 ;;
        off) want=0 ;;
        *)   [[ -t 1 && -z ${NO_COLOR:-} && ${TERM:-dumb} != dumb ]] && want=1 ;;
    esac
    [[ ${SX_FORCE_NO_COLOR:-0} == 1 ]] && want=0
    ui_set_color "$want"
}
