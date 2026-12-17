#!/usr/bin/env bash
# =============================================================================
# ui/navigation.sh - keyboard input, scrolling list widget and text pager
# =============================================================================

KEY=""

# Read ONE logical key into $KEY.
#   UP DOWN LEFT RIGHT HOME END PGUP PGDN ENTER ESC TAB BACKSPACE DEL
#   TIMEOUT (no key within the timeout, or a signal interrupted the read)
#   EOF     (stdin closed - lets loops terminate instead of spinning)
#   anything else = the literal character
read_key() {  # [timeout-seconds]
    local k="" rest="" st
    KEY=""
    if [[ -n ${1:-} ]]; then IFS= read -rsn1 -t "$1" k; st=$?; else IFS= read -rsn1 k; st=$?; fi
    if   (( st > 128 )); then KEY=TIMEOUT; return 0
    elif (( st != 0 ));  then KEY=EOF;     return 0; fi
    case $k in
        $'\e')
            IFS= read -rsn2 -t 0.05 rest
            case $rest in
                '[A'|'OA') KEY=UP ;;   '[B'|'OB') KEY=DOWN ;;
                '[C'|'OC') KEY=RIGHT ;; '[D'|'OD') KEY=LEFT ;;
                '[H'|'OH') KEY=HOME ;; '[F'|'OF') KEY=END ;;
                '[5') IFS= read -rsn1 -t 0.05 _; KEY=PGUP ;;
                '[6') IFS= read -rsn1 -t 0.05 _; KEY=PGDN ;;
                '[1'|'[7') IFS= read -rsn1 -t 0.05 _; KEY=HOME ;;
                '[4'|'[8') IFS= read -rsn1 -t 0.05 _; KEY=END ;;
                '[3') IFS= read -rsn1 -t 0.05 _; KEY=DEL ;;
                '') KEY=ESC ;;
                *)  KEY=OTHER ;;
            esac ;;
        '')              KEY=ENTER ;;
        $'\t')           KEY=TAB ;;
        $'\x7f'|$'\b')   KEY=BACKSPACE ;;
        *)               KEY=$k ;;
    esac
    return 0
}

# Wait for any key (used after a message).
wait_key() { read_key; }

# -----------------------------------------------------------------------------
# Scrollable, selectable list.
#
# Caller sets:   LV_TITLE  LV_HEADER  LV_ITEMS[]  LV_HINT  LV_INFO[]  LV_EMPTY
# Widget keeps:  LV_SEL (selected index)  LV_TOP (first visible index)
# list_run draws, handles movement keys itself and RETURNS on any other key
# (including TIMEOUT so callers can refresh live data).
# -----------------------------------------------------------------------------
LV_TITLE="" LV_HEADER="" LV_HINT="" LV_EMPTY="(nothing to show)"
LV_ITEMS=() LV_INFO=() LV_SEL=0 LV_TOP=0 LV_PAGE=10

list_reset() { LV_SEL=0; LV_TOP=0; }

list_draw() {
    local total=${#LV_ITEMS[@]} i line visible info
    if ui_too_small; then draw_too_small; return; fi
    fb_begin
    ui_title_bar "$LV_TITLE"
    for info in "${LV_INFO[@]}"; do box_row "$info"; done
    (( LV_SEL >= total )) && LV_SEL=$(( total - 1 )); (( LV_SEL < 0 )) && LV_SEL=0
    local pos=""; (( total > 0 )) && pos="${C_GRAY}$(( LV_SEL + 1 ))/${total}${C_RESET}"
    box_sep "" "$pos"
    [[ -n $LV_HEADER ]] && box_row "${C_BOLD}${C_BCYAN}${LV_HEADER}${C_RESET}"
    # rows left for items: everything above the bottom border (row FB_MAX)
    visible=$(( FB_MAX - FB_ROW ))
    (( visible < 1 )) && visible=1
    LV_PAGE=$visible
    (( LV_SEL < LV_TOP )) && LV_TOP=$LV_SEL
    (( LV_SEL >= LV_TOP + visible )) && LV_TOP=$(( LV_SEL - visible + 1 ))
    (( LV_TOP < 0 )) && LV_TOP=0
    if (( total == 0 )); then
        box_row "${C_GRAY}${LV_EMPTY}${C_RESET}"; (( visible-- ))
    fi
    for (( i = LV_TOP; i < total && i < LV_TOP + visible; i++ )); do
        if (( i == LV_SEL )); then
            strip_ansi "${LV_ITEMS[i]}"; line=${REPLY:0:UI_W-8}
            pad_to "$line" $(( UI_W - 8 ))
            box_row "${C_SEL}${CH_SEL} ${REPLY}${C_RESET}"
        else
            box_row "  ${LV_ITEMS[i]}"
        fi
    done
    while (( FB_ROW < FB_MAX )); do box_blank; done
    box_bottom
    draw_footer "$LV_HINT"
    fb_flush
}

list_run() {  # [refresh-timeout]
    local total
    while true; do
        (( UI_RESIZED )) && ui_get_size
        list_draw
        read_key "${1:-}"
        total=${#LV_ITEMS[@]}
        case $KEY in
            UP)    (( LV_SEL > 0 )) && (( LV_SEL-- )) ;;
            DOWN)  (( LV_SEL < total - 1 )) && (( LV_SEL++ )) ;;
            PGUP)  LV_SEL=$(( LV_SEL - LV_PAGE )); (( LV_SEL < 0 )) && LV_SEL=0 ;;
            PGDN)  LV_SEL=$(( LV_SEL + LV_PAGE )); (( LV_SEL > total - 1 )) && LV_SEL=$(( total - 1 )); (( LV_SEL < 0 )) && LV_SEL=0 ;;
            HOME)  LV_SEL=0 ;;
            END)   LV_SEL=$(( total - 1 )); (( LV_SEL < 0 )) && LV_SEL=0 ;;
            k)     (( LV_SEL > 0 )) && (( LV_SEL-- )) ;;      # vim-style keys also work
            j)     (( LV_SEL < total - 1 )) && (( LV_SEL++ )) ;;
            *)     return 0 ;;
        esac
    done
}

