#!/system/bin/sh
# Host-side control agent for the guest rootfs. Requests from the manager panel
# (inside proot) are handled by the HOST wbctl, so a gateway started there lives
# in its own proot session and is never killed when the manager proot exits.
MODID=workbuddy_ksu
ROOT=${WB_MODULES_ROOT:-/data/adb}
STATE=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PIDFILE="$STATE/run/agent.pid"
LOCKDIR="$STATE/run/agent.lock"
REQDIR="$STATE/run/agent"
mkdir -p "$REQDIR" "$STATE/logs" 2>/dev/null
i=0
while ! mkdir "$LOCKDIR" 2>/dev/null; do
  owner=$(cat "$LOCKDIR/pid" 2>/dev/null)
  if [ -z "$owner" ]; then
    # The winner may have created the directory but not written its PID yet.
    sleep 0.2
    owner=$(cat "$LOCKDIR/pid" 2>/dev/null)
  fi
  if [ -n "$owner" ] && kill -0 "$owner" 2>/dev/null; then
    case "$(tr '\0' ' ' < "/proc/$owner/cmdline" 2>/dev/null)" in
      *wbhostd.sh*) exit 0 ;;
    esac
  fi
  stale="$LOCKDIR.stale.$$"
  if mv "$LOCKDIR" "$stale" 2>/dev/null; then rm -rf "$stale"; fi
  i=$((i + 1))
  [ "$i" -ge 10 ] && exit 1
  sleep 0.2
done
echo "$$" > "$LOCKDIR/pid"
echo "$$" > "$PIDFILE"
cleanup() {
  [ "$(cat "$PIDFILE" 2>/dev/null)" = "$$" ] && rm -f "$PIDFILE"
  [ "$(cat "$LOCKDIR/pid" 2>/dev/null)" = "$$" ] && rm -rf "$LOCKDIR"
  rm -f "$REQDIR"/req.* "$REQDIR"/res.*.tmp 2>/dev/null
}
trap cleanup EXIT
trap 'exit 143' INT TERM

find_wbctl() {
  if [ -f "$ROOT/modules/$MODID/bin/wbctl" ]; then
    echo "$ROOT/modules/$MODID/bin/wbctl"
  else
    echo "$ROOT/modules_update/$MODID/bin/wbctl"
  fi
}

while true; do
  for req in "$REQDIR"/req.*; do
    [ -f "$req" ] || continue
    id=${req##*/req.}
    action=$(tr -d '\r\n' < "$req" 2>/dev/null)
    rm -f "$req"
    WB=$(find_wbctl)
    rc=1
    if [ -f "$WB" ]; then
      case "$action" in
        start-upstream|stop-upstream|restart-upstream|start-manager|stop-manager|restart-manager)
          _act=${action%%-*}; _tgt=${action##*-}
          out=$(WB_AGENT_DIRECT=1 sh "$WB" service "$_act" "$_tgt" 2>&1); rc=$? ;;
        start-all|stop-all|restart-all)
          _act=${action%%-*}
          out=$(WB_AGENT_DIRECT=1 sh "$WB" service "$_act" all 2>&1); rc=$? ;;
        watcher-start)
          out=$(WB_AGENT_DIRECT=1 sh "$WB" watcher-start 2>&1); rc=$? ;;
        tunnel-start|tunnel-quick|tunnel-stop)
          set -- $action
          _cmd=$1; shift
          case "$*" in
            '') out=$(WB_AGENT_DIRECT=1 sh "$WB" "$_cmd" 2>&1); rc=$? ;;
            quick|named)
              if [ "$_cmd" = "tunnel-start" ]; then
                out=$(WB_AGENT_DIRECT=1 sh "$WB" "$_cmd" "$1" 2>&1); rc=$?
              else
                out="invalid tunnel request"; rc=1
              fi ;;
            *) out="invalid tunnel request"; rc=1 ;;
          esac ;;
        tunnel-login|tunnel-login-stop)
          set -- $action
          if [ $# -eq 1 ]; then
            out=$(WB_AGENT_DIRECT=1 sh "$WB" "$1" 2>&1); rc=$?
          else
            out="invalid tunnel login request"; rc=1
          fi ;;
        "tunnel-provision "*)
          set -- $action
          if [ $# -eq 4 ]; then
            case "$2" in
              ''|*[!A-Za-z0-9._-]*|.*|-*) out="invalid tunnel provision request"; rc=1 ;;
              *)
                case "$3" in
                  ''|*[!A-Za-z0-9.-]*|.*|*..*|*.) out="invalid tunnel provision request"; rc=1 ;;
                  *)
                    case "$4" in
                      0|1) out=$(WB_AGENT_DIRECT=1 sh "$WB" tunnel-provision "$2" "$3" "$4" 2>&1); rc=$? ;;
                      *) out="invalid tunnel provision request"; rc=1 ;;
                    esac ;;
                esac ;;
            esac
          else
            out="invalid tunnel provision request"; rc=1
          fi ;;
        "set-ports "*)
          set -- $action
          case "${2:-}" in ''|*[!0-9]*) out="invalid set-ports request";; *)
            case "${3:-}" in ''|*[!0-9]*) out="invalid set-ports request";; *)
              out=$(WB_AGENT_DIRECT=1 sh "$WB" set-ports "$2" "$3" 2>&1); rc=$? ;;
            esac ;;
          esac ;;
        *) out="unknown request: $action" ;;
      esac
    else
      out="wbctl not found: $WB"
    fi
    tmp="$REQDIR/res.$id.tmp"
    if [ "$rc" = "0" ]; then
      printf 'ok\n%s\n' "$out" > "$tmp"
    else
      printf 'fail\n%s\n' "$out" > "$tmp"
    fi
    chmod 600 "$tmp" 2>/dev/null || true
    mv "$tmp" "$REQDIR/res.$id"
  done
  sleep 1
done
