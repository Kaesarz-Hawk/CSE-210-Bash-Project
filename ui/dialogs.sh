#!/usr/bin/env bash
# =============================================================================
# ui/dialogs.sh - modal dialogs drawn over the current screen
# =============================================================================

# Draw a centred dialog: dialog_draw TITLE COLOUR line1 line2 ...
# Sets DLG_ROW / DLG_COL / DLG_BODY_ROW so callers can position the cursor.
dialog_draw() {
    local title=$1 col=$2; shift 2
    local width=$(( UI_W - 8 )); (( width > 72 )) && width=72
    local inner=$(( width - 4 )) line wrapped
    local -a body=()
    for line in "$@"; do
        if [[ -z $line ]]; then body+=(""); continue; fi
        while IFS= read -r wrapped; do body+=("$wrapped"); done < <(fold -s -w "$inner" <<< "$line")
    done
    local height=$(( ${#body[@]} + 2 ))
    DLG_ROW=$(( (UI_H - height) / 2 )); (( DLG_ROW < 1 )) && DLG_ROW=1
    DLG_COL=$(( (UI_W - width) / 2 + 1 )); (( DLG_COL < 1 )) && DLG_COL=1
    local out="" r=$DLG_ROW t="${title:0:inner-2}"
    out+=$'\e['"$r;${DLG_COL}H${col}${B_TL}${B_H} ${C_BOLD}${t}${C_RESET}${col} ${HLINE:0:width-5-${#t}}${B_TR}${C_RESET}"
    (( r++ ))
    for line in "${body[@]}"; do
        pad_to "$line" "$inner"
        out+=$'\e['"$r;${DLG_COL}H${col}${B_V}${C_RESET} ${REPLY} ${col}${B_V}${C_RESET}"
        (( r++ ))
    done
    out+=$'\e['"$r;${DLG_COL}H${col}${B_BL}${HLINE:0:width-2}${B_BR}${C_RESET}"
    DLG_BODY_ROW=$(( r - 1 )); DLG_INNER_COL=$(( DLG_COL + 2 ))
    printf '%s' "$out"
}

# Yes/No question.  Returns 0 for yes.  Default answer is NO.
ui_confirm() {  # message
    dialog_draw "Confirm" "$C_BYELLOW" "$1" "" "${C_BOLD}[Y]${C_RESET} Yes    ${C_BOLD}[N]${C_RESET} No (default)"
    while true; do
        read_key
        case $KEY in
            y|Y) return 0 ;;
            n|N|ESC|ENTER|EOF) return 1 ;;
        esac
    done
}

# Dangerous action: the user must type an exact word.  Returns 0 on match.
ui_confirm_typed() {  # message word
    local word=$2 ans=""
    dialog_draw "DANGEROUS ACTION" "$C_BRED" "$1" "" "Type ${C_BOLD}${word}${C_RESET} and press Enter to confirm, or just Enter to cancel:" ""
    printf '\e[%d;%dH' "$DLG_BODY_ROW" "$DLG_INNER_COL"
    cursor_show
    IFS= read -r ans
    cursor_hide
    [[ $ans == "$word" ]]
}

# Ask for one line of text -> REPLY ("" when cancelled).
ui_input() {  # prompt [hint]
    local ans=""
    dialog_draw "Input" "$C_BCYAN" "$1" "${2:+${C_GRAY}$2${C_RESET}}" ""
    printf '\e[%d;%dH> ' "$DLG_BODY_ROW" "$DLG_INNER_COL"
    cursor_show
    IFS= read -r -e ans
    local st=$?
    cursor_hide
    (( st != 0 )) && ans=""
    ans=${ans//[[:cntrl:]]/}
    REPLY=$ans
}

# Informational / error message, any key closes it.
ui_message() {  # title message [colour]
    dialog_draw "$1" "${3:-$C_BCYAN}" "$2" "" "${C_GRAY}Press any key to continue${C_RESET}"
    read_key
}
ui_error() { ui_message "Error" "$1" "$C_BRED"; }
ui_info()  { ui_message "Information" "$1" "$C_BCYAN"; }
