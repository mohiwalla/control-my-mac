#!/usr/bin/env bash
# Run on the Mac. Builds the cursor, installs cmm and starts Cua Driver at login.
#   ./install.sh                     native apps only
#   ./install.sh --signed-in-chrome  also let control-my-browser connect to your Chrome
set -euo pipefail
grant=""
case "${1:-}" in
  "") ;;
  --signed-in-chrome) grant="<string>--grant</string><string>existing-profile</string>" ;;
  *) echo "Usage: $0 [--signed-in-chrome]" >&2; exit 2 ;;
esac
[[ -d /Applications/CuaDriver.app ]] || { echo "Install Cua Driver first: https://github.com/trycua/cua" >&2; exit 1; }

dir="$(cd -- "$(dirname -- "$0")" && pwd)"
label=io.controlmymac.cuadriver
plist="$HOME/Library/LaunchAgents/$label.plist"
driver=/Applications/CuaDriver.app/Contents/MacOS/cua-driver

mkdir -p "$HOME/.local/bin" "$HOME/Library/LaunchAgents"
"$dir/cursor/build.sh"
install -m 755 "$dir/bin/cmm" "$HOME/.local/bin/cmm"

# Started through `open` so macOS attributes the permissions to CuaDriver.app.
# The key focus guard must stay off: for 3 seconds after each action it undoes the
# user's own switch into the app being controlled. The window change timeout is
# how long the driver puts the previous app back after an action (default 1000 ms),
# which does the same to a switch made from a launcher. tests/mac/live.py covers both.
cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array>
    <string>/usr/bin/open</string><string>--env</string><string>CUA_DRIVER_DISABLE_KEY_FOCUS_GUARD=1</string>
    <string>--env</string><string>CUA_DRIVER_WINDOW_CHANGE_TIMEOUT_MS=150</string>
    <string>-g</string><string>-a</string><string>/Applications/CuaDriver.app</string>
    <string>--args</string><string>serve</string><string>--no-overlay</string>$grant
  </array>
  <key>RunAtLoad</key><true/>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
</dict></plist>
PLIST
plutil -lint -s "$plist"

"$driver" stop </dev/null >/dev/null 2>&1 || true
launchctl bootout "gui/$UID/$label" 2>/dev/null || true
launchctl bootstrap "gui/$UID" "$plist"
"$HOME/.local/bin/cmm" status
