#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PLIST_NAME="com.wadewegner.remembereverything.plist"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$LAUNCH_AGENTS_DIR/$PLIST_NAME"

APP_BUNDLE="$ROOT_DIR/.derived/macos/Build/Products/Debug/RememberEverything.app"
RUN_SCRIPT="$ROOT_DIR/build_macos.sh"

if [ ! -d "$APP_BUNDLE" ]; then
  echo "[install_launch_agent] App bundle not found. Building first..."
  "$RUN_SCRIPT"
fi

mkdir -p "$LAUNCH_AGENTS_DIR"

cat >"$PLIST_PATH" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.wadewegner.remembereverything</string>
  <key>ProgramArguments</key>
  <array>
    <string>open</string>
    <string>-a</string>
    <string>${APP_BUNDLE}</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <true/>
  <key>StandardOutPath</key>
  <string>${HOME}/Library/Logs/RememberEverything.out.log</string>
  <key>StandardErrorPath</key>
  <string>${HOME}/Library/Logs/RememberEverything.err.log</string>
</dict>
</plist>
PLIST

launchctl unload "$PLIST_PATH" >/dev/null 2>&1 || true
launchctl load -w "$PLIST_PATH"
echo "[install_launch_agent] Installed and loaded: $PLIST_PATH"




