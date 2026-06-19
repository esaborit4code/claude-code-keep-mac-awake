#!/bin/bash
# Uninstaller: removes the keep-awake hooks, the watchdog, and the launchd agent.
set -euo pipefail

LABEL="com.claudecode.caffeinate-watchdog"
SETTINGS="$HOME/.claude/settings.json"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
WATCHDOG="$HOME/.claude/hooks/caffeinate-watchdog.sh"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- launchd agent ---
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
rm -f "$PLIST"
echo "Removed launchd agent."

# --- watchdog script ---
rm -f "$WATCHDOG"
echo "Removed watchdog script."

# --- strip our hooks from settings.json ---
if [ -f "$SETTINGS" ] && command -v jq >/dev/null; then
  UPS_CMD=$(jq -r '.UserPromptSubmit[0].hooks[0].command' "$SRC_DIR/hooks.json")
  STOP_CMD=$(jq -r '.Stop[0].hooks[0].command' "$SRC_DIR/hooks.json")
  tmp=$(mktemp)
  jq --arg ups "$UPS_CMD" --arg stop "$STOP_CMD" '
    if .hooks then
      .hooks.UserPromptSubmit = [ (.hooks.UserPromptSubmit // [])[] | select((any(.hooks[]?; .command == $ups)) | not) ]
      | .hooks.Stop = [ (.hooks.Stop // [])[] | select((any(.hooks[]?; .command == $stop)) | not) ]
      # drop now-empty arrays for tidiness
      | if (.hooks.UserPromptSubmit | length) == 0 then del(.hooks.UserPromptSubmit) else . end
      | if (.hooks.Stop | length) == 0 then del(.hooks.Stop) else . end
    else . end
  ' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
  echo "Stripped hooks from $SETTINGS"
fi

# --- kill any currently-tracked caffeinate + clean pid files ---
for pf in /tmp/claude-caffeinate-*.pid; do
  [ -e "$pf" ] || continue
  pid=$(cat "$pf" 2>/dev/null || true)
  [ -n "${pid:-}" ] && kill "$pid" 2>/dev/null || true
  rm -f "$pf"
done
echo "Cleaned up running caffeinate + pid files."
echo "Done."
