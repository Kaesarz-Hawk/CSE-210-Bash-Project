#!/usr/bin/env bash
# =============================================================================
# storage/baseline_manager.sh - "what does normal look like on this machine?"
#
# A baseline is an OBSERVATION SNAPSHOT (listening ports, command names that
# were running, external hosts already contacted).  It is not proof that the
# machine is clean - it is only the reference later scans are compared with.
#
# File format (TSV, version 1):
#   VERSION 1 / CREATED <ts> / HOST <name> / L proto port process / P name / R ip
# =============================================================================

declare -gA BL_PORTS=() BL_PROCS=() BL_REMOTES=()
BL_VALID=0 BL_CREATED="" BL_COUNT_L=0 BL_COUNT_P=0 BL_COUNT_R=0

baseline_exists() { [[ -s $SX_BASELINE_FILE ]]; }

# Create (or replace) the baseline from current observations.  The previous
# baseline is backed up first.  Callers must have run collect_procs and
# collect_sockets just before.
baseline_create() {
    local ts proto lport lip pid comm i ip tmp
    local -A seenL=() seenP=() seenR=()
    ts_human; ts=$REPLY
    if baseline_exists; then
        cp -p "$SX_BASELINE_FILE" "$SX_BASELINE_FILE.bak.$(printf '%(%Y%m%d-%H%M%S)T' -1)" 2>/dev/null
    fi
    tmp=$(mktemp "$SX_BASELINE_DIR/.bl.XXXXXX") || return 1
    {
        printf 'VERSION\t1\n'
        printf 'CREATED\t%s\n' "$ts"
        printf 'HOST\t%s\n' "$HOST_NAME"
        while IFS=$'\t' read -r proto lport lip pid comm; do
            [[ -n $proto ]] || continue
            [[ -n ${seenL[$proto/$lport]:-} ]] && continue
            seenL[$proto/$lport]=1
            printf 'L\t%s\t%s\t%s\n' "$proto" "$lport" "$comm"
        done < <(sock_listeners)
        for i in "${!P_COMM[@]}"; do
            [[ ${P_CMD[i]} == \[* ]] && continue            # skip kernel threads
            comm=${P_COMM[i]// /_}
            [[ -n ${seenP[$comm]:-} ]] && continue
            seenP[$comm]=1
            printf 'P\t%s\n' "$comm"
        done
        if [[ -r $SX_SOCK_FILE ]]; then
            while IFS= read -r ip; do
                [[ -n ${seenR[$ip]:-} ]] && continue
                seenR[$ip]=1
                printf 'R\t%s\n' "$ip"
            done < <(awk -F'\t' '$11=="external" {print $4}' "$SX_SOCK_FILE" | sort -u)
        fi
    } > "$tmp" && chmod 600 "$tmp" && mv -f "$tmp" "$SX_BASELINE_FILE" || { rm -f "$tmp"; return 1; }
    log_info "baseline created ($SX_BASELINE_FILE)"
    baseline_load
}

# Load and validate the baseline into associative arrays.
baseline_load() {
    BL_PORTS=() BL_PROCS=() BL_REMOTES=()
    BL_VALID=0 BL_CREATED="" BL_COUNT_L=0 BL_COUNT_P=0 BL_COUNT_R=0
    baseline_exists || return 1
    local tag a b c version=""
    while IFS=$'\t' read -r tag a b c; do
        case $tag in
            VERSION) version=$a ;;
            CREATED) BL_CREATED=$a ;;
            L) BL_PORTS[$a/$b]=${c:--}; (( BL_COUNT_L++ )) ;;
            P) BL_PROCS[$a]=1; (( BL_COUNT_P++ )) ;;
            R) BL_REMOTES[$a]=1; (( BL_COUNT_R++ )) ;;
        esac
    done < "$SX_BASELINE_FILE"
    if [[ $version != 1 || -z $BL_CREATED ]]; then
        log_error "baseline file is invalid or from an unknown version"
        BL_PORTS=() BL_PROCS=() BL_REMOTES=()
        return 1
    fi
    BL_VALID=1
    return 0
}
