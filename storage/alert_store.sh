#!/usr/bin/env bash
# =============================================================================
# storage/alert_store.sh - alert records, deduplication, allowlist
#
# Two files are kept (see docs/DATA_AND_STORAGE.md):
#   alerts/alerts.jsonl      append-only JSON Lines event log (audit trail)
#   state/alert-state.tsv    one mutable row per unique alert (current state)
#
# TSV row (13 TAB-separated, never-empty fields):
#   id fingerprint rule severity category description evidence recommendation
#   status first_seen last_seen count active
#
# Alerts are de-duplicated by fingerprint = rule id + stable evidence key.
# A repeated detection only bumps last_seen/count - it never creates a flood
# of new alerts.  When the condition disappears the alert stays and becomes
# inactive; Sentinel-X never claims the underlying issue was "resolved".
# =============================================================================

ALERT_ROWS=()
declare -gA SEEN_FP=()
ALERT_LAST=""         # result of the last alert_raise: new|updated|reopened|allowlisted

# --- id counter --------------------------------------------------------------
alert_next_id() {
    local n=0
    [[ -r $SX_ALERT_COUNTER ]] && read -r n < "$SX_ALERT_COUNTER"
    is_uint "$n" || n=0
    (( n++ ))
    printf '%d\n' "$n" | atomic_write "$SX_ALERT_COUNTER"
    printf -v REPLY 'SX-%06d' "$n"
}

# --- load / save -------------------------------------------------------------
alert_load() {
    ALERT_ROWS=()
    [[ -r $SX_ALERT_STATE ]] && mapfile -t ALERT_ROWS < "$SX_ALERT_STATE"
    return 0
}

