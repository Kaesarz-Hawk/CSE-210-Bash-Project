#!/usr/bin/env bash
# =============================================================================
# modules/report_generator.sh - TXT, CSV and HTML reports
#
# TXT : the same text views used on screen, rendered without colour
# CSV : one tidy dataset per report type (header row, RFC-4180 quoting)
# HTML: self-contained, styled page (open it in any browser)
# Reports are never deleted automatically.
# =============================================================================

REPORT_TYPES=(full hardware process network security performance health disk logs)
REPORT_PATH=""

is_report_type()   { local t; for t in "${REPORT_TYPES[@]}"; do [[ $t == "$1" ]] && return 0; done; return 1; }
is_report_format() { [[ $1 == txt || $1 == csv || $1 == html ]]; }

report_header_text() {  # type
    local ts; ts_iso; ts=$REPLY
    echo "SENTINEL-X REPORT - $1"
    echo "========================================================================"
    echo "Generated : $ts"
    echo "Host      : $HOST_NAME ($OS_PRETTY, kernel $KERNEL_REL)"
    echo "Scope     : $SCOPE_LABEL"
    echo "User      : $CURRENT_USER$( (( UID_IS_ROOT )) && echo " (root)" || echo " (not root: some process/log data may be hidden)")"
    echo "Note      : Rule-based observations for human review. Not an antivirus verdict."
    echo "            Items shown as 'unavailable' could not be read here (missing tool or permission)."
    echo "========================================================================"
    echo
}

report_txt_body() {  # type
    local t=$1
    report_header_text "$t"
    case $t in
        hardware)    hw_text ;;
        process)     proc_report ;;
        network)     net_report ;;
        security)    sec_report ;;
        performance) perf_text 86400 "last 24 hours" ;;
        health)      health_text ;;
        disk)        disk_text ;;
        logs)        log_summary_text ;;
        full)
            hw_text; echo; echo; proc_report; echo; echo; net_report; echo; echo
            sec_report; echo; echo; disk_text; echo; echo; perf_text 86400 "last 24 hours"; echo; echo
            health_text; echo; echo; log_summary_text ;;
    esac
}

sec_report() { sec_overview_text; echo; section "RULES"; sec_rules_text; }

# ---- CSV ---------------------------------------------------------------------
_csv_row() {  # fields... -> one CSV line
    local f out="" first=1
    for f in "$@"; do csv_escape "$f"; (( first )) || out+=","; out+=$REPLY; first=0; done
    printf '%s\n' "$out"
}

