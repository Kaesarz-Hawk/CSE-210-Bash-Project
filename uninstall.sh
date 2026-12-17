#!/usr/bin/env bash
# Removes the optional launcher and (only if you confirm) SENTINEL-X runtime data.
# The project folder itself is never deleted - remove it yourself if you wish.
echo "== SENTINEL-X uninstall =="
if [ -L "$HOME/.local/bin/sentinel-x" ]; then rm -f "$HOME/.local/bin/sentinel-x" && echo "Removed launcher ~/.local/bin/sentinel-x"; fi
for d in "${SENTINEL_CONFIG_DIR:-$HOME/.config/sentinel-x}" "${SENTINEL_DATA_DIR:-$HOME/.local/share/sentinel-x}" "${SENTINEL_CACHE_DIR:-$HOME/.cache/sentinel-x}"; do
    [ -d "$d" ] || continue
    case "$d" in */sentinel-x) ;; *) echo "Skipping unexpected path: $d"; continue ;; esac
    read -r -p "Delete runtime data folder $d ? [y/N] " a
    [[ $a =~ ^[Yy]$ ]] && rm -rf -- "$d" && echo "Deleted $d"
done
echo "Reports in ${SENTINEL_REPORT_DIR:-$HOME/sentinel-x-reports} are never deleted automatically."
