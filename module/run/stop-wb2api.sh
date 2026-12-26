#!/bin/sh
# Delegate native upstream stop to the host agent (see start-wb2api.sh).
AGENT_PID=/data/run/agent.pid
REQDIR=/data/run/agent
agent_alive() {
  pid=$(tr -dc '0-9' < "$AGENT_PID" 2>/dev/null)
  [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null || return 1
  if [ -r "/proc/$pid/cmdline" ]; then
    case "$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null)" in *wbhostd.sh*) return 0;; esac
    return 1
  fi
  # Some restricted environments do not expose /proc; the pid file lives in a
  # 0700 root-only directory, so a live PID there is accepted.
  return 0
}
if ! agent_alive; then
  echo "宿主控制代理未运行，无法停止上游" >&2
  exit 1
fi
mkdir -p "$REQDIR" || exit 1
id="$$.$(date +%s 2>/dev/null)"
req="$REQDIR/req.$id"
printf 'stop-upstream\n' > "$req.tmp" && mv "$req.tmp" "$req" || exit 1
i=0
while [ ! -f "$REQDIR/res.$id" ] && [ "$i" -lt 120 ]; do sleep 0.5; i=$((i + 1)); done
if [ ! -f "$REQDIR/res.$id" ]; then
  rm -f "$req" "$REQDIR/res.$id.tmp"
  echo "上游停止请求超时（宿主控制代理未响应）" >&2
  exit 1
fi
status=$(head -n 1 "$REQDIR/res.$id")
body=$(tail -n +2 "$REQDIR/res.$id")
rm -f "$REQDIR/res.$id"
[ -n "$body" ] && printf '%s\n' "$body"
[ "$status" = "ok" ]
