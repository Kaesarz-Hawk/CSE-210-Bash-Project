#!/usr/bin/env bash
# =============================================================================
# Safe demonstration helpers for the viva (nothing malicious, local only).
#   tests/demo.sh listener [port]   open a temporary LOCAL listener  (default 8088)
#   tests/demo.sh watch              open a listener on watch-listed port 4444
#   tests/demo.sh cpu [seconds]      burn one CPU core for N seconds (default 40)
# Press Ctrl+C to stop; everything is cleaned up automatically.
# =============================================================================
mode=${1:-help}
case $mode in
  listener|watch)
    port=${2:-8088}; [[ $mode == watch ]] && port=4444
    [[ $port =~ ^[0-9]+$ && $port -ge 1024 && $port -le 65535 ]] || { echo "Port must be 1024-65535"; exit 1; }
    command -v python3 >/dev/null || { echo "python3 needed for the demo listener (sudo apt install python3)"; exit 1; }
    echo "Listening on 127.0.0.1:$port ... now run a scan in SENTINEL-X (Security Center > Run scan)."
    echo "Press Ctrl+C to stop."
    exec python3 -m http.server "$port" --bind 127.0.0.1 >/dev/null 2>&1 ;;
  cpu)
    secs=${2:-40}; [[ $secs =~ ^[0-9]+$ && $secs -ge 1 && $secs -le 600 ]] || { echo "Seconds must be 1-600"; exit 1; }
    echo "Burning one CPU core for ${secs}s (stops automatically). Run a scan meanwhile."
    timeout "$secs" yes > /dev/null; echo "Stopped." ;;
  *) sed -n '2,9p' "$0" ;;
esac
