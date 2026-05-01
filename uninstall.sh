#!/usr/bin/env bash
set -euo pipefail

# bb CLI uninstaller — removes the source line from shell RC

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BB_SCRIPT="$SCRIPT_DIR/bb.sh"

detect_rc() {
  local shell_name
  shell_name=$(basename "$SHELL")
  case "$shell_name" in
    zsh)  echo "$HOME/.zshrc" ;;
    bash) echo "$HOME/.bashrc" ;;
    *)    echo "$HOME/.${shell_name}rc" ;;
  esac
}

RC_FILE=$(detect_rc)

GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m'

echo ""
echo "  bb CLI — Uninstaller"
echo ""

if grep -qF "$BB_SCRIPT" "$RC_FILE" 2>/dev/null; then
  # Remove the line containing our script path
  grep -vF "$BB_SCRIPT" "$RC_FILE" > "${RC_FILE}.tmp"
  mv "${RC_FILE}.tmp" "$RC_FILE"
  echo -e "  ${GREEN}Removed source line from $RC_FILE${NC}"
else
  echo -e "  ${YELLOW}No source line found in $RC_FILE — nothing to remove.${NC}"
fi

echo ""
echo "  Note: Credentials at ~/.config/bb/credentials were NOT removed."
echo "  Delete them manually if you want a full cleanup:"
echo "    rm -rf ~/.config/bb"
echo ""
echo "  Reload your shell or run: source $RC_FILE"
echo ""