alert_save() {
    if (( ${#ALERT_ROWS[@]} == 0 )); then : | atomic_write "$SX_ALERT_STATE"
    else printf '%s\n' "${ALERT_ROWS[@]}" | atomic_write "$SX_ALERT_STATE"; fi
}

# Parse one stored row into A_* variables.
alert_parse() {
    IFS=$'\t' read -r A_ID A_FP A_RULE A_SEV A_CAT A_DESC A_EVID A_RECO A_STATUS A_FIRST A_LAST A_COUNT A_ACTIVE <<< "$1"
}

alert_build_row() {
    printf -v REPLY '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s' \
        "$A_ID" "$A_FP" "$A_RULE" "$A_SEV" "$A_CAT" "$A_DESC" "$A_EVID" "$A_RECO" \
        "$A_STATUS" "$A_FIRST" "$A_LAST" "$A_COUNT" "$A_ACTIVE"
}

# --- allowlist ---------------------------------------------------------------
alert_is_allowlisted() {  # fingerprint
    [[ -r $SX_ALLOWLIST ]] || return 1
    FP="$1" awk -F'\t' '$1==ENVIRON["FP"]{f=1} END{exit !f}' "$SX_ALLOWLIST"
}

alert_allowlist_add() {  # fingerprint [note]
    local fp=$1 note=${2:-user-approved}
    alert_is_allowlisted "$fp" && return 0
    sanitize_field "$fp"; fp=$REPLY; sanitize_field "$note"; note=$REPLY
    ts_human
    printf '%s\t%s\t%s\n' "$fp" "$REPLY" "$note" >> "$SX_ALLOWLIST"
    chmod 600 "$SX_ALLOWLIST" 2>/dev/null
    log_info "allowlisted $fp"
}

alert_allowlist_remove() {  # fingerprint
    [[ -r $SX_ALLOWLIST ]] || return 0
    FP="$1" awk -F'\t' '$1!=ENVIRON["FP"]' "$SX_ALLOWLIST" | atomic_write "$SX_ALLOWLIST"
}

# --- evidence "k=v|k=v" -> JSON object ---------------------------------------
evidence_json() {
    local ev=$1 pair k v out="" first=1
    local -a pairs
    IFS='|' read -ra pairs <<< "$ev"
    for pair in "${pairs[@]}"; do
        [[ $pair == *=* ]] || continue
        k=${pair%%=*}; v=${pair#*=}
        json_escape "$k"; k=$REPLY; json_escape "$v"; v=$REPLY
        (( first )) || out+=", "
        out+="\"$k\": \"$v\""; first=0
    done
    REPLY="{${out}}"
}

# Append one JSON Lines event describing an alert.
alert_log_event() {  # event-name   (uses A_* variables)
    local ev=$1 e_ev e_rule e_sev e_cat e_desc e_reco e_id e_status e_json ts
    ts_iso; ts=$REPLY
    json_escape "$A_ID"; e_id=$REPLY;     json_escape "$A_RULE"; e_rule=$REPLY
    json_escape "$A_SEV"; e_sev=$REPLY;   json_escape "$A_CAT"; e_cat=$REPLY
    json_escape "$A_DESC"; e_desc=$REPLY; json_escape "$A_RECO"; e_reco=$REPLY
    json_escape "$A_STATUS"; e_status=$REPLY; json_escape "$ev"; e_ev=$REPLY
    evidence_json "$A_EVID"; e_json=$REPLY
    printf '{"alert_id": "%s", "event": "%s", "rule_id": "%s", "timestamp": "%s", "severity": "%s", "category": "%s", "description": "%s", "evidence": %s, "recommendation": "%s", "status": "%s"}\n' \
        "$e_id" "$e_ev" "$e_rule" "$ts" "$e_sev" "$e_cat" "$e_desc" "$e_json" "$e_reco" "$e_status" >> "$SX_ALERT_JSONL" 2>/dev/null
    [[ -e $SX_ALERT_JSONL ]] && chmod 600 "$SX_ALERT_JSONL" 2>/dev/null
    return 0
}

# --- raise (create or refresh) ----------------------------------------------
# alert_raise RULE SEVERITY CATEGORY DESCRIPTION KEY EVIDENCE RECOMMENDATION
#   KEY      = stable identifier of the condition (used for the fingerprint)
#   EVIDENCE = "name=value|name=value" pairs
alert_raise() {
    local rule=$1 sev=$2 cat=$3 desc=$4 key=$5 evid=$6 reco=$7 fp now i found=-1 f2
    sanitize_field "${rule}:${key}"; fp=$REPLY
    sanitize_field "$desc"; desc=$REPLY
    sanitize_field "$evid"; evid=$REPLY
    sanitize_field "$reco"; reco=$REPLY
    SEEN_FP[$fp]=1
    ALERT_LAST=""
    if alert_is_allowlisted "$fp"; then ALERT_LAST=allowlisted; return 0; fi

    ts_human; now=$REPLY
    store_lock
    alert_load
    for i in "${!ALERT_ROWS[@]}"; do
        IFS=$'\t' read -r _ f2 _ <<< "${ALERT_ROWS[i]}"
        [[ $f2 == "$fp" ]] && { found=$i; break; }
    done
    if (( found >= 0 )); then
        alert_parse "${ALERT_ROWS[found]}"
        A_COUNT=$(( A_COUNT + 1 )); A_LAST=$now; A_ACTIVE=1
        A_SEV=$sev; A_EVID=$evid; A_DESC=$desc; A_RECO=$reco
        ALERT_LAST=updated
        if [[ $A_STATUS == RESOLVED ]]; then A_STATUS=NEW; ALERT_LAST=reopened; alert_log_event reopened; fi
        alert_build_row; ALERT_ROWS[found]=$REPLY
    else
        alert_next_id; A_ID=$REPLY
        A_FP=$fp A_RULE=$rule A_SEV=$sev A_CAT=$cat A_DESC=$desc A_EVID=$evid A_RECO=$reco
        A_STATUS=NEW A_FIRST=$now A_LAST=$now A_COUNT=1 A_ACTIVE=1
        alert_build_row; ALERT_ROWS+=("$REPLY")
        ALERT_LAST=new
        alert_log_event created
        push_event "$sev $rule: $desc"
    fi
    alert_save
    store_unlock
}

# After a scan: alerts whose condition was NOT seen become inactive.
#   $@ = rule ids that were actually evaluated in this scan
alert_sync_active() {
    local rules=" $* " i changed=0
    store_lock
    alert_load
    for i in "${!ALERT_ROWS[@]}"; do
        alert_parse "${ALERT_ROWS[i]}"
        [[ $rules == *" $A_RULE "* ]] || continue
        if [[ $A_ACTIVE == 1 && -z ${SEEN_FP[$A_FP]:-} ]]; then
            A_ACTIVE=0; alert_build_row; ALERT_ROWS[i]=$REPLY; changed=1
        fi
    done
    (( changed )) && alert_save
    store_unlock
    SEEN_FP=()
}

# Change status (NEW / ACK / RESOLVED) of one alert by id.  Returns 1 if not found.
alert_set_status() {  # id status
    local id=$1 st=$2 i rc=1
    [[ $id =~ ^SX-[0-9]{6}$ ]] || return 1
    [[ $st == NEW || $st == ACK || $st == RESOLVED ]] || return 1
    store_lock
    alert_load
    for i in "${!ALERT_ROWS[@]}"; do
        alert_parse "${ALERT_ROWS[i]}"
        if [[ $A_ID == "$id" ]]; then
            A_STATUS=$st; alert_build_row; ALERT_ROWS[i]=$REPLY
            alert_log_event "status_$st"; rc=0; break
        fi
    done
    (( rc == 0 )) && alert_save
    store_unlock
    return $rc
}

# Counts used by the dashboard and health score.
ALERT_UNRES=0 ALERT_LATEST=""
declare -gA ALERT_SEV_COUNT=()
alert_summary() {
    local i latest_ts=""
    ALERT_UNRES=0 ALERT_LATEST=""
    ALERT_SEV_COUNT=([CRITICAL]=0 [HIGH]=0 [MEDIUM]=0 [LOW]=0 [INFO]=0)
    alert_load
    for i in "${!ALERT_ROWS[@]}"; do
        alert_parse "${ALERT_ROWS[i]}"
        [[ $A_STATUS == RESOLVED ]] && continue
        (( ALERT_UNRES++ ))
        ALERT_SEV_COUNT[$A_SEV]=$(( ${ALERT_SEV_COUNT[$A_SEV]:-0} + 1 ))
        if [[ $A_LAST > $latest_ts ]]; then latest_ts=$A_LAST; ALERT_LATEST="$A_SEV $A_RULE: $A_DESC"; fi
    done
}

# Delete resolved alerts older than N days (called only after confirmation).
alert_purge_resolved() {  # days
    local cutoff i kept=() removed=0
    printf -v cutoff '%(%Y-%m-%d %H:%M:%S)T' $(( $(printf '%(%s)T' -1) - $1 * 86400 ))
    store_lock
    alert_load
    for i in "${!ALERT_ROWS[@]}"; do
        alert_parse "${ALERT_ROWS[i]}"
        if [[ $A_STATUS == RESOLVED && $A_LAST < $cutoff ]]; then (( removed++ )); else kept+=("${ALERT_ROWS[i]}"); fi
    done
    ALERT_ROWS=("${kept[@]}")
    alert_save
    store_unlock
    REPLY=$removed
}
