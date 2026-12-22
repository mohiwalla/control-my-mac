#!/usr/bin/env bash
# Run on the Mac. Installs everything: Cua Driver if it is missing, the cursor, cmm
# and the agent skill. Safe to run again, which is also how you update.
#   ./install.sh                     Mac apps
#   ./install.sh --signed-in-chrome  also let control-my-browser connect to your Chrome
set -euo pipefail
tested_driver=0.82.1
label=io.controlmymac.cuadriver
plist="$HOME/Library/LaunchAgents/$label.plist"
driver=/Applications/CuaDriver.app/Contents/MacOS/cua-driver
bin="$HOME/.local/bin"
dir="$(cd -- "$(dirname -- "$0")" && pwd)"

grant=""
case "${1:-}" in
  "") # An update keeps the Chrome access chosen earlier.
    if grep -qs existing-profile "$plist"; then chrome=1; else chrome=0; fi ;;
  --signed-in-chrome) chrome=1 ;;
  *) echo "Usage: $0 [--signed-in-chrome]" >&2; exit 2 ;;
esac
if [[ $chrome == 1 ]]; then grant="<string>--grant</string><string>existing-profile</string>"; fi

[[ "$(uname)" == Darwin ]] || { echo "Run this on the Mac you want to control." >&2; exit 1; }
if ! xcode-select -p >/dev/null 2>&1; then
  xcode-select --install 2>/dev/null || true
  echo "macOS is asking to install its command line tools. Click Install, wait until it finishes, then run this again." >&2
  exit 1
fi

mkdir -p "$bin" "$HOME/Library/LaunchAgents"
if [[ ! -x "$driver" ]]; then
  echo "Installing Cua Driver $tested_driver"
  # Its own setup would connect other agents and ask for permissions a second way.
  installer="$(curl -fsSL https://cua.ai/driver/install.sh)"
  # Its closing advice is for using it alone, so show the output only if it fails.
  log="$(mktemp)"
  CUA_DRIVER_RS_VERSION="$tested_driver" CUA_DRIVER_NO_CONNECT=1 CUA_DRIVER_NO_TEST=1 \
    /bin/bash -c "$installer" >"$log" 2>&1 || { cat "$log" >&2; exit 1; }
  rm -f "$log"
fi
[[ -x "$bin/cua-driver" ]] || ln -sf "$driver" "$bin/cua-driver"

"$dir/cursor/build.sh"
install -m 755 "$dir/bin/cmm" "$bin/cmm"
"$dir/skill/install.sh"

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
for _ in {1..50}; do
  if "$driver" status </dev/null 2>/dev/null | grep -qi "daemon is running"; then
    echo "Installed. Next: $bin/cmm permissions"
    exit 0
  fi
  sleep 0.3
done
echo "Everything is installed, but Cua Driver did not start. Is someone logged in to this Mac's desktop?" >&2
exit 1
