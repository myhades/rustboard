#!/bin/bash
# Use a disposable HOME: installed executables must never run during installation.
set -euo pipefail
cd "$(dirname "$0")/../../.."
test_home=$(mktemp -d "${TMPDIR:-/tmp}/rustboard-install.XXXXXX")
trap 'rm -rf "$test_home"' EXIT
HOME="$test_home" bash platforms/macos/scripts/install.sh
[ -x "$test_home/Library/Application Support/Rustboard/bin/rustboard" ]
[ -d "$test_home/Applications/Rustboard.app" ]
[ -L "$test_home/.local/bin/rustboard" ]
[ "$test_home/.local/bin/rustboard" -ef "$test_home/Library/Application Support/Rustboard/bin/rustboard" ]
[ ! -e "$test_home/Library/LaunchAgents" ]
[ ! -e "$test_home/Library/Group Containers" ]
[ ! -e "$test_home/Library/Application Support/Rustboard/agent.out.log" ]
# Reinstallation preserves existing user data and does not create service files.
mkdir -p "$test_home/Library/Group Containers/test/default"
profile="$test_home/Library/Group Containers/test/default"
printf '%s' '{"identity":{"cert":"test"},"peers":[{"address":"127.0.0.1:45452"}]}' > "$profile/config.json"
printf '%s' '{"clock":37}' > "$profile/clock.json"
before=$(shasum -a 256 "$profile/"*.json)
HOME="$test_home" bash platforms/macos/scripts/install.sh --no-path
[ "$(shasum -a 256 "$profile/"*.json)" = "$before" ]
[ ! -e "$test_home/Library/LaunchAgents" ]
# A package-manager install uses the same binary without a second PATH entry.
HOME="$test_home" python3 platforms/macos/scripts/path.py remove
HOME="$test_home" bash platforms/macos/scripts/install.sh --no-path
[ -x "$test_home/Library/Application Support/Rustboard/bin/rustboard" ]
[ ! -e "$test_home/.local/bin/rustboard" ]
! grep -q 'Rustboard PATH' "$test_home/.zprofile" "$test_home/.bash_profile"
[ "$(shasum -a 256 "$profile/"*.json)" = "$before" ]

# A never-started installation has no registered extension to remove.
mkdir "$test_home/tools"
printf '#!/bin/sh\nexit 0\n' > "$test_home/tools/launchctl"
printf '#!/bin/sh\n[ "$1" = -m ]\n' > "$test_home/tools/pluginkit"
chmod +x "$test_home/tools/"*
HOME="$test_home" PATH="$test_home/tools:$PATH" bash platforms/macos/scripts/uninstall.sh
[ ! -e "$test_home/Applications/Rustboard.app" ]
[ "$(shasum -a 256 "$profile/"*.json)" = "$before" ]
echo 'PASS: install, reinstall and uninstall before first start'
