#!/bin/sh
# Runs inside the proot rootfs. Used when the manager panel asks to start/stop
# the native upstream service (WB2API_MODE=native). Shares /data/run/wb2api.pid
# and the /data/run/.ctl.lock lock with the host wbctl so both control planes
# agree on which process is the gateway.
PIDFILE=/data/run/wb2api.pid
LOCKDIR=/data/run/.ctl.lock
ACQUIRED=0
cleanup() { [ "$ACQUIRED" = "1" ] && rm -rf "$LOCKDIR"; }

acquire() {
  i=0
  while ! mkdir "$LOCKDIR" 2>/dev/null; do
    owner=$(cat "$LOCKDIR/pid" 2>/dev/null)
    if [ -n "$owner" ] && ! kill -0 "$owner" 2>/dev/null; then rm -rf "$LOCKDIR"; continue; fi
    i=$((i + 1))
    [ "$i" -ge 120 ] && { echo "操作繁忙：等待锁超时" >&2; return 1; }
    sleep 1
  done
  echo "$$" > "$LOCKDIR/pid"
  ACQUIRED=1
  return 0
}

pid_matches() {
  p=$1
  [ -n "$p" ] && kill -0 "$p" 2>/dev/null || return 1
  case "$(tr '\0' ' ' < /proc/$p/cmdline 2>/dev/null)" in *upstream/wb2api*) return 0;; esac
  return 1
}

port_open() {
  port=$1
  [ -n "$port" ] || return 1
  /usr/bin/python3 -c 'import socket,sys
s=socket.socket(); s.settimeout(0.5)
rc=s.connect_ex(("127.0.0.1", int(sys.argv[1]))); sys.exit(0 if rc==0 else 1)' "$port" >/dev/null 2>&1
}

trap cleanup EXIT INT TERM
mkdir -p /data/run /data/logs
acquire || exit 1
if [ -f "$PIDFILE" ]; then
  pid=$(tr -dc '0-9' < "$PIDFILE" 2>/dev/null)
  if pid_matches "$pid"; then
    echo "workbuddy2api already running (pid $pid)"
    exit 0
  fi
  rm -f "$PIDFILE"
fi
port=$(sed -n 's/.*"listen"[[:space:]]*:[[:space:]]*"[^"]*:\([0-9][0-9]*\)".*/\1/p' /data/upstream/config.json 2>/dev/null | head -n 1)
if port_open "$port"; then
  echo "workbuddy2api 启动失败：端口 ${port:-?} 已被占用" >&2
  exit 1
fi
cd /app/upstream || exit 1
# Start in a new session so the gateway keeps running if the manager proot exits
# or is restarted; the manager proot is deliberately launched without
# --kill-on-exit for the same reason.
setsid sh -c 'echo $$ > "$1"; shift; exec "$@"' sh "$PIDFILE" \
  /app/upstream/wb2api -config /data/upstream/config.json \
  >> /data/logs/wb2api-chat.log 2>> /data/logs/wb2api.log < /dev/null &
i=0
while [ "$i" -lt 20 ] && [ ! -s "$PIDFILE" ]; do sleep 0.1; i=$((i + 1)); done
pid=$(tr -dc '0-9' < "$PIDFILE" 2>/dev/null)
if [ -z "$pid" ]; then
  echo "workbuddy2api 启动失败：无法取得进程号" >&2
  exit 1
fi
i=0
while [ "$i" -lt 30 ]; do
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "workbuddy2api 启动失败（进程已退出，见 /data/logs/wb2api.log）" >&2
    [ "$(cat "$PIDFILE" 2>/dev/null)" = "$pid" ] && rm -f "$PIDFILE"
    exit 1
  fi
  if port_open "$port"; then
    echo "workbuddy2api started (pid $pid)"
    exit 0
  fi
  sleep 0.5
  i=$((i + 1))
done
kill -TERM "$pid" 2>/dev/null || true
[ "$(cat "$PIDFILE" 2>/dev/null)" = "$pid" ] && rm -f "$PIDFILE"
echo "workbuddy2api 启动超时：端口 ${port:-?} 未监听" >&2
exit 1
