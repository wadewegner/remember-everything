#!/usr/bin/env bash
set -euo pipefail

PLIST_NAME="com.wadewegner.remembereverything.plist"
PLIST_PATH="$HOME/Library/LaunchAgents/$PLIST_NAME"

if [ -f "$PLIST_PATH" ]; then
  launchctl unload "$PLIST_PATH" || true
  rm -f "$PLIST_PATH"
  echo "[uninstall_launch_agent] Unloaded and removed: $PLIST_PATH"
else
  echo "[uninstall_launch_agent] No launch agent found: $PLIST_PATH"
fi




