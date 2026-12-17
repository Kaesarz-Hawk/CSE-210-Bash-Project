#!/usr/bin/env bash
# =============================================================================
# ui/renderer.sh - frame buffer, boxes and terminal control
#
# Screens are drawn into a string buffer (FB) and written with ONE printf.
# Every line is positioned with an absolute cursor address and ends with
# "clear to end of line", so the screen is never blanked between refreshes
# (no flicker).
# =============================================================================

UI_W=80 UI_H=24 UI_UNICODE=0 UI_ACTIVE=0 UI_RESIZED=0
FB="" FB_ROW=1 FB_MAX=23
SPACES=$(printf '%*s' 400 '')

ui_detect_unicode() {
    local loc=${LC_ALL:-${LC_CTYPE:-${LANG:-}}} u=0
    [[ $loc == *[Uu][Tt][Ff]-8* || $loc == *[Uu][Tt][Ff]8* ]] && u=1
    resolve_switch "${UNICODE:-auto}" "$u" && UI_UNICODE=1 || UI_UNICODE=0
    if (( UI_UNICODE )); then
        B_TL=┌ B_TR=┐ B_BL=└ B_BR=┘ B_H=─ B_V=│ B_LT=├ B_RT=┤
        CH_FULL=█ CH_EMPTY=░ CH_DOT=● CH_ARROW=▸ CH_UP=↑ CH_DOWN=↓ CH_SEL='▶'
    else
        B_TL=+ B_TR=+ B_BL=+ B_BR=+ B_H=- B_V='|' B_LT=+ B_RT=+
        CH_FULL='#' CH_EMPTY='.' CH_DOT='*' CH_ARROW='>' CH_UP='^' CH_DOWN='v' CH_SEL='>'
    fi
    local h; printf -v h '%*s' 400 ''; HLINE=${h// /$B_H}
}

# Query terminal size (called at start and after SIGWINCH).
ui_get_size() {
    local r c
    if read -r r c < <(stty size 2>/dev/null) && [[ $r =~ ^[0-9]+$ && $c =~ ^[0-9]+$ && $r -gt 0 ]]; then
        UI_H=$r; UI_W=$c
    else
        UI_H=${LINES:-24}; UI_W=${COLUMNS:-80}
    fi
    (( UI_W > 160 )) && UI_W=160
    FB_MAX=$(( UI_H - 1 ))
    UI_RESIZED=0
}

ui_too_small() { (( UI_W < 76 || UI_H < 22 )); }

ui_init() {
    UI_ACTIVE=1
    printf '\e[?1049h\e[?25l'          # alternate screen buffer, hide cursor
    printf '\e[2J'
}

ui_cleanup() {
    if (( UI_ACTIVE )); then
        printf '\e[0m\e[?25h\e[?1049l'  # reset attrs, show cursor, leave alt screen
        UI_ACTIVE=0
    fi
}

cursor_show() { printf '\e[?25h'; }
cursor_hide() { printf '\e[?25l'; }

# --- frame buffer ---------------------------------------------------------
fb_begin() { FB=""; FB_ROW=1; }

# append one full-width line at the current row (clipped to the body area)
FB_DIRECT=0     # 1 = print lines directly (used by --snapshot)
fb_put() {
    if (( FB_DIRECT )); then printf '%s\n' "$1${C_RESET}"; return 0; fi
    (( FB_ROW > FB_MAX )) && return 0
    FB+=$'\e['"$FB_ROW"$';1H'"$1"$'\e[K'
    (( FB_ROW++ ))
}

# put a line at an absolute row (footer)
fb_at() { (( FB_DIRECT )) && return 0; FB+=$'\e['"$1"$';1H'"$2"$'\e[K'; }

fb_flush() {
    (( FB_DIRECT )) && return 0
    (( FB_ROW <= FB_MAX )) && FB+=$'\e['"$FB_ROW"$';1H\e[J'
    printf '%s' "$FB"
}

# visible length of a string that may contain colour codes -> REPLY
vlen() { local s=${1//$'\e'\[*([0-9;])m/}; REPLY=${#s}; }

# strip colour codes -> REPLY
strip_ansi() { REPLY=${1//$'\e'\[*([0-9;])m/}; }

# pad plain/coloured text with spaces to N visible chars -> REPLY
pad_to() {
    local s=$1 n=$2; vlen "$s"
    local k=$(( n - REPLY )); (( k < 0 )) && k=0
    REPLY="$s${SPACES:0:k}"
}

# --- boxes ----------------------------------------------------------------
# top border with optional title and right-aligned text
box_top() {  # title [right]
    local title=$1 right=${2:-} inner=$(( UI_W - 3 )) left="" rpart="" used fill
    [[ -n $title ]] && left=" ${C_BCYAN}${title}${C_RESET}${C_CYAN} "
    [[ -n $right ]] && rpart=" ${right}${C_CYAN} "
    vlen "$left"; used=$REPLY; vlen "$rpart"; used=$(( used + REPLY + 1 ))
    fill=$(( inner - used )); (( fill < 0 )) && fill=0
    fb_put "${C_CYAN}${B_TL}${B_H}${left}${HLINE:0:fill}${rpart}${B_H}${B_TR}${C_RESET}"
}

box_sep() {  # title [right]
    local title=${1:-} right=${2:-} inner=$(( UI_W - 3 )) left="" rpart="" used fill
    [[ -n $title ]] && left=" ${C_BCYAN}${title}${C_RESET}${C_CYAN} "
    [[ -n $right ]] && rpart=" ${right}${C_CYAN} "
    vlen "$left"; used=$REPLY; vlen "$rpart"; used=$(( used + REPLY + 1 ))
    fill=$(( inner - used )); (( fill < 0 )) && fill=0
    fb_put "${C_CYAN}${B_LT}${B_H}${left}${HLINE:0:fill}${rpart}${B_H}${B_RT}${C_RESET}"
}

box_bottom() { fb_put "${C_CYAN}${B_BL}${HLINE:0:UI_W-2}${B_BR}${C_RESET}"; }

# one content row: pads to the inner width, never overflows the border
box_row() {
    local content=${1:-} inner=$(( UI_W - 4 )) n
    vlen "$content"
    if (( REPLY > inner )); then
        strip_ansi "$content"; content=${REPLY:0:inner}; REPLY=${#content}
    fi
    n=$(( inner - REPLY ))
    fb_put "${C_CYAN}${B_V}${C_RESET} ${content}${C_RESET}${SPACES:0:n} ${C_CYAN}${B_V}${C_RESET}"
}

# two columns inside one row (left padded to half the inner width)
box_row2() {
    local left=$1 right=$2 half=$(( (UI_W - 4 - 3) / 2 ))
    pad_to "$left" "$half"; left=$REPLY
    box_row "${left} ${C_GRAY}${B_V}${C_RESET} ${right}"
}

box_blank() { box_row ""; }

# --- widgets --------------------------------------------------------------
# colour-coded bar of exactly WIDTH characters -> REPLY
draw_progress_bar() {  # pct width warn
    local pct=$1 w=$2 warn=${3:-85} filled col i fs="" es=""
    clamp "$pct" 0 100; pct=$REPLY
    filled=$(( (pct * w + 50) / 100 ))
    level_color "$pct" "$warn"; col=$REPLY
    for (( i = 0; i < filled; i++ )); do fs+=$CH_FULL; done
    for (( i = filled; i < w; i++ )); do es+=$CH_EMPTY; done
    REPLY="${col}${fs}${C_GRAY}${es}${C_RESET}"
}

# "CPU  [#####.....]  42%  suffix" -> REPLY
draw_gauge() {  # label pct width warn [suffix]
    local label=$1 pct=$2 w=$3 warn=$4 suffix=${5:-} bar col
    clamp "$pct" 0 100; pct=$REPLY
    draw_progress_bar "$pct" "$w" "$warn"; bar=$REPLY
    level_color "$pct" "$warn"; col=$REPLY
    printf -v REPLY '%s%-5s%s[%s] %s%3d%%%s%s' "$C_BOLD" "$label" "$C_RESET" "$bar" "$col" "$pct" "$C_RESET" "${suffix:+  $suffix}"
}

# [ HIGH ] style badge with text label (readable without colour) -> REPLY
draw_status_badge() {
    local sev=$1; sev_color "$sev"
    printf -v REPLY '%s%-8s%s' "$REPLY" "[$sev]" "$C_RESET"
}

ui_title_bar() {  # screen title
    local clock; ts_clock; clock=$REPLY
    box_top "SENTINEL-X ${C_GRAY}${CH_ARROW}${C_RESET}${C_BCYAN} ${1}" "${C_BGREEN}${CH_DOT} ONLINE${C_RESET}${C_GRAY} ${clock}${C_RESET}"
}

# Footer pinned to the last terminal row.
draw_footer() {  # hint text
    local hint=$1; strip_ansi "$hint"
    local plain=${REPLY:0:UI_W-1}
    fb_at "$UI_H" "${C_REV} ${plain}${SPACES:0:UI_W-2-${#plain}}${C_RESET}"
}

# Warn when the terminal is too small for the layout.
draw_too_small() {
    fb_begin
    fb_put ""
    fb_put "${C_BYELLOW}  Terminal too small: ${UI_W}x${UI_H}${C_RESET}"
    fb_put "  SENTINEL-X needs at least 76 columns x 22 rows."
    fb_put "  Enlarge the window (or press Q to quit)."
    fb_flush
}
