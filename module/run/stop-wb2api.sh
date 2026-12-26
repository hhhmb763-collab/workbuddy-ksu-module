#!/bin/sh
PIDFILE=/data/run/wb2api.pid
if [ ! -f "$PIDFILE" ]; then
  echo "workbuddy2api not running"
  exit 0
fi
pid=$(tr -dc '0-9' < "$PIDFILE" 2>/dev/null)
if [ -n "$pid" ] && [ "$pid" -gt 1 ] 2>/dev/null && kill -0 "$pid" 2>/dev/null; then
  kill -TERM "$pid" 2>/dev/null || true
  i=0
  while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 30 ]; do sleep 0.2; i=$((i + 1)); done
  kill -0 "$pid" 2>/dev/null && kill -KILL "$pid" 2>/dev/null || true
fi
rm -f "$PIDFILE"
echo "workbuddy2api stopped"
exit 0
