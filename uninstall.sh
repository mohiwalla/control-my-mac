#!/usr/bin/env bash
# Removes what install.sh added. Cua Driver stays, because other tools may use it.
set -euo pipefail
label=io.controlmymac.cuadriver
"$HOME/.local/bin/cua-driver" stop </dev/null >/dev/null 2>&1 || true
launchctl bootout "gui/$UID/$label" 2>/dev/null || true
pkill -x cmm-cursor 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$label.plist" "$HOME/.local/bin/cmm" "$HOME/.local/bin/cmm-cursor"
rm -rf "$HOME/.cache/control-my-mac"
for place in "$HOME/.agents/skills" "$HOME/.claude/skills"; do
  if [[ ! -L "$place/control-my-mac" ]]; then rm -rf "$place/control-my-mac"; fi
done
echo "Removed. To remove Cua Driver and its permissions too:"
echo '  /bin/bash -c "$(curl -fsSL https://cua.ai/driver/uninstall.sh)"'