report_csv_body() {  # type (single dataset)
    local i
    case $1 in
        process)
            collect_load; collect_mem; collect_procs; sleep 0.4; collect_procs
            _csv_row pid ppid user state cpu_percent mem_percent rss_kb elapsed_s command
            for i in "${!P_PID[@]}"; do
                _csv_row "${P_PID[i]}" "${P_PPID[i]}" "${P_USER[i]}" "${P_STATE[i]}" \
                    "$(( P_CPU[i] / 10 )).$(( P_CPU[i] % 10 ))" "$(( P_MEM[i] / 10 )).$(( P_MEM[i] % 10 ))" \
                    "${P_RSS[i]}" "${P_ETIME[i]}" "${P_CMD[i]}"
            done ;;
        network)
            collect_sockets
            _csv_row protocol local_ip local_port remote_ip remote_port state uid inode pid process remote_scope
            local -a f
            while IFS=$'\t' read -ra f; do _csv_row "${f[@]}"; done < "$SX_SOCK_FILE" ;;
        security)
            _csv_row alert_id rule severity category status active first_seen last_seen count description evidence recommendation
            alert_load
            for i in "${!ALERT_ROWS[@]}"; do
                alert_parse "${ALERT_ROWS[i]}"
                _csv_row "$A_ID" "$A_RULE" "$A_SEV" "$A_CAT" "$A_STATUS" "$A_ACTIVE" "$A_FIRST" "$A_LAST" "$A_COUNT" "$A_DESC" "$A_EVID" "$A_RECO"
            done ;;
        performance)
            if [[ -r $SX_SYS_CSV ]]; then cat "$SX_SYS_CSV"; else echo "$SYS_CSV_HEADER"; fi ;;
        health)
            health_calc
            _csv_row component max_points score_points note
            for i in "${!H_NAME[@]}"; do
                if (( H_NA[i] )); then _csv_row "${H_NAME[i]}" "${H_MAX[i]}" "n/a" "${H_NOTE[i]}"
                else _csv_row "${H_NAME[i]}" "${H_MAX[i]}" "$(( H_SCORE10[i] / 10 )).$(( H_SCORE10[i] % 10 ))" "${H_NOTE[i]}"; fi
            done
            _csv_row TOTAL 100 "$HEALTH_TOTAL" "$HEALTH_GRADE" ;;
        disk)
            collect_disks
            _csv_row filesystem type size_kb used_kb avail_kb use_percent mount
            for i in "${!DK_DEV[@]}"; do _csv_row "${DK_DEV[i]}" "${DK_TYPE[i]}" "${DK_SIZE[i]}" "${DK_USED[i]}" "${DK_AVAIL[i]}" "${DK_PCT[i]}" "${DK_MNT[i]}"; done ;;
        hardware)
            collect_identity; collect_mem; collect_load
            _csv_row item value
            _csv_row hostname "$HOST_NAME"; _csv_row distribution "$OS_PRETTY"; _csv_row kernel "$KERNEL_REL"
            _csv_row architecture "$ARCH"; _csv_row environment "$ENV_KIND"; _csv_row logical_cpus "$(grep -c '^processor' /proc/cpuinfo)"
            _csv_row ram_total_kb "$MEM_TOTAL"; _csv_row swap_total_kb "$SWAP_TOTAL"; _csv_row uptime_seconds "$UP_SEC" ;;
        logs)
            log_detect_sources
            _csv_row source errors warnings lines
            local s key data e w l
            for s in "${LOG_SOURCES[@]}"; do
                key=${s%%|*}; data=$(log_fetch "$key" 3000); l=0; e=0; w=0
                if [[ -n $data ]]; then l=$(wc -l <<< "$data"); e=$(grep -ciE "$LOG_ERR_RE" <<< "$data"); w=$(grep -ciE "$LOG_WARN_RE" <<< "$data"); fi
                _csv_row "${s#*|}" "$e" "$w" "$l"
            done ;;
    esac
}

# ---- HTML --------------------------------------------------------------------
_h() { html_escape "$1"; printf '%s' "$REPLY"; }

