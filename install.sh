#!/bin/bash
# Installer for the Claude Code "keep Mac awake during a turn" setup.
# - Merges UserPromptSubmit/Stop hooks into ~/.claude/settings.json (idempotent,
#   preserves any hooks you already have).
# - Installs the orphan-reaper watchdog as a launchd agent (runs every 10 min).
#
# Requirements: macOS, jq. Re-running is safe.
set -euo pipefail

LABEL="com.claudecode.caffeinate-watchdog"
HOOKS_DIR="$HOME/.claude/hooks"
SETTINGS="$HOME/.claude/settings.json"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
WATCHDOG="$HOOKS_DIR/caffeinate-watchdog.sh"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- preflight ---------------------------------------------------------------
[ "$(uname)" = "Darwin" ] || { echo "This setup is macOS-only (uses caffeinate + launchd)."; exit 1; }
command -v jq >/dev/null || { echo "jq is required. Install with: brew install jq"; exit 1; }
command -v caffeinate >/dev/null || { echo "caffeinate not found (should be built into macOS)."; exit 1; }

# --- watchdog script ---------------------------------------------------------
mkdir -p "$HOOKS_DIR"
cp "$SRC_DIR/caffeinate-watchdog.sh" "$WATCHDOG"
chmod +x "$WATCHDOG"
echo "Installed watchdog -> $WATCHDOG"

# --- merge hooks into settings.json (idempotent) -----------------------------
mkdir -p "$(dirname "$SETTINGS")"
[ -f "$SETTINGS" ] || echo '{}' > "$SETTINGS"

UPS_CMD=$(jq -r '.UserPromptSubmit[0].hooks[0].command' "$SRC_DIR/hooks.json")
STOP_CMD=$(jq -r '.Stop[0].hooks[0].command' "$SRC_DIR/hooks.json")

tmp=$(mktemp)
jq --slurpfile h "$SRC_DIR/hooks.json" --arg ups "$UPS_CMD" --arg stop "$STOP_CMD" '
  .hooks = (.hooks // {})
  # drop any prior copy of our hooks (match by command), then append fresh
  | .hooks.UserPromptSubmit = (
      [ (.hooks.UserPromptSubmit // [])[] | select((any(.hooks[]?; .command == $ups)) | not) ]
      + $h[0].UserPromptSubmit )
  | .hooks.Stop = (
      [ (.hooks.Stop // [])[] | select((any(.hooks[]?; .command == $stop)) | not) ]
      + $h[0].Stop )
' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
echo "Merged hooks -> $SETTINGS"

# --- launchd agent -----------------------------------------------------------
mkdir -p "$(dirname "$PLIST")"
cat > "$PLIST" <<PLISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$WATCHDOG</string>
  </array>
  <key>StartInterval</key>
  <integer>600</integer>
  <key>RunAtLoad</key>
  <true/>
  <key>StandardErrorPath</key>
  <string>/tmp/claude-caffeinate-watchdog.err</string>
</dict>
</plist>
PLISTEOF
plutil -lint "$PLIST" >/dev/null

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
echo "Loaded launchd agent -> $LABEL (every 600s)"

echo
echo "Done. Open a NEW Claude Code session (or run /hooks to reload) for the hooks to take effect."
echo "Uninstall any time with: $SRC_DIR/uninstall.sh"
