#!/bin/sh
# Runs inside the proot rootfs. Used when the manager panel asks to start/stop
# the native upstream service (WB2API_MODE=native).
PIDFILE=/data/run/wb2api.pid
if [ -f "$PIDFILE" ]; then
  pid=$(tr -dc '0-9' < "$PIDFILE" 2>/dev/null)
  if [ -n "$pid" ] && [ "$pid" -gt 1 ] 2>/dev/null && kill -0 "$pid" 2>/dev/null; then
    echo "workbuddy2api already running (pid $pid)"
    exit 0
  fi
fi
mkdir -p /data/run /data/logs
cd /app/upstream || exit 1
nohup /app/upstream/wb2api -config /data/upstream/config.json >> /data/logs/wb2api-chat.log 2>> /data/logs/wb2api.log < /dev/null &
pid=$!
echo "$pid" > "$PIDFILE"
echo "workbuddy2api started (pid $pid)"
exit 0