report_html_body() {
    collect_identity; collect_load; collect_mem; collect_disks; collect_net; primary_iface; default_gateway
    collect_cpu; collect_procs; sleep 0.5; collect_cpu; collect_procs; collect_net
    collect_sockets; baseline_load; health_calc; alert_summary
    local ts; ts_iso; ts=$REPLY
    local hcol=var\(--ok\); (( HEALTH_TOTAL < 75 )) && hcol="var(--warn)"; (( HEALTH_TOTAL < 55 )) && hcol="var(--bad)"
    cat <<HTML
<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>SENTINEL-X report - $(_h "$HOST_NAME")</title>
<style>
:root{--bg:#0d1117;--card:#161b22;--line:#30363d;--fg:#e6edf3;--mut:#8b949e;--acc:#39c5cf;--ok:#3fb950;--warn:#d29922;--bad:#f85149}
@media (prefers-color-scheme: light){:root{--bg:#f6f8fa;--card:#fff;--line:#d0d7de;--fg:#1f2328;--mut:#656d76;--acc:#0969da;--ok:#1a7f37;--warn:#9a6700;--bad:#cf222e}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.5 system-ui,Segoe UI,Roboto,sans-serif}
.wrap{max-width:1100px;margin:0 auto;padding:24px 16px 48px}
header h1{margin:0;font-size:26px;letter-spacing:.08em}header h1 span{color:var(--acc)}
header p{margin:4px 0 0;color:var(--mut)}
.grid{display:grid;gap:14px;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));margin:20px 0}
.card{background:var(--card);border:1px solid var(--line);border-radius:10px;padding:16px}
.card h2{margin:0 0 10px;font-size:12px;text-transform:uppercase;letter-spacing:.1em;color:var(--mut)}
.big{font-size:30px;font-weight:700}.sub{color:var(--mut);font-size:12px}
.bar{height:8px;background:var(--line);border-radius:6px;overflow:hidden;margin-top:8px}.bar i{display:block;height:100%}
section{margin-top:26px}section h2{font-size:16px;margin:0 0 10px;border-bottom:1px solid var(--line);padding-bottom:6px}
table{width:100%;border-collapse:collapse;background:var(--card);border:1px solid var(--line);border-radius:10px;overflow:hidden;font-size:13px}
th,td{text-align:left;padding:7px 10px;border-bottom:1px solid var(--line);vertical-align:top}th{color:var(--mut);font-weight:600;font-size:12px;text-transform:uppercase}
tr:last-child td{border-bottom:0}.scroll{overflow-x:auto}
.b{display:inline-block;padding:1px 8px;border-radius:10px;font-size:11px;font-weight:700;color:#fff}
.CRITICAL{background:#a40e26}.HIGH{background:var(--bad)}.MEDIUM{background:var(--warn)}.LOW{background:#2f81f7}.INFO{background:var(--mut)}
code{font-family:ui-monospace,Consolas,monospace;font-size:12px}.note{color:var(--mut);font-size:12px;margin-top:8px}
</style></head><body><div class="wrap">
<header><h1>SENTINEL<span>-X</span></h1>
<p>Linux System Intelligence &amp; Security Monitor &mdash; report generated $(_h "$ts")</p>
<p>$(_h "$HOST_NAME") &middot; $(_h "$OS_PRETTY") &middot; kernel $(_h "$KERNEL_REL") &middot; $(_h "$SCOPE_LABEL")</p></header>
<div class="grid">
<div class="card"><h2>Health score</h2><div class="big" style="color:$hcol">$HEALTH_TOTAL<span class="sub"> / 100 &middot; $HEALTH_GRADE</span></div><div class="bar"><i style="width:${HEALTH_TOTAL}%;background:$hcol"></i></div></div>
HTML
    local lbl pct col detail
    local -a G_L=(CPU RAM Disk Swap) G_P=("$CPU_PCT" "$MEM_PCT" "$DISK_PCT" "$SWAP_PCT") G_W=("$CPU_WARNING" "$RAM_WARNING" "$DISK_WARNING" "$SWAP_WARNING")
    fmt_kb "$MEM_USED"; local mu=$REPLY; fmt_kb "$MEM_TOTAL"; local mt=$REPLY
    local -a G_D=("$CPU_COUNT logical CPUs, load $LOAD1" "$mu of $mt" "mounted on $DISK_MNT" "$SWAP_PCT% of swap")
    local i
    for i in 0 1 2 3; do
        pct=${G_P[i]}; col="var(--ok)"; (( pct >= G_W[i] * 70 / 100 )) && col="var(--warn)"; (( pct >= G_W[i] )) && col="var(--bad)"
        printf '<div class="card"><h2>%s</h2><div class="big" style="color:%s">%s%%</div><div class="sub">%s</div><div class="bar"><i style="width:%s%%;background:%s"></i></div></div>\n' "${G_L[i]}" "$col" "$pct" "$(_h "${G_D[i]}")" "$pct" "$col"
    done
    echo '</div>'

    echo '<section><h2>Health score breakdown</h2><div class="scroll"><table><tr><th>Component</th><th>Score</th><th>Detail</th></tr>'
    for i in "${!H_NAME[@]}"; do
        if (( H_NA[i] )); then printf '<tr><td>%s</td><td>n/a</td><td>%s</td></tr>\n' "${H_NAME[i]}" "$(_h "${H_NOTE[i]}")"
        else printf '<tr><td>%s</td><td>%s.%s / %s</td><td>%s</td></tr>\n' "${H_NAME[i]}" "$(( H_SCORE10[i] / 10 ))" "$(( H_SCORE10[i] % 10 ))" "${H_MAX[i]}" "$(_h "${H_NOTE[i]}")"; fi
    done
    echo '</table></div><p class="note">Project-defined indicator, not a certified rating.</p></section>'

    echo "<section><h2>Security alerts &mdash; ${ALERT_UNRES} unresolved</h2><div class=\"scroll\"><table><tr><th>ID</th><th>Severity</th><th>Rule</th><th>Description</th><th>Evidence</th><th>Status</th><th>Last seen</th></tr>"
    alert_load
    local n=0
    for i in "${!ALERT_ROWS[@]}"; do
        alert_parse "${ALERT_ROWS[i]}"; [[ $A_STATUS == RESOLVED ]] && continue
        printf '<tr><td>%s</td><td><span class="b %s">%s</span></td><td>%s</td><td>%s</td><td><code>%s</code></td><td>%s</td><td>%s</td></tr>\n' \
            "$A_ID" "$A_SEV" "$A_SEV" "$A_RULE" "$(_h "$A_DESC")" "$(_h "${A_EVID//|/ | }")" "$A_STATUS" "$A_LAST"
        (( n++ ))
    done
    (( n == 0 )) && echo '<tr><td colspan="7">No unresolved alerts.</td></tr>'
    echo '</table></div><p class="note">Alerts are prompts to investigate; an unfamiliar port or IP is not proof of malicious activity.</p></section>'

    echo '<section><h2>Listening ports</h2><div class="scroll"><table><tr><th>Proto</th><th>Port</th><th>Address</th><th>PID</th><th>Process</th><th>Flags</th></tr>'
    local proto lport lip pid comm
    while IFS=$'\t' read -r proto lport lip pid comm; do
        [[ -n $proto ]] || continue
        sec_port_flags "$proto" "$lport" "$lip"
        printf '<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>\n' "$proto" "$lport" "$(_h "$lip")" "$pid" "$(_h "$comm")" "$REPLY"
    done < <(sock_listeners)
    echo '</table></div></section>'

    echo '<section><h2>Remote hosts</h2><div class="scroll"><table><tr><th>Remote IP</th><th>Connections</th><th>Scope</th><th>Process</th><th>Ports</th></tr>'
    local ip cnt ports proc scope
    while IFS=$'\t' read -r ip cnt ports proc scope; do
        printf '<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td>%s</td></tr>\n' "$(_h "$ip")" "$cnt" "$scope" "$(_h "$proc")" "$(_h "${ports:0:60}")"
    done < <(net_group_remotes)
    echo '</table></div></section>'

    echo '<section><h2>Top processes by CPU</h2><div class="scroll"><table><tr><th>PID</th><th>User</th><th>CPU %</th><th>Mem %</th><th>RSS</th><th>Command</th></tr>'
    local -a keyed=()
    for i in "${!P_PID[@]}"; do keyed+=("${P_CPU[i]}"$'\t'"$i"); done
    while IFS=$'\t' read -r _ i; do
        fmt_kb "${P_RSS[i]}"
        printf '<tr><td>%s</td><td>%s</td><td>%s.%s</td><td>%s.%s</td><td>%s</td><td><code>%s</code></td></tr>\n' "${P_PID[i]}" "$(_h "${P_USER[i]}")" "$(( P_CPU[i] / 10 ))" "$(( P_CPU[i] % 10 ))" "$(( P_MEM[i] / 10 ))" "$(( P_MEM[i] % 10 ))" "$REPLY" "$(_h "${P_CMD[i]:0:90}")"
    done < <(printf '%s\n' "${keyed[@]}" | sort -t$'\t' -k1,1nr | head -10)
    echo '</table></div></section>'

    echo '<section><h2>Filesystems</h2><div class="scroll"><table><tr><th>Filesystem</th><th>Type</th><th>Size</th><th>Used</th><th>Use</th><th>Mount</th></tr>'
    for i in "${!DK_DEV[@]}"; do
        fmt_kb "${DK_SIZE[i]}"; local sz=$REPLY; fmt_kb "${DK_USED[i]}"
        col="var(--ok)"; (( DK_PCT[i] >= DISK_WARNING )) && col="var(--bad)"
        printf '<tr><td>%s</td><td>%s</td><td>%s</td><td>%s</td><td><b style="color:%s">%s%%</b></td><td>%s</td></tr>\n' "$(_h "${DK_DEV[i]}")" "${DK_TYPE[i]}" "$sz" "$REPLY" "$col" "${DK_PCT[i]}" "$(_h "${DK_MNT[i]}")"
    done
    echo '</table></div></section>'
    echo '<p class="note">Generated by SENTINEL-X, a Bash monitoring toolkit. Read-only observation; see docs for limitations (WSL/virtualised environments show the Linux guest only).</p></div></body></html>'
}

# ---- driver ------------------------------------------------------------------
report_generate() {  # type format
    local type=$1 fmt=$2 ts out
    is_report_type "$type"  || { REPORT_ERROR="unknown report type '$type' (use: ${REPORT_TYPES[*]})"; return 1; }
    is_report_format "$fmt" || { REPORT_ERROR="unknown format '$fmt' (use: txt, csv, html)"; return 1; }
    mkdir -p "$SX_REPORT_DIR" 2>/dev/null && chmod 700 "$SX_REPORT_DIR" 2>/dev/null
    if [[ ! -d $SX_REPORT_DIR || ! -w $SX_REPORT_DIR ]]; then REPORT_ERROR="report directory $SX_REPORT_DIR is not writable"; return 1; fi
    ts_file; ts=$REPLY
    case $fmt in
        txt)  out=$SX_REPORT_DIR/sentinel-$type-$ts.txt
              with_plain report_txt_body "$type" > "$out" 2>/dev/null ;;
        html) out=$SX_REPORT_DIR/sentinel-report-$ts.html
              report_html_body > "$out" 2>/dev/null ;;
        csv)  if [[ $type == full ]]; then
                  out=$SX_REPORT_DIR/sentinel-full-$ts-csv
                  mkdir -p "$out" || { REPORT_ERROR="cannot create $out"; return 1; }
                  local t; for t in hardware process network security performance health disk logs; do report_csv_body "$t" > "$out/$t.csv" 2>/dev/null; done
              else
                  out=$SX_REPORT_DIR/sentinel-$type-$ts.csv
                  report_csv_body "$type" > "$out" 2>/dev/null
              fi ;;
    esac
    if [[ ! -s $out && ! -d $out ]]; then REPORT_ERROR="report came out empty"; rm -f "$out"; return 1; fi
    [[ -f $out ]] && chmod 600 "$out"
    REPORT_PATH=$out
    log_info "report written: $out"
}

report_open_windows() {  # path - WSL helper
    (( IS_WSL )) || return 1
    have wslpath && have explorer.exe || return 1
    local w; w=$(wslpath -w "$1" 2>/dev/null) || return 1
    explorer.exe "$w" >/dev/null 2>&1 &
    return 0
}

report_generator_main() {
    local -a items=(
        "Full report - HTML (styled, open in browser)"
        "Full report - TXT"
        "Full report - CSV (folder of datasets)"
        "Hardware report (TXT)"
        "Process report (TXT)"
        "Network report (TXT)"
        "Security report (TXT)"
        "Performance report (TXT)"
        "Health report (TXT)"
        "Single dataset as CSV..."
    )
    local type fmt
    while true; do
        SUBMENU_ITEMS=("${items[@]}")
        submenu "Report Generator" "Saved to: $SX_REPORT_DIR   (reports are never deleted automatically)"
        (( MENU_CHOICE < 0 )) && return
        case $MENU_CHOICE in
            0) type=full fmt=html ;;  1) type=full fmt=txt ;;  2) type=full fmt=csv ;;
            3) type=hardware fmt=txt ;; 4) type=process fmt=txt ;; 5) type=network fmt=txt ;;
            6) type=security fmt=txt ;; 7) type=performance fmt=txt ;; 8) type=health fmt=txt ;;
            9) ui_input "Dataset for CSV export:" "hardware, process, network, security, performance, health, disk, logs"
               type=$REPLY fmt=csv
               is_report_type "$type" && [[ $type != full ]] || { ui_error "Unknown dataset '$type'."; continue; } ;;
        esac
        ui_message_nowait "Generating" "Building $type report ($fmt)... this can take a few seconds."
        if report_generate "$type" "$fmt"; then
            local extra=""
            if [[ $fmt == html ]] && (( IS_WSL )); then
                if ui_confirm "Report saved:
$REPORT_PATH

Open it now in your Windows browser?"; then report_open_windows "$REPORT_PATH" || ui_error "Could not launch the Windows browser (explorer.exe/wslpath missing)."; fi
            else
                ui_info "Report saved:
$REPORT_PATH"
            fi
        else
            ui_error "Report failed: $REPORT_ERROR"
        fi
    done
}
