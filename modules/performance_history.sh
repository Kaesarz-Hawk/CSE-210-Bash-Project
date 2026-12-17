#!/usr/bin/env bash
# =============================================================================
# modules/performance_history.sh - view recorded CPU / RAM / disk / network
#
# Samples are written to CSV by storage/history_manager.sh (default every 10s
# while the dashboard or `--collect` is running).  This module only READS.
# =============================================================================

# awk: statistics + down-sampled series for one window.
# Output lines:  N <count> <first> <last> | STAT <name> min avg max | SERIES <name> v1 v2 ...
_PERF_AWK='
function put(name, arr, n,   b, i, lo, hi, s, c, line) {
    line = "SERIES " name
    for (b = 0; b < W; b++) {
        lo = int(b * n / W) + 1; hi = int((b + 1) * n / W); if (hi < lo) hi = lo; if (lo > n) lo = n
        s = 0; c = 0; for (i = lo; i <= hi && i <= n; i++) { s += arr[i]; c++ }
        line = line " " int((c ? s / c : 0) + 0.5)
    }
    print line
}
function stat(name, arr, n,   i, mn, mx, s) {
    mn = arr[1]; mx = arr[1]; s = 0
    for (i = 1; i <= n; i++) { s += arr[i]; if (arr[i] < mn) mn = arr[i]; if (arr[i] > mx) mx = arr[i] }
    printf "STAT %s %d %d %d\n", name, mn, s / n + 0.5, mx
}
{ n++; if (n == 1) first = $1; last = $1
  cpu[n] = $2; ram[n] = ($4 > 0) ? $3 * 100 / $4 : 0; disk[n] = $6; swap[n] = $5 }
END {
    if (n == 0) { print "N 0"; exit }
    gsub(/ /, "_", first); gsub(/ /, "_", last); print "N " n " " first "|" last
    stat("cpu", cpu, n); stat("ram", ram, n); stat("disk", disk, n)
    put("cpu", cpu, n); put("ram", ram, n); put("disk", disk, n)
}'

perf_text() {  # window_seconds label
    local win=$1 label=$2 W=$(( UI_W - 30 ))
    (( W > 60 )) && W=60; (( W < 20 )) && W=20
    section "PERFORMANCE HISTORY - $label"
    echo
    kv "Recording" "$HISTORY_ENABLED (every ${HISTORY_INTERVAL}s while the dashboard or --collect runs)"; echo "$REPLY"
    local total=0; [[ -r $SX_SYS_CSV ]] && total=$(( $(wc -l < "$SX_SYS_CSV") - 1 )); (( total < 0 )) && total=0
    kv "Stored samples" "$total (all time)"; echo "$REPLY"
    echo
    local out; out=$(hist_rows "$SX_SYS_CSV" "$win" | awk -F, -v W="$W" "$_PERF_AWK")
    local line count=0 first_last=""
    local -A mn=() av=() mx=() series=()
    while IFS= read -r line; do
        case $line in
            "N "*) set -- $line; count=$2; first_last=$3 ;;
            "STAT "*) set -- $line; mn[$2]=$3; av[$2]=$4; mx[$2]=$5 ;;
            "SERIES "*) set -- $line; local nm=$2; shift 2; sparkline 100 "$@"; series[$nm]=$REPLY ;;
        esac
    done <<< "$out"
    if (( count == 0 )); then
        echo "  No samples recorded in this time window."
        echo "  Open the Dashboard for a while, or run:  ./main.sh --collect 60   (records for 60 seconds)"
        return
    fi
    first_last=${first_last//_/ }
    kv "Samples in window" "$count   (${first_last/|/  ->  })"; echo "$REPLY"
    echo
    table_header "$(printf '  %-10s %6s %6s %6s   %s' METRIC MIN AVG MAX TREND)"
    local m lbl
    for m in cpu ram disk; do
        case $m in cpu) lbl="CPU %" ;; ram) lbl="RAM %" ;; disk) lbl="Disk %" ;; esac
        level_color "${av[$m]}" 85
        printf '  %-10s %5s%% %s%5s%%%s %5s%%   %s%s%s\n' "$lbl" "${mn[$m]}" "$REPLY" "${av[$m]}" "$C_RESET" "${mx[$m]}" "$C_CYAN" "${series[$m]}" "$C_RESET"
    done
    echo

    # network
    section "Network throughput"
    local nrows; nrows=$(hist_rows "$SX_NET_CSV" "$win")
    if [[ -z $nrows ]]; then echo "  (no network samples)"; return; fi
    local stats; stats=$(awk -F, 'NR==1{rx0=$2;tx0=$3} {n++; r+=$4; t+=$5; if($4>mr)mr=$4; if($5>mt)mt=$5; rx1=$2; tx1=$3; rs[n]=$4; ts[n]=$5}
        END{ d1=rx1-rx0; d2=tx1-tx0; if(d1<0)d1=0; if(d2<0)d2=0; printf "%d %d %d %d %d %d\n", r/n, t/n, mr, mt, d1, d2 }' <<< "$nrows")
    local ar at mr mt dr dt
    read -r ar at mr mt dr dt <<< "$stats"
    fmt_rate "$ar"; local a1=$REPLY; fmt_rate "$at"; local a2=$REPLY
    fmt_rate "$mr"; local m1=$REPLY; fmt_rate "$mt"; local m2=$REPLY
    fmt_bytes "$dr"; local d1=$REPLY; fmt_bytes "$dt"; local d2=$REPLY
    printf '  %sDownload%s  avg %-12s peak %-12s transferred %s\n' "$C_BGREEN" "$C_RESET" "$a1" "$m1" "$d1"
    printf '  %sUpload  %s  avg %-12s peak %-12s transferred %s\n' "$C_BCYAN" "$C_RESET" "$a2" "$m2" "$d2"
}

performance_history_main() {
    local -a labels=("Last 5 minutes" "Last 15 minutes" "Last hour" "Last 6 hours" "Last 24 hours" "All recorded data")
    local -a wins=(300 900 3600 21600 86400 0)
    while true; do
        local -a items=()
        local l; for l in "${labels[@]}"; do items+=("View: $l"); done
        items+=("Record one sample now")
        SUBMENU_ITEMS=("${items[@]}")
        submenu "Performance History" "Charts use the history CSV in $SX_HISTORY_DIR"
        (( MENU_CHOICE < 0 )) && return
        if (( MENU_CHOICE < 6 )); then
            view_function "History ${CH_ARROW} ${labels[MENU_CHOICE]}" perf_text "${wins[MENU_CHOICE]}" "${labels[MENU_CHOICE]}"
        else
            collect_cpu; collect_mem; collect_disks; collect_net; sleep 0.3; collect_cpu; collect_net
            hist_record force && ui_info "One sample recorded."
        fi
    done
}

perf_report() { perf_text 3600 "last hour"; }
