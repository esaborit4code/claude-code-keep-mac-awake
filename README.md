# Keep your Mac awake while Claude Code is working

Stops macOS from sleeping **during a Claude Code turn**, and lets it sleep again
the moment control returns to you. So a long task (build, test suite, multi-step
edit) never gets interrupted by the display or system dozing off — without you
having to leave `caffeinate` running all day.

Works in both the Claude Code CLI and the **Claude Desktop "code" tab** (same
engine, same `~/.claude/settings.json`).

## How it works

Two layers:

1. **Per-turn hooks** (`~/.claude/settings.json`)
   - `UserPromptSubmit` → starts `caffeinate -dimsu` in the background and records
     its PID in `/tmp/claude-caffeinate-<session_id>.pid`.
   - `Stop` → kills that PID and removes the file when the turn ends.

   PID files are per-session, so multiple windows don't fight, and the start hook
   kills any prior PID first so nothing leaks across turns.

2. **Watchdog** (`~/.claude/hooks/caffeinate-watchdog.sh` via a launchd agent,
   every 10 min) — the safety net. If the app is force-quit mid-turn, the `Stop`
   hook never fires and a `caffeinate` would linger until reboot. The watchdog
   reaps any **tracked** `caffeinate` older than 2 hours and clears stale PID
   files. It only ever touches PIDs in our own PID files (after re-confirming the
   PID is still a `caffeinate`) — never a `caffeinate` you started yourself.

## Requirements

- macOS (uses `caffeinate` + `launchd`)
- [`jq`](https://jqlang.github.io/jq/) — `brew install jq`

## Install

```sh
./install.sh
```

Then open a new Claude Code session (or run `/hooks` in the CLI to reload config)
for the hooks to take effect. Re-running `install.sh` is safe — it's idempotent
and preserves any other hooks you already have.

## Uninstall

```sh
./uninstall.sh
```

## Customize

- **Age threshold** before the watchdog considers a `caffeinate` orphaned
  (default 2h): set `CLAUDE_CAFFEINATE_MAX_AGE` (seconds) in the launchd plist's
  environment, or edit the default in `caffeinate-watchdog.sh`.
- **Watchdog interval** (default 600s): edit `StartInterval` in
  `~/Library/LaunchAgents/com.claudecode.caffeinate-watchdog.plist`.
- **What sleep is blocked**: `caffeinate -dimsu` blocks display (`-d`), idle
  (`-i`), disk (`-m`), system (`-s`) sleep, and asserts the system is in use
  (`-u`). Drop flags in `hooks.json` if you only want some of these.

## Files

| File | Installed to |
|------|--------------|
| `hooks.json` | merged into `~/.claude/settings.json` |
| `caffeinate-watchdog.sh` | `~/.claude/hooks/` |
| generated plist | `~/Library/LaunchAgents/com.claudecode.caffeinate-watchdog.plist` |

## Logs

- Reaped orphans: `/tmp/claude-caffeinate-watchdog.log`
- launchd stderr: `/tmp/claude-caffeinate-watchdog.err`
