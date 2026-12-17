#!/usr/bin/env bash
# =============================================================================
# SENTINEL-X installer (no root needed).
#   * makes every script executable and fixes Windows (CRLF) line endings
#   * checks required / optional tools
#   * creates the runtime folders
#   * optionally adds a `sentinel-x` command in ~/.local/bin
# =============================================================================
cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" || exit 1
ROOT=$(pwd -P)

echo "== SENTINEL-X installer =="
if [ "${BASH_VERSINFO[0]}" -lt 4 ]; then echo "ERROR: Bash 4+ required (found $BASH_VERSION)"; exit 1; fi
echo "Bash $BASH_VERSION - OK"

# 1. Windows line endings break Bash scripts ("bad interpreter: ^M").  Fix them.
fixed=0
while IFS= read -r f; do
    if grep -q $'\r' "$f" 2>/dev/null; then sed -i 's/\r$//' "$f"; fixed=$((fixed + 1)); fi
done < <(find . -type f \( -name '*.sh' -o -name '*.conf' -o -name '*.tsv' -o -name '*.txt' \) -not -path './.git/*')
[ "$fixed" -gt 0 ] && echo "Converted $fixed file(s) from Windows (CRLF) to Linux (LF) line endings."

# 2. Permissions
find . -type f -name '*.sh' -exec chmod +x {} +
echo "Scripts marked executable."

# 3. Dependency check
echo
if ! ./main.sh --check; then
    echo
    echo "Some REQUIRED tools are missing. On Ubuntu/WSL run:"
    echo "  sudo apt update && sudo apt install -y procps coreutils gawk grep sed findutils util-linux"
    exit 1
fi

# 4. Optional launcher
echo
read -r -p "Create a 'sentinel-x' command in ~/.local/bin ? [y/N] " ans
if [[ $ans =~ ^[Yy]$ ]]; then
    mkdir -p "$HOME/.local/bin" && ln -sf "$ROOT/main.sh" "$HOME/.local/bin/sentinel-x"
    echo "Created ~/.local/bin/sentinel-x  (open a new terminal, or run: export PATH=\"\$HOME/.local/bin:\$PATH\")"
fi

echo
echo "Installation finished."
echo "Start SENTINEL-X with:   ./main.sh"
echo "Run the self-tests with: tests/run_tests.sh"
