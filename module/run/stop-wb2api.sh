#!/bin/sh
# Stop the native upstream instance, whichever control plane started it.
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

trap cleanup EXIT INT TERM
mkdir -p /data/run
acquire || exit 1
if [ ! -f "$PIDFILE" ]; then
  echo "workbuddy2api not running"
  exit 0
fi
raw=$(cat "$PIDFILE" 2>/dev/null)
pid=$(tr -dc '0-9' < "$PIDFILE" 2>/dev/null)
still=0
if pid_matches "$pid"; then
  kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
  i=0
  while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 20 ]; do sleep 0.5; i=$((i + 1)); done
  if kill -0 "$pid" 2>/dev/null; then
    kill -KILL -- "-$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null || true
    sleep 0.5
  fi
  kill -0 "$pid" 2>/dev/null && still=1
fi
[ "$(cat "$PIDFILE" 2>/dev/null)" = "$raw" ] && rm -f "$PIDFILE"
if [ "$still" = "1" ]; then
  echo "workbuddy2api 停止失败：进程 $pid 仍在运行" >&2
  exit 1
fi
echo "workbuddy2api stopped"
exit 0
