#!/bin/bash
# Watchdog: reap orphaned Claude-started caffeinate processes.
#
# A Claude session holds a `caffeinate -dimsu` only for the duration of a
# single turn: the UserPromptSubmit hook starts it, the Stop hook kills it.
# If the app is force-quit mid-turn the Stop hook never runs and the
# caffeinate lingers until reboot. This watchdog kills any tracked caffeinate
# alive longer than THRESHOLD seconds and removes stale PID files.
#
# Scope is deliberately narrow: it only acts on PIDs recorded in our own
# /tmp/claude-caffeinate-*.pid files, and only after confirming the PID is
# still a caffeinate process. It never touches a caffeinate you started.
#
# Override the age cutoff with CLAUDE_CAFFEINATE_MAX_AGE (seconds).
# Pass explicit PID-file paths as args to limit the scan (used for testing);
# with no args it scans all session PID files.

THRESHOLD="${CLAUDE_CAFFEINATE_MAX_AGE:-7200}"  # 2h default
LOG=/tmp/claude-caffeinate-watchdog.log

shopt -s nullglob
files=("$@")
if [ ${#files[@]} -eq 0 ]; then
  files=(/tmp/claude-caffeinate-*.pid)
fi

for pf in "${files[@]}"; do
  [ -e "$pf" ] || continue
  pid=$(cat "$pf" 2>/dev/null)

  # Stale file: empty, or no such process -> just drop the file.
  if [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null; then
    rm -f "$pf"
    continue
  fi

  # Confirm the PID is actually a caffeinate (guard against PID reuse).
  cmd=$(ps -p "$pid" -o command= 2>/dev/null)
  case "$cmd" in
    *caffeinate*) : ;;
    *) rm -f "$pf"; continue ;;
  esac

  # Age from the PID file's mtime (stamped at turn start by the hook).
  # A healthy turn is seconds-to-minutes; an orphan keeps aging.
  mtime=$(stat -f %m "$pf" 2>/dev/null)
  now=$(date +%s)
  age=$(( now - ${mtime:-now} ))
  if [ -n "$mtime" ] && [ "$age" -gt "$THRESHOLD" ]; then
    kill "$pid" 2>/dev/null
    rm -f "$pf"
    echo "$(date '+%Y-%m-%d %H:%M:%S') reaped orphaned caffeinate pid=$pid age=${age}s file=$pf" >> "$LOG"
  fi
done
