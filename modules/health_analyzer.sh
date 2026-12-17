#!/usr/bin/env bash
# =============================================================================
# modules/health_analyzer.sh - transparent 0-100 health score
#
# This is a PROJECT-DEFINED indicator, not a certified reliability or security
# rating.  Every component shows its weight, score and the reason.
#
# Weights:  CPU 20 | RAM 25 | Storage 20 | Swap 10 | Services 15 | Security 10
#
# Usage factor for a resource at X% usage with warning threshold W:
#     X <= 0.6*W  -> 100 %   (healthy)
#     X  = W      ->  50 %   (linear drop between)
#     X  = 100    ->   0 %   (linear drop between)
# Security: start at full marks, subtract 6/3/1 per unresolved HIGH/MEDIUM/LOW
#           alert (CRITICAL = 10), minimum 0.
# Services: 1 failed unit = 50 %, 2 or more = 0 %.  If systemd is not available
#           the component is excluded and the remaining weights are rescaled.
# =============================================================================

H_NAME=() H_MAX=() H_SCORE10=() H_NOTE=() H_NA=()
HEALTH_TOTAL=0 HEALTH_GRADE=""

# usage % and warning % -> REPLY factor 0..100
health_factor() {
    local x=$1 w=$2 low f
    (( w < 2 )) && w=2
    low=$(( w * 60 / 100 ))
    if   (( x <= low )); then f=100
    elif (( x <= w ));   then f=$(( 100 - (x - low) * 50 / (w - low > 0 ? w - low : 1) ))
    elif (( x < 100 ));  then f=$(( 50 - (x - w) * 50 / (100 - w > 0 ? 100 - w : 1) ))
    else f=0; fi
    (( f < 0 )) && f=0
    REPLY=$f
}

_h_add() {  # name max factor(0-100)|-1 for n/a  note
    H_NAME+=("$1"); H_MAX+=("$2"); H_NOTE+=("$4")
    if (( $3 < 0 )); then H_SCORE10+=(0); H_NA+=(1)
    else H_SCORE10+=("$(( $2 * $3 / 10 ))"); H_NA+=(0); fi
}

health_calc() {
    H_NAME=() H_MAX=() H_SCORE10=() H_NOTE=() H_NA=()
    local c1 c2 c3
    collect_cpu; sleep 0.25; collect_cpu; c1=$CPU_PCT; sleep 0.25; collect_cpu; c2=$CPU_PCT
    local cpu=$(( (c1 + c2 + CPU_PCT) / 3 ))
    collect_mem; collect_disks; alert_summary
    local f

    health_factor "$cpu" "$CPU_WARNING"; f=$REPLY
    _h_add "CPU" 20 "$f" "${cpu}% busy (warning at ${CPU_WARNING}%)"

    health_factor "$MEM_PCT" "$RAM_WARNING"; f=$REPLY
    _h_add "RAM" 25 "$f" "${MEM_PCT}% used (warning at ${RAM_WARNING}%)"

    local worst=0 wm="/" i
    for i in "${!DK_PCT[@]}"; do (( DK_PCT[i] > worst )) && { worst=${DK_PCT[i]}; wm=${DK_MNT[i]}; }; done
    health_factor "$worst" "$DISK_WARNING"; f=$REPLY
    _h_add "Storage" 20 "$f" "fullest filesystem ${wm} at ${worst}% (warning at ${DISK_WARNING}%)"

    if (( SWAP_TOTAL == 0 )); then _h_add "Swap" 10 100 "no swap configured (not penalised)"
    else health_factor "$SWAP_PCT" "$SWAP_WARNING"; f=$REPLY; _h_add "Swap" 10 "$f" "${SWAP_PCT}% used (warning at ${SWAP_WARNING}%)"; fi

    if collect_failed_services; then
        local n=${#FAILED_SERVICES[@]}
        (( n == 0 )) && f=100; (( n == 1 )) && f=50; (( n >= 2 )) && f=0
        _h_add "Services" 15 "$f" "${n} failed systemd unit(s)"
    else
        _h_add "Services" 15 -1 "systemd not available - excluded from score"
    fi

    local pen=$(( ${ALERT_SEV_COUNT[CRITICAL]:-0} * 10 + ${ALERT_SEV_COUNT[HIGH]:-0} * 6 + ${ALERT_SEV_COUNT[MEDIUM]:-0} * 3 + ${ALERT_SEV_COUNT[LOW]:-0} ))
    (( pen > 10 )) && pen=10
    _h_add "Security" 10 "$(( (10 - pen) * 10 ))" "${ALERT_UNRES} unresolved alert(s) -> penalty ${pen}/10"

    local sum=0 maxsum=0
    for i in "${!H_NAME[@]}"; do
        (( H_NA[i] )) && continue
        sum=$(( sum + H_SCORE10[i] )); maxsum=$(( maxsum + H_MAX[i] * 10 ))
    done
    (( maxsum > 0 )) && HEALTH_TOTAL=$(( (sum * 100 + maxsum / 2) / maxsum )) || HEALTH_TOTAL=0
    if   (( HEALTH_TOTAL >= 90 )); then HEALTH_GRADE="Excellent"
    elif (( HEALTH_TOTAL >= 75 )); then HEALTH_GRADE="Good"
    elif (( HEALTH_TOTAL >= 55 )); then HEALTH_GRADE="Fair"
    else HEALTH_GRADE="Poor"; fi
}

health_text() {
    health_calc
    section "SYSTEM HEALTH SCORE"
    echo
    local col; if (( HEALTH_TOTAL >= 75 )); then col=$C_BGREEN; elif (( HEALTH_TOTAL >= 55 )); then col=$C_BYELLOW; else col=$C_BRED; fi
    local fill="" empty="" i f=$(( HEALTH_TOTAL * 40 / 100 ))
    for (( i = 0; i < f; i++ )); do fill+=$CH_FULL; done
    for (( i = f; i < 40; i++ )); do empty+=$CH_EMPTY; done
    printf '  %s%s%s%s%s  %s%d / 100  %s%s\n\n' "$col" "$fill" "$C_GRAY" "$empty" "$C_RESET" "$C_BOLD$col" "$HEALTH_TOTAL" "$HEALTH_GRADE" "$C_RESET"
    table_header "$(printf '  %-10s %-9s %s' COMPONENT SCORE DETAIL)"
    for i in "${!H_NAME[@]}"; do
        if (( H_NA[i] )); then
            printf '  %-10s %-9s %s%s%s\n' "${H_NAME[i]}" "n/a" "$C_GRAY" "${H_NOTE[i]}" "$C_RESET"
        else
            printf '  %-10s %2d.%d/%-4d %s\n' "${H_NAME[i]}" $(( H_SCORE10[i] / 10 )) $(( H_SCORE10[i] % 10 )) "${H_MAX[i]}" "${H_NOTE[i]}"
        fi
    done
    echo
    echo "${C_GRAY}How it is calculated: each component earns points up to its weight (CPU 20, RAM 25, Storage 20,"
    echo "Swap 10, Services 15, Security 10). Healthy usage earns full points; points fall as usage passes"
    echo "the warning threshold. Components that cannot be measured are excluded and the rest are rescaled."
    echo "This is a project-defined indicator, not a certified reliability or security rating.${C_RESET}"
}

health_report() { health_text; }