# -----------------------------------------------------------------------------
# Text pager: scroll through a block of text (lines may contain colours).
# -----------------------------------------------------------------------------
ui_pager() {  # title text [live-function]
    local title=$1 text=$2 top=0 total body i
    local -a lines
    mapfile -t lines <<< "$text"
    total=${#lines[@]}
    while true; do
        (( UI_RESIZED )) && ui_get_size
        if ui_too_small; then draw_too_small; else
            fb_begin
            ui_title_bar "$title"
            body=$(( FB_MAX - 2 ))
            (( top > total - body )) && top=$(( total - body )); (( top < 0 )) && top=0
            for (( i = top; i < top + body && i < total; i++ )); do box_row "${lines[i]}"; done
            while (( FB_ROW < FB_MAX )); do box_blank; done
            box_bottom
            local last=$(( top + body )); (( last > total )) && last=$total
            draw_footer "[${CH_UP}/${CH_DOWN}] Scroll  [PgUp/PgDn] Page  [Home/End] Jump  [Q/Esc] Back   lines $(( total ? top + 1 : 0 ))-${last} of ${total}"
            fb_flush
        fi
        read_key
        case $KEY in
            UP|k)   (( top > 0 )) && (( top-- )) ;;
            DOWN|j) (( top < total - body )) && (( top++ )) ;;
            PGUP)   top=$(( top - body )); (( top < 0 )) && top=0 ;;
            PGDN|' ') top=$(( top + body )) ;;
            HOME)   top=0 ;;
            END)    top=$(( total )) ;;
            q|Q|ESC|LEFT|EOF) return 0 ;;
        esac
    done
}

# Render a plain-text-producing function into the pager.
view_function() {  # title function [args...]
    local title=$1; shift
    local out; out=$("$@" 2>&1)
    ui_pager "$title" "$out"
}

# -----------------------------------------------------------------------------
# Numbered sub-menu built on the list widget.
#   caller sets SUBMENU_ITEMS=(...)  then:  submenu "Title" "subtitle"
#   result: MENU_CHOICE = 0-based index, or -1 when the user went back.
#   Digits 1-9 jump straight to an entry.
# -----------------------------------------------------------------------------
SUBMENU_ITEMS=() MENU_CHOICE=-1
submenu() {  # title subtitle
    local i n=${#SUBMENU_ITEMS[@]}
    LV_TITLE=$1
    LV_HEADER=""
    LV_HINT="[${CH_UP}/${CH_DOWN}] Navigate  [Enter] Select  [1-9] Jump  [Q/Esc] Back"
    LV_INFO=("${C_GRAY}${2:-}${C_RESET}" "")
    LV_ITEMS=()
    for (( i = 0; i < n; i++ )); do
        printf -v REPLY '%s%2d%s  %s' "$C_BCYAN" $(( i + 1 )) "$C_RESET" "${SUBMENU_ITEMS[i]}"
        LV_ITEMS+=("$REPLY")
    done
    list_reset
    while true; do
        list_run
        case $KEY in
            ENTER) MENU_CHOICE=$LV_SEL; break ;;
            [1-9]) (( KEY <= n )) && { MENU_CHOICE=$(( KEY - 1 )); break; } ;;
            q|Q|ESC|LEFT|EOF) MENU_CHOICE=-1; break ;;
        esac
    done
    LV_INFO=()
}
