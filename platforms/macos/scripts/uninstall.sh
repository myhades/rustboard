#!/bin/bash
set -euo pipefail
launchctl bootout "gui/$(id -u)/org.rustboard.agent" 2>/dev/null || true
app="$HOME/Applications/Rustboard.app"
if [ -d "$app" ]; then
  id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Contents/Info.plist")
  [ "$id" = org.rustboard.host ] || exit 1
  provider="$app/Contents/PlugIns/RustboardProvider.appex"
  if pluginkit -m -A -D -v -i org.rustboard.provider | grep -F -- "$provider" >/dev/null; then
    if [ -n "$("$app/Contents/MacOS/Rustboard" status)" ]; then "$app/Contents/MacOS/Rustboard" remove; fi
    pluginkit -r "$provider"
  fi
  rm -rf "$app"
fi
rm -f "$HOME/Library/LaunchAgents/org.rustboard.agent.plist"
rm -f "$HOME/Library/Application Support/Rustboard/bin/rustboard" "$HOME/Library/Application Support/Rustboard/bin/rustboardd"
python3 "$(dirname "$0")/path.py" remove
echo 'Uninstalled.'
