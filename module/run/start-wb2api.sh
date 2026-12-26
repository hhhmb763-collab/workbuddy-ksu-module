#!/bin/sh
# Runs inside the proot rootfs when the manager panel asks to start the native
# upstream gateway. It delegates to the HOST agent (wbhostd.sh) instead of
# spawning wb2api inside the manager proot: proot kills all tracees when the
# manager proot exits, so only a host-started gateway survives manager restarts.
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
  echo "宿主控制代理未运行，无法启停上游（请重启模块或打开 WebUI 重新启动服务）" >&2
  exit 1
fi
mkdir -p "$REQDIR" || exit 1
id="$$.$(date +%s 2>/dev/null)"
req="$REQDIR/req.$id"
printf 'start-upstream\n' > "$req.tmp" && mv "$req.tmp" "$req" || exit 1
i=0
while [ ! -f "$REQDIR/res.$id" ] && [ "$i" -lt 120 ]; do sleep 0.5; i=$((i + 1)); done
if [ ! -f "$REQDIR/res.$id" ]; then
  rm -f "$req" "$REQDIR/res.$id.tmp"
  echo "上游启动请求超时（宿主控制代理未响应）" >&2
  exit 1
fi
status=$(head -n 1 "$REQDIR/res.$id")
body=$(tail -n +2 "$REQDIR/res.$id")
rm -f "$REQDIR/res.$id"
[ -n "$body" ] && printf '%s\n' "$body"
[ "$status" = "ok" ]
